import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

/// Internet Archive open audio provider (live concerts, classical, vintage, indie).
class ArchiveProvider implements MusicProvider {
  final Dio _dio = DioClient.instance;

  @override
  String get id => 'archive';

  @override
  String get displayName => 'Archive.org';

  @override
  Future<List<Track>> search(String query, {int limit = 15}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    final res = await _dio.get<Map<String, dynamic>>(
      'https://archive.org/advancedsearch.php',
      queryParameters: {
        'q': '($cleanQuery) AND mediatype:(audio)',
        'fl[]': ['identifier', 'title', 'creator'],
        'rows': limit,
        'output': 'json',
      },
    );

    final docs = res.data?['response']?['docs'] as List<dynamic>?;
    if (docs == null) return const [];

    final tracks = <Track>[];
    for (final raw in docs) {
      if (raw is! Map<String, dynamic>) continue;
      final identifier = (raw['identifier'] ?? '').toString();
      if (identifier.isEmpty) continue;

      final title = _firstString(raw['title']) ?? identifier;
      final artist = _firstString(raw['creator']) ?? 'Internet Archive';

      tracks.add(
        Track(
          id: identifier,
          title: title,
          artist: artist,
          album: 'Internet Archive',
          artworkUrl: 'https://archive.org/services/img/$identifier',
          duration: Duration.zero,
          provider: id,
          trackUrl: 'https://archive.org/details/$identifier',
        ),
      );
    }
    return tracks;
  }

  @override
  Future<List<Track>> getTrending({int limit = 10}) async {
    return search('instrumental ambient piano', limit: limit);
  }

  @override
  Future<String?> getStreamUrl(Track track) async {
    String identifier = track.id;
    if (track.provider != id) {
      final matches = await search('${track.title} ${track.artist}', limit: 2);
      if (matches.isEmpty) return null;
      identifier = matches.first.id;
    }

    final res = await _dio.get<Map<String, dynamic>>(
      'https://archive.org/metadata/$identifier',
    );
    final files = res.data?['files'] as List<dynamic>?;
    if (files == null) return null;

    for (final raw in files) {
      if (raw is! Map<String, dynamic>) continue;
      final name = (raw['name'] ?? '').toString();
      final lower = name.toLowerCase();
      if (lower.endsWith('.mp3') ||
          lower.endsWith('.m4a') ||
          lower.endsWith('.ogg')) {
        return 'https://archive.org/download/$identifier/${Uri.encodeComponent(name)}';
      }
    }
    return null;
  }

  @override
  Future<int> ping() async {
    final sw = Stopwatch()..start();
    await _dio.get<Map<String, dynamic>>(
      'https://archive.org/advancedsearch.php',
      queryParameters: {
        'q': 'mediatype:(audio)',
        'rows': 1,
        'output': 'json',
      },
    );
    sw.stop();
    return sw.elapsedMilliseconds;
  }

  String? _firstString(dynamic value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is List && value.isNotEmpty) return value.first.toString();
    return null;
  }
}
