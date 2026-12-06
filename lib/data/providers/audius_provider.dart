import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

/// Official free decentralized Audius API (zero API key required).
class AudiusProvider implements MusicProvider {
  AudiusProvider({this.customBaseUrl});

  String? customBaseUrl;
  String? _cachedHost;

  final Dio _dio = DioClient.instance;

  @override
  String get id => 'audius';

  @override
  String get displayName => 'Audius';

  Future<String> _resolveHost() async {
    if (customBaseUrl != null && customBaseUrl!.trim().isNotEmpty) {
      return customBaseUrl!.trim().replaceAll(RegExp(r'/+$'), '');
    }
    if (_cachedHost != null) return _cachedHost!;
    try {
      final res = await _dio.get<Map<String, dynamic>>('https://api.audius.co');
      final hosts = res.data?['data'] as List<dynamic>?;
      if (hosts != null && hosts.isNotEmpty) {
        _cachedHost = hosts.first.toString();
        return _cachedHost!;
      }
    } catch (_) {}
    return 'https://discoveryprovider.audius.co';
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    final host = await _resolveHost();
    final res = await _dio.get<Map<String, dynamic>>(
      '$host/v1/tracks/search',
      queryParameters: {'query': cleanQuery, 'app_name': 'Kuroasae'},
    );

    final data = res.data?['data'] as List<dynamic>?;
    if (data == null) return const [];

    return _parseTracks(data, host, limit);
  }

  @override
  Future<List<Track>> getTrending({int limit = 15}) async {
    final host = await _resolveHost();
    final res = await _dio.get<Map<String, dynamic>>(
      '$host/v1/tracks/trending',
      queryParameters: {'app_name': 'Kuroasae', 'time': 'week'},
    );
    final data = res.data?['data'] as List<dynamic>?;
    if (data == null) return const [];
    return _parseTracks(data, host, limit);
  }

  @override
  Future<String?> getStreamUrl(Track track) async {
    if (track.provider == id) {
      final host = await _resolveHost();
      return '$host/v1/tracks/${track.id}/stream?app_name=Kuroasae';
    }
    final matches = await search('${track.title} ${track.artist}', limit: 2);
    if (matches.isEmpty) return null;
    final host = await _resolveHost();
    return '$host/v1/tracks/${matches.first.id}/stream?app_name=Kuroasae';
  }

  @override
  Future<int> ping() async {
    final sw = Stopwatch()..start();
    final host = await _resolveHost();
    await _dio.get<Map<String, dynamic>>(
      '$host/v1/tracks/trending',
      queryParameters: {'app_name': 'Kuroasae', 'limit': 1},
    );
    sw.stop();
    return sw.elapsedMilliseconds;
  }

  List<Track> _parseTracks(List<dynamic> data, String host, int limit) {
    final tracks = <Track>[];
    for (final raw in data) {
      if (raw is! Map<String, dynamic>) continue;
      final trackId = (raw['id'] ?? '').toString();
      if (trackId.isEmpty) continue;
      final user = raw['user'] as Map<String, dynamic>?;
      final artworkMap = raw['artwork'] as Map<String, dynamic>?;
      final artwork = (artworkMap?['480x480'] ??
              artworkMap?['150x150'] ??
              artworkMap?['1000x1000'] ??
              '')
          .toString();

      final durationSec = (raw['duration'] as num?)?.toInt() ?? 0;
      tracks.add(
        Track(
          id: trackId,
          title: (raw['title'] ?? 'Unknown').toString(),
          artist: (user?['name'] ?? 'Unknown Artist').toString(),
          album: (raw['genre'] ?? 'Audius').toString(),
          artworkUrl: artwork,
          duration: Duration(seconds: durationSec),
          provider: id,
          trackUrl: 'https://audius.co${raw['permalink'] ?? ''}',
          streamUrl: '$host/v1/tracks/$trackId/stream?app_name=Kuroasae',
        ),
      );
      if (tracks.length >= limit) break;
    }
    return tracks;
  }
}
