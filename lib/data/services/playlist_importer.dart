import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/models/track.dart';
import '../providers/yt_music_provider.dart';

class ImportedPlaylistResult {
  const ImportedPlaylistResult({
    required this.name,
    required this.tracks,
    required this.sourceLabel,
  });

  final String name;
  final List<Track> tracks;
  final String sourceLabel;
}

/// Imports public playlists from Spotify or YouTube / YouTube Music with zero API keys.
class PlaylistImportService {
  PlaylistImportService({required YtMusicProvider ytProvider})
      : _yt = ytProvider;

  final YtMusicProvider _yt;
  final Dio _dio = DioClient.instance;

  Future<ImportedPlaylistResult> importFromUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || trimmed.isEmpty) {
      throw Exception('Please paste a valid Spotify or YouTube playlist link.');
    }

    // 1. Spotify Playlist URL
    final spMatch = RegExp(
      r'open\.spotify\.com/(?:intl-[a-z-]+/)?playlist/([a-zA-Z0-9]+)',
    ).firstMatch(trimmed);
    if (spMatch != null) {
      return _importSpotifyPlaylist(spMatch.group(1)!);
    }

    // 2. YouTube / YouTube Music Playlist URL
    final listId = uri.queryParameters['list'];
    if (listId != null && listId.isNotEmpty) {
      final res = await _yt.fetchPlaylist(listId);
      if (res.tracks.isEmpty) {
        throw Exception('No tracks found in that YouTube playlist.');
      }
      return ImportedPlaylistResult(
        name: res.title,
        tracks: res.tracks,
        sourceLabel: 'YouTube',
      );
    }

    throw Exception(
      'Unsupported link. Paste a Spotify (open.spotify.com/playlist/...) or YouTube (?list=...) URL.',
    );
  }

  Future<ImportedPlaylistResult> _importSpotifyPlaylist(String playlistId) async {
    final res = await _dio.get<String>(
      'https://open.spotify.com/embed/playlist/$playlistId',
      options: Options(
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        },
      ),
    );
    final html = res.data ?? '';
    final match = RegExp(
      r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (match == null) {
      throw Exception('Could not read Spotify playlist (make sure it is Public).');
    }

    final json = jsonDecode(match.group(1)!) as Map<String, dynamic>;
    final entity = json['props']?['pageProps']?['state']?['data']?['entity']
        as Map<String, dynamic>?;
    if (entity == null) {
      throw Exception('Spotify playlist data unavailable.');
    }

    final name = (entity['name'] ?? 'Spotify Playlist').toString();
    final coverSources = entity['coverArt']?['sources'] as List<dynamic>?;
    final coverUrl = (coverSources != null && coverSources.isNotEmpty)
        ? (coverSources.last['url'] ?? '').toString()
        : '';

    final trackList = entity['trackList'] as List<dynamic>? ?? const [];
    final tracks = <Track>[];
    for (final raw in trackList) {
      if (raw is! Map<String, dynamic>) continue;
      final title = (raw['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final artist = (raw['subtitle'] ?? 'Unknown Artist').toString().trim();
      final uid = (raw['uid'] ?? raw['uri'] ?? '$title-$artist').toString();
      final durMs = (raw['duration'] as num?)?.toInt() ?? 0;

      tracks.add(
        Track(
          id: uid,
          title: title,
          artist: artist,
          album: name,
          artworkUrl: coverUrl,
          duration: Duration(milliseconds: durMs),
          provider: 'spotify_import',
          trackUrl: 'https://open.spotify.com/playlist/$playlistId',
        ),
      );
    }

    if (tracks.isEmpty) {
      throw Exception('This Spotify playlist appears to be empty.');
    }

    return ImportedPlaylistResult(
      name: name,
      tracks: tracks,
      sourceLabel: 'Spotify',
    );
  }
}
