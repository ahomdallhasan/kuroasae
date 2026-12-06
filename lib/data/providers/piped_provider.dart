import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

/// Multi-instance Piped API provider that rotates across healthy public nodes.
class PipedProvider implements MusicProvider {
  PipedProvider({this.customBaseUrl});

  String? customBaseUrl;

  static const List<String> defaultInstances = [
    'https://pipedapi.kavin.rocks',
    'https://pipedapi.tokhmi.xyz',
    'https://pipedapi.moomoo.me',
    'https://pipedapi.adminforge.de',
    'https://api.piped.private.coffee',
  ];

  final Dio _dio = DioClient.instance;

  @override
  String get id => 'piped';

  @override
  String get displayName => 'Piped Pool';

  List<String> get _instances {
    final list = <String>[];
    if (customBaseUrl != null && customBaseUrl!.trim().isNotEmpty) {
      list.add(customBaseUrl!.trim().replaceAll(RegExp(r'/+$'), ''));
    }
    for (final base in defaultInstances) {
      if (!list.contains(base)) list.add(base);
    }
    return list;
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    for (final base in _instances) {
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
        // Try next healthy Piped instance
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
      final matches = await search('${track.title} ${track.artist}', limit: 3);
      if (matches.isEmpty) return null;
      videoId = matches.first.id;
    }

    for (final base in _instances) {
      try {
        final res = await _dio.get<Map<String, dynamic>>('$base/streams/$videoId');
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
        // Rotate to next instance
      }
    }
    return null;
  }

  @override
  Future<int> ping() async {
    for (final base in _instances) {
      try {
        final sw = Stopwatch()..start();
        final res = await _dio.get<Map<String, dynamic>>(
          '$base/search',
          queryParameters: {'q': 'lofi', 'filter': 'music_songs'},
        );
        sw.stop();
        if (res.statusCode == 200) return sw.elapsedMilliseconds;
      } catch (_) {}
    }
    throw Exception('All Piped instances unreachable');
  }

  String _extractVideoId(String url) {
    if (url.contains('v=')) {
      return Uri.tryParse('https://x.com$url')?.queryParameters['v'] ?? '';
    }
    return url.split('/').last;
  }
}
