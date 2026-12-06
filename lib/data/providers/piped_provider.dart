import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

/// Fast Invidious + Piped backup pool with 5-minute circuit breaker for dead nodes.
class PipedProvider implements MusicProvider {
  PipedProvider({this.customBaseUrl});

  String? customBaseUrl;
  final Map<String, DateTime> _cooldownUntil = {};

  static const List<String> defaultInvidiousNodes = [
    'https://inv.nadeko.net',
    'https://invidious.nerdvpn.de',
    'https://yewtu.be',
  ];

  static const List<String> defaultPipedNodes = [
    'https://api.piped.private.coffee',
  ];

  final Dio _dio = DioClient.instance;

  @override
  String get id => 'piped';

  @override
  String get displayName => 'Invidious / Piped';

  bool _isAvailable(String base) {
    final until = _cooldownUntil[base];
    if (until == null) return true;
    if (DateTime.now().isAfter(until)) {
      _cooldownUntil.remove(base);
      return true;
    }
    return false;
  }

  void _markFailed(String base) {
    _cooldownUntil[base] = DateTime.now().add(const Duration(minutes: 5));
  }

  List<String> _healthyNodes(List<String> defaults) {
    final all = <String>[
      if (customBaseUrl != null && customBaseUrl!.trim().isNotEmpty)
        customBaseUrl!.trim().replaceAll(RegExp(r'/+$'), ''),
      ...defaults,
    ];
    final healthy = all.where(_isAvailable).toList();
    return healthy.isNotEmpty ? healthy : all.take(1).toList();
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    // Try Invidious first
    for (final base in _healthyNodes(defaultInvidiousNodes)) {
      try {
        final res = await _dio.get<List<dynamic>>(
          '$base/api/v1/search',
          queryParameters: {'q': cleanQuery, 'type': 'video'},
        );
        final list = res.data;
        if (list == null || list.isEmpty) continue;

        final tracks = <Track>[];
        for (final raw in list) {
          if (raw is! Map<String, dynamic>) continue;
          final vid = (raw['videoId'] ?? '').toString();
          if (vid.isEmpty) continue;
          final dur = (raw['lengthSeconds'] as num?)?.toInt() ?? 0;
          if (dur <= 0) continue;

          final thumbs = raw['videoThumbnails'] as List<dynamic>?;
          final thumbUrl = (thumbs != null && thumbs.isNotEmpty && thumbs.first is Map)
              ? ((thumbs.first as Map)['url'] ?? '').toString()
              : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg';

          tracks.add(
            Track(
              id: vid,
              title: (raw['title'] ?? 'Unknown').toString(),
              artist: (raw['author'] ?? 'Unknown Artist').toString(),
              album: 'YouTube Mirror',
              artworkUrl: thumbUrl,
              duration: Duration(seconds: dur),
              provider: id,
              trackUrl: 'https://youtube.com/watch?v=$vid',
            ),
          );
          if (tracks.length >= limit) break;
        }
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {
        _markFailed(base);
      }
    }

    // Fallback to Piped search
    for (final base in _healthyNodes(defaultPipedNodes)) {
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          '$base/search',
          queryParameters: {'q': cleanQuery, 'filter': 'music_songs'},
        );
        final items = res.data?['items'] as List<dynamic>?;
        if (items == null || items.isEmpty) continue;

        final tracks = <Track>[];
        for (final raw in items) {
          if (raw is! Map<String, dynamic>) continue;
          final url = (raw['url'] as String?) ?? '';
          final videoId = _extractVideoId(url);
          if (videoId.isEmpty) continue;
          final durationSec = (raw['duration'] as num?)?.toInt() ?? 0;
          if (durationSec <= 0) continue;

          tracks.add(
            Track(
              id: videoId,
              title: (raw['title'] as String?) ?? 'Unknown Title',
              artist: (raw['uploaderName'] as String?) ?? 'Unknown Artist',
              album: 'Piped Music',
              artworkUrl: (raw['thumbnail'] as String?) ?? '',
              duration: Duration(seconds: durationSec),
              provider: id,
              trackUrl: 'https://youtube.com/watch?v=$videoId',
            ),
          );
          if (tracks.length >= limit) break;
        }
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {
        _markFailed(base);
      }
    }

    return const [];
  }

