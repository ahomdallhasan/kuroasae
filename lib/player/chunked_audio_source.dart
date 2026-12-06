import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';

/// Streams YouTube `googlevideo.com` URLs using bounded HTTP `Range: bytes=s-e`
/// chunks (512 KB per HTTP call) while returning the full requested byte length
/// so ExoPlayer plays the entire track smoothly without stopping after chunk 1.
// ignore: experimental_member_use
class ChunkedRangeAudioSource extends StreamAudioSource {
  ChunkedRangeAudioSource(
    this.uri, {
    this.headers,
    this.mimeTypeHint = 'audio/mp4',
    super.tag,
  });

  final Uri uri;
  final Map<String, String>? headers;
  final String mimeTypeHint;

  static const int _chunkSize = 512 * 1024; // 512 KB per Range request
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 12),
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  int? _knownSourceLength;
  String? _knownContentType;

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final s = start ?? 0;
    if (_knownSourceLength != null && s >= _knownSourceLength!) {
      // ignore: experimental_member_use
      return StreamAudioResponse(
        sourceLength: _knownSourceLength,
        contentLength: 0,
        offset: s,
        stream: const Stream.empty(),
        contentType: _knownContentType ?? mimeTypeHint,
        rangeRequestsSupported: true,
      );
    }

    // Fetch first chunk synchronously so we know totalLength & contentType immediately
    final firstEnd = _clampEnd(s, end);
    final firstRes = await _fetchChunk(s, firstEnd);
    final firstBytes = firstRes.bytes;
    final totalLength = firstRes.totalLength ?? _knownSourceLength;
    _knownSourceLength = totalLength;
    _knownContentType ??= firstRes.contentType;

    final int targetEndExclusive;
    if (end != null && totalLength != null) {
      targetEndExclusive = min(end, totalLength);
    } else if (end != null) {
      targetEndExclusive = end;
    } else if (totalLength != null) {
      targetEndExclusive = totalLength;
    } else {
      targetEndExclusive = s + firstBytes.length;
    }

    final expectedLength = max(0, targetEndExclusive - s);
    final nextStart = s + firstBytes.length;

    // ignore: experimental_member_use
    return StreamAudioResponse(
      sourceLength: totalLength,
      contentLength: expectedLength,
      offset: s,
      stream: _streamRemaining(
        firstBytes: firstBytes,
        nextStart: nextStart,
        endExclusive: targetEndExclusive,
      ),
      contentType: _knownContentType ?? mimeTypeHint,
      rangeRequestsSupported: true,
    );
  }

  int _clampEnd(int s, int? endExclusive) {
    var reqEnd = endExclusive != null
        ? min(endExclusive - 1, s + _chunkSize - 1)
        : s + _chunkSize - 1;
    if (_knownSourceLength != null && reqEnd >= _knownSourceLength!) {
      reqEnd = _knownSourceLength! - 1;
    }
    return reqEnd;
  }

  Stream<List<int>> _streamRemaining({
    required List<int> firstBytes,
    required int nextStart,
    required int endExclusive,
  }) async* {
    if (firstBytes.isNotEmpty) {
      yield firstBytes;
    }
    var pos = nextStart;
    while (pos < endExclusive) {
      final reqEnd = min(endExclusive - 1, pos + _chunkSize - 1);
      final chunk = await _fetchChunk(pos, reqEnd);
      if (chunk.bytes.isEmpty) break;
      yield chunk.bytes;
      pos += chunk.bytes.length;
    }
  }

  Future<({List<int> bytes, int? totalLength, String contentType})> _fetchChunk(
    int s,
    int reqEnd,
  ) async {
    if (reqEnd < s) {
      return (
        bytes: const <int>[],
        totalLength: _knownSourceLength,
        contentType: _knownContentType ?? mimeTypeHint,
      );
    }

    Response<List<int>>? res;
    Object? lastErr;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        res = await _dio.get<List<int>>(
          uri.toString(),
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              ...?headers,
              'Range': 'bytes=$s-$reqEnd',
            },
          ),
        );
        if (res.statusCode == 200 || res.statusCode == 206) break;
      } catch (e) {
        lastErr = e;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }

    if (res == null) {
      throw Exception('Stream fetch failed for range $s-$reqEnd: $lastErr');
    }

    if (res.statusCode != 200 && res.statusCode != 206) {
      throw Exception('Stream HTTP ${res.statusCode} for range $s-$reqEnd');
    }

    final bytes = res.data ?? const <int>[];
    final contentType =
        res.headers.value('content-type') ?? _knownContentType ?? mimeTypeHint;

    int? totalLength;
    final contentRange = res.headers.value('content-range');
    if (contentRange != null) {
      final slashIdx = contentRange.lastIndexOf('/');
      if (slashIdx >= 0) {
        final parsed = int.tryParse(contentRange.substring(slashIdx + 1).trim());
        if (parsed != null && parsed > 0) {
          totalLength = parsed;
        }
      }
    } else if (res.statusCode == 200) {
      totalLength = bytes.length;
    }

    return (bytes: bytes, totalLength: totalLength, contentType: contentType);
  }
}
