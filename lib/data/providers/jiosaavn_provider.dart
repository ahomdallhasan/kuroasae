import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

/// Public Saavn API mirror pool — great for Bangla, Hindi, and South Asian 320kbps tracks.
class JioSaavnProvider implements MusicProvider {
  JioSaavnProvider({this.customBaseUrl});

  String? customBaseUrl;

  static const List<String> defaultMirrors = [
    'https://saavn.dev/api',
    'https://jiosaavn-api-privatecvc2.vercel.app',
  ];

  final Dio _dio = DioClient.instance;

  @override
  String get id => 'jiosaavn';

  @override
  String get displayName => 'Saavn HD';

  List<String> get _mirrors {
    final list = <String>[];
    if (customBaseUrl != null && customBaseUrl!.trim().isNotEmpty) {
      list.add(customBaseUrl!.trim().replaceAll(RegExp(r'/+$'), ''));
    }
    for (final m in defaultMirrors) {
      if (!list.contains(m)) list.add(m);
    }
    return list;
  }

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    for (final base in _mirrors) {
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          '$base/search/songs',
          queryParameters: {'query': cleanQuery, 'limit': limit},
        );
        final results = (res.data?['data']?['results'] as List<dynamic>?) ??
            (res.data?['results'] as List<dynamic>?);
        if (results == null || results.isEmpty) continue;

        final tracks = <Track>[];
        for (final raw in results) {
          if (raw is! Map<String, dynamic>) continue;
          final parsed = _parseSong(raw);
          if (parsed != null) tracks.add(parsed);
        }
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {}
    }
    return const [];
  }

  @override
  Future<List<Track>> getTrending({int limit = 15}) async {
    return search('top hindi bangla hits', limit: limit);
  }

  @override
  Future<String?> getStreamUrl(Track track) async {
    if (track.provider == id &&
        track.streamUrl != null &&
        track.streamUrl!.isNotEmpty) {
      return track.streamUrl;
    }
    final matches = await search('${track.title} ${track.artist}', limit: 3);
    if (matches.isEmpty) return null;
    return matches.first.streamUrl;
  }

  @override
  Future<int> ping() async {
    for (final base in _mirrors) {
      try {
        final sw = Stopwatch()..start();
        final res = await _dio.get<Map<String, dynamic>>(
          '$base/search/songs',
          queryParameters: {'query': 'arijit', 'limit': 1},
        );
        sw.stop();
        if (res.statusCode == 200) return sw.elapsedMilliseconds;
      } catch (_) {}
    }
    throw Exception('All Saavn mirrors unreachable');
  }

  Track? _parseSong(Map<String, dynamic> raw) {
    final songId = (raw['id'] ?? '').toString();
    if (songId.isEmpty) return null;

    final title = _unescape((raw['name'] ?? raw['title'] ?? 'Unknown').toString());
    final artist = _extractArtists(raw);
    final album = _unescape(
      (raw['album'] is Map ? raw['album']['name'] : raw['album'])?.toString() ?? '',
    );
    final artwork = _pickHighestUrl(raw['image']);
    final download = _pickHighestUrl(raw['downloadUrl']);
    final durationSec = int.tryParse((raw['duration'] ?? '0').toString()) ?? 0;

    return Track(
      id: songId,
      title: title,
      artist: artist.isEmpty ? 'Unknown Artist' : artist,
      album: album,
      artworkUrl: artwork,
      duration: Duration(seconds: durationSec),
      provider: id,
      trackUrl: (raw['url'] ?? '').toString(),
      streamUrl: download.isEmpty ? null : download,
    );
  }

  String _extractArtists(Map<String, dynamic> raw) {
    final artistsMap = raw['artists'];
    if (artistsMap is Map && artistsMap['primary'] is List) {
      final names = (artistsMap['primary'] as List)
          .whereType<Map>()
          .map((e) => (e['name'] ?? '').toString())
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) return _unescape(names.join(', '));
    }
    return _unescape((raw['primaryArtists'] ?? '').toString());
  }

  String _pickHighestUrl(dynamic items) {
    if (items is! List || items.isEmpty) return '';
    final list = items.whereType<Map>().toList();
    if (list.isEmpty) return '';
    return (list.last['url'] ?? list.last['link'] ?? '').toString();
  }

  String _unescape(String input) {
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&amp;', '&');
  }
}