  @override
  Future<List<Track>> getTrending({int limit = 15}) async {
    return search('jpop anime ost chill beats', limit: limit);
  }

  @override
  Future<String?> getStreamUrl(Track track) async {
    String? videoId;
    if (track.provider == 'yt_music' || track.provider == id) {
      videoId = track.id;
    } else {
      final matches = await search('${track.title} ${track.artist}', limit: 2);
      if (matches.isEmpty) return null;
      videoId = matches.first.id;
    }

    // 1. Try healthy Invidious nodes (returns adaptiveFormats with direct audio URLs)
    for (final base in _healthyNodes(defaultInvidiousNodes)) {
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          '$base/api/v1/videos/$videoId',
        );
        final formats = res.data?['adaptiveFormats'] as List<dynamic>?;
        if (formats != null && formats.isNotEmpty) {
          final audio = formats
              .whereType<Map<String, dynamic>>()
              .where((f) => (f['type'] as String? ?? '').startsWith('audio/'))
              .toList();
          if (audio.isNotEmpty) {
            audio.sort((a, b) {
              final aMp4 = (a['type'] as String? ?? '').contains('mp4') ? 1 : 0;
              final bMp4 = (b['type'] as String? ?? '').contains('mp4') ? 1 : 0;
              if (aMp4 != bMp4) return bMp4.compareTo(aMp4);
              final aBit = int.tryParse((a['bitrate'] ?? '0').toString()) ?? 0;
              final bBit = int.tryParse((b['bitrate'] ?? '0').toString()) ?? 0;
              return bBit.compareTo(aBit);
            });
            final url = audio.first['url'] as String?;
            if (url != null && url.isNotEmpty) return url;
          }
        }
      } catch (_) {
        _markFailed(base);
      }
    }

    // 2. Fallback to healthy Piped nodes
    for (final base in _healthyNodes(defaultPipedNodes)) {
      try {
        final res =
            await _dio.get<Map<String, dynamic>>('$base/streams/$videoId');
        final streams = res.data?['audioStreams'] as List<dynamic>?;
        if (streams == null || streams.isEmpty) continue;

        final parsed = streams.whereType<Map<String, dynamic>>().toList();
        parsed.sort((a, b) {
          final aMp4 = (a['mimeType'] as String? ?? '').contains('mp4') ? 1 : 0;
          final bMp4 = (b['mimeType'] as String? ?? '').contains('mp4') ? 1 : 0;
          if (aMp4 != bMp4) return bMp4.compareTo(aMp4);
          final aBit = (a['bitrate'] as num?)?.toInt() ?? 0;
          final bBit = (b['bitrate'] as num?)?.toInt() ?? 0;
          return bBit.compareTo(aBit);
        });

        final url = parsed.first['url'] as String?;
        if (url != null && url.isNotEmpty) return url;
      } catch (_) {
        _markFailed(base);
      }
    }

    return null;
  }

  @override
  Future<int> ping() async {
    for (final base in _healthyNodes(defaultInvidiousNodes)) {
      try {
        final sw = Stopwatch()..start();
        final res = await _dio.get<List<dynamic>>(
          '$base/api/v1/search',
          queryParameters: {'q': 'lofi', 'type': 'video'},
        );
        sw.stop();
        if (res.statusCode == 200) return sw.elapsedMilliseconds;
      } catch (_) {
        _markFailed(base);
      }
    }
    for (final base in _healthyNodes(defaultPipedNodes)) {
      try {
        final sw = Stopwatch()..start();
        final res = await _dio.get<Map<String, dynamic>>(
          '$base/search',
          queryParameters: {'q': 'lofi', 'filter': 'music_songs'},
        );
        sw.stop();
        if (res.statusCode == 200) return sw.elapsedMilliseconds;
      } catch (_) {
        _markFailed(base);
      }
    }
    throw Exception('All Invidious & Piped mirrors unreachable');
  }

  String _extractVideoId(String url) {
    if (url.contains('v=')) {
      return Uri.tryParse('https://x.com$url')?.queryParameters['v'] ?? '';
    }
    return url.split('/').last;
  }
}
