import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';

/// Streams YouTube `googlevideo.com` URLs using bounded HTTP `Range: bytes=s-e`
/// chunks (512 KB). YouTube's Android/iOS client streams return HTTP 403 on
/// un-ranged full GET requests (such as LockCachingAudioSource), whereas
/// bounded Range requests consistently return HTTP 206 Partial Content.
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

  static const int _chunkSize = 512 * 1024; // 512 KB
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 10),
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  int? _knownSourceLength;
  String? _knownContentType;

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final s = start ?? 0;
    int reqEnd;
    if (end != null) {
      reqEnd = min(end - 1, s + _chunkSize - 1);
    } else {
      reqEnd = s + _chunkSize - 1;
    }
    if (_knownSourceLength != null && reqEnd >= _knownSourceLength!) {
      reqEnd = _knownSourceLength! - 1;
    }

    if (reqEnd < s) {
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

    final reqHeaders = <String, String>{
      ...?headers,
      'Range': 'bytes=$s-$reqEnd',
    };

    final res = await _dio.get<List<int>>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.bytes,
        headers: reqHeaders,
      ),
    );

    if (res.statusCode != 200 && res.statusCode != 206) {
      throw Exception('Stream HTTP ${res.statusCode} for range $s-$reqEnd');
    }

    final bytes = res.data ?? const <int>[];
    final contentType =
        res.headers.value('content-type') ?? _knownContentType ?? mimeTypeHint;
    _knownContentType ??= contentType;

    // Parse "bytes 0-524287/3456789"
    final contentRange = res.headers.value('content-range');
    if (contentRange != null) {
      final slashIdx = contentRange.lastIndexOf('/');
      if (slashIdx >= 0) {
        final total = int.tryParse(contentRange.substring(slashIdx + 1).trim());
        if (total != null && total > 0) {
          _knownSourceLength = total;
        }
      }
    } else if (res.statusCode == 200) {
      _knownSourceLength ??= bytes.length;
    }

    // ignore: experimental_member_use
    return StreamAudioResponse(
      sourceLength: _knownSourceLength,
      contentLength: bytes.length,
      offset: s,
      stream: Stream<List<int>>.value(bytes),
      contentType: contentType,
      rangeRequestsSupported: true,
    );
  }
}
