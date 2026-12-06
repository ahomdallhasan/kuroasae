import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

class YtMusicProvider implements MusicProvider {
  YtMusicProvider() : _yt = YoutubeExplode();

  final YoutubeExplode _yt;

  @override
  String get id => 'yt_music';

  @override
  String get displayName => 'YT Music';

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    final searchList = await _yt.search.search(cleanQuery);
    final tracks = <Track>[];

    for (final video in searchList) {
      if (video.isLive) continue;
      final dur = video.duration ?? Duration.zero;
      // Skip >25 min podcasts/compilations during music search unless few results
      if (dur.inMinutes > 25 && tracks.length >= 5) continue;

      tracks.add(
        Track(
          id: video.id.value,
          title: video.title,
          artist: video.author.replaceAll(' - Topic', '').trim(),
          album: 'YouTube Music',
          artworkUrl: video.thumbnails.highResUrl,
          duration: dur,
          provider: id,
          trackUrl: video.url,
        ),
      );
      if (tracks.length >= limit) break;
    }
    return tracks;
  }

  @override
  Future<List<Track>> getTrending({int limit = 15}) async {
    return search('anime opening lofi jpop trending music audio', limit: limit);
  }

  @override
  Future<String?> getStreamUrl(Track track) async {
    String? videoId;
    if (track.provider == id || track.provider == 'piped') {
      videoId = track.id;
    } else {
      final matches = await search('${track.title} ${track.artist} audio', limit: 3);
      if (matches.isEmpty) return null;
      videoId = _pickBestMatch(track, matches).id;
    }

    final manifest = await _yt.videos.streamsClient.getManifest(
      videoId,
      ytClients: [YoutubeApiClient.androidVr, YoutubeApiClient.ios],
    );
    final audioStreams = manifest.audioOnly.toList();
    if (audioStreams.isEmpty) return null;

    // Prefer m4a/mp4a for maximum ExoPlayer/Media3 stability on Android
    final mp4Streams = audioStreams
        .where((s) => s.container.name.toLowerCase().contains('mp4'))
        .toList()
      ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));

    if (mp4Streams.isNotEmpty) {
      return mp4Streams.first.url.toString();
    }

    audioStreams.sort(
      (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
    );
    return audioStreams.first.url.toString();
  }

  Track _pickBestMatch(Track target, List<Track> candidates) {
    if (target.duration.inSeconds <= 0) return candidates.first;
    candidates.sort((a, b) {
      final diffA = (a.duration.inSeconds - target.duration.inSeconds).abs();
      final diffB = (b.duration.inSeconds - target.duration.inSeconds).abs();
      return diffA.compareTo(diffB);
    });
    return candidates.first;
  }

  @override
  Future<int> ping() async {
    final sw = Stopwatch()..start();
    await _yt.search.search('lofi', filter: TypeFilters.video);
    sw.stop();
    return sw.elapsedMilliseconds;
  }

  void dispose() => _yt.close();
}
