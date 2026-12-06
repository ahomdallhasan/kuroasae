import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';

/// Free synced & plain lyrics via LRCLIB (no API key required).
class LyricsProvider {
  final Dio _dio = DioClient.instance;

  Future<LyricsResult> fetchLyrics(Track track) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        'https://lrclib.net/api/get',
        queryParameters: {
          'track_name': _cleanTitle(track.title),
          'artist_name': track.artist,
          if (track.duration.inSeconds > 0)
            'duration': track.duration.inSeconds,
        },
      );
      final data = res.data;
      if (data != null) {
        return _parseResponse(data);
      }
    } catch (_) {
      // Fallback to search endpoint when exact match fails
    }

    try {
      final res = await _dio.get<List<dynamic>>(
        'https://lrclib.net/api/search',
        queryParameters: {
          'q': '${_cleanTitle(track.title)} ${track.artist}',
        },
      );
      final list = res.data;
      if (list != null && list.isNotEmpty && list.first is Map<String, dynamic>) {
        return _parseResponse(list.first as Map<String, dynamic>);
      }
    } catch (_) {}

    return const LyricsResult.empty();
  }

  LyricsResult _parseResponse(Map<String, dynamic> data) {
    final synced = (data['syncedLyrics'] as String?) ?? '';
    final plain = (data['plainLyrics'] as String?) ?? '';
    final lines = synced.isNotEmpty ? _parseLrc(synced) : const <LyricLine>[];
    return LyricsResult(syncedLines: lines, plainLyrics: plain);
  }

  List<LyricLine> _parseLrc(String lrc) {
    final regex = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2,3})\]\s*(.*)');
    final lines = <LyricLine>[];
    for (final rawLine in lrc.split('\n')) {
      final match = regex.firstMatch(rawLine.trim());
      if (match == null) continue;
      final min = int.parse(match.group(1)!);
      final sec = int.parse(match.group(2)!);
      final msPart = match.group(3)!;
      final ms = msPart.length == 2 ? int.parse(msPart) * 10 : int.parse(msPart);
      final text = match.group(4)!.trim();
      if (text.isEmpty) continue;
      lines.add(
        LyricLine(
          timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
          text: text,
        ),
      );
    }
    return lines;
  }

  String _cleanTitle(String title) {
    return title
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
        .replaceAll(RegExp(r'official\s*(music\s*)?(video|audio|lyric)', caseSensitive: false), '')
        .trim();
  }
}

class LyricsResult {
  const LyricsResult({
    required this.syncedLines,
    required this.plainLyrics,
  });

  const LyricsResult.empty()
      : syncedLines = const [],
        plainLyrics = '';

  final List<LyricLine> syncedLines;
  final String plainLyrics;

  bool get isEmpty => syncedLines.isEmpty && plainLyrics.trim().isEmpty;
}
