import 'package:flutter/services.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

class YtExtractedAudio {
  const YtExtractedAudio({
    required this.url,
    required this.sourceLabel,
    this.headers,
  });

  final String url;
  final String sourceLabel;
  final Map<String, String>? headers;
}

class YtMusicProvider implements MusicProvider {
  YtMusicProvider() : _yt = YoutubeExplode();

  final YoutubeExplode _yt;
  static const MethodChannel _nativeChannel =
      MethodChannel('com.kuroasae.app/extractor');

  static const Map<String, String> playbackHeaders = {
    'User-Agent':
        'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
  };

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
    final extracted = await extractAudio(track);
    return extracted?.url;
  }

  /// SimpMusic-inspired 3-tier YouTube extraction:
  /// Tier 1: YoutubeApiClient.androidSdkless (fast PO-token-free path)
  /// Tier 2: Native Android NewPipeExtractor (on-device JS cipher/n solver)
  /// Tier 3: YoutubeApiClient.tv
  Future<YtExtractedAudio?> extractAudio(Track track) async {
    String? videoId;
    if (track.provider == id || track.provider == 'piped') {
      videoId = track.id;
    } else {
      final matches =
          await search('${track.title} ${track.artist} audio', limit: 3);
      if (matches.isEmpty) return null;
      videoId = _pickBestMatch(track, matches).id;
    }

    // Tier 1: Fast androidSdkless
    final fastUrl = await _tryExplodeClient(
      videoId,
      YoutubeApiClient.androidSdkless,
      timeout: const Duration(seconds: 5),
    );
    if (fastUrl != null) {
      return YtExtractedAudio(
        url: fastUrl,
        sourceLabel: 'YT Music Direct',
        headers: playbackHeaders,
      );
    }

    // Tier 2: Native Android NewPipeExtractor (on-device Rhino JS cipher solver)
    final nativeUrl = await _tryNewPipeNative(videoId);
    if (nativeUrl != null) {
      return YtExtractedAudio(
        url: nativeUrl,
        sourceLabel: 'YT Native (NewPipe)',
        headers: null,
      );
    }

    // Tier 3: TVHTML5 client
    final tvUrl = await _tryExplodeClient(
      videoId,
      YoutubeApiClient.tv,
      timeout: const Duration(seconds: 4),
    );
    if (tvUrl != null) {
      return YtExtractedAudio(
        url: tvUrl,
        sourceLabel: 'YT Music TV',
        headers: null,
      );
    }

    return null;
  }

  Future<String?> _tryExplodeClient(
    String videoId,
    YoutubeApiClient client, {
    required Duration timeout,
  }) async {
    try {
      final manifest = await _yt.videos.streamsClient
          .getManifest(
            videoId,
            ytClients: [client],
            requireWatchPage: false,
          )
          .timeout(timeout);
      final audioStreams = manifest.audioOnly.toList();
      if (audioStreams.isEmpty) return null;

      final mp4Streams = audioStreams
          .where((s) => s.container.name.toLowerCase().contains('mp4'))
          .toList()
        ..sort(
          (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
        );
      if (mp4Streams.isNotEmpty) {
        return mp4Streams.first.url.toString();
      }
      audioStreams.sort(
        (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
      );
      return audioStreams.first.url.toString();
    } catch (_) {
      return null;
    }
  }

  Future<String?> _tryNewPipeNative(String videoId) async {
    try {
      final res = await _nativeChannel
          .invokeMapMethod<String, dynamic>('extractAudio', {'videoId': videoId})
          .timeout(const Duration(seconds: 9));
      final url = res?['url'] as String?;
      if (url != null && url.isNotEmpty) return url;
    } catch (_) {}
    return null;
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
