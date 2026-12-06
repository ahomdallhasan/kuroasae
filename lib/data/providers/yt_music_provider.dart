import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/network/dio_client.dart';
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
  final Dio _dio = DioClient.instance;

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

  /// Uses YouTube Music WEB_REMIX InnerTube JSON API directly (~900ms, official audio tracks),
  /// with fallback to standard YouTube WEB InnerTube search (bypasses youtube_explode_dart getT bug).
  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    try {
      final ytmTracks = await _searchYtMusicInnerTube(cleanQuery, limit: limit);
      if (ytmTracks.isNotEmpty) return ytmTracks;
    } catch (_) {}

    return _searchYoutubeWebInnerTube(cleanQuery, limit: limit);
  }

  Future<List<Track>> _searchYtMusicInnerTube(
    String query, {
    required int limit,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
      options: Options(
        headers: const {
          'Origin': 'https://music.youtube.com',
          'Referer': 'https://music.youtube.com/',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        },
      ),
      data: {
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20250312.01.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'query': query,
        'params': 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D', // Songs filter
      },
    );

    final rows = _collectByKey(res.data, 'musicResponsiveListItemRenderer');
    final tracks = <Track>[];
    for (final m in rows) {
      final vid = (m['playlistItemData']?['videoId'] ??
              m['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
                  ?['musicPlayButtonRenderer']?['playNavigationEndpoint']
                  ?['watchEndpoint']?['videoId'] ??
              '')
          .toString();
      if (vid.isEmpty) continue;

      final cols = m['flexColumns'] as List<dynamic>?;
      final titleRuns = _flexColumnRuns(cols, 0);
      final title = (titleRuns.firstOrNull as Map<String, dynamic>?)?['text']
          ?.toString();
      if (title == null || title.isEmpty) continue;

      final subRuns = _flexColumnRuns(cols, 1);
      final subText = subRuns
          .whereType<Map<String, dynamic>>()
          .map((e) => (e['text'] ?? '').toString())
          .join('');
      final parsedMeta = parseYtMusicSubtitle(subText);

      final thumbs = m['thumbnail']?['musicThumbnailRenderer']?['thumbnail']
          ?['thumbnails'] as List<dynamic>?;
      var thumbUrl = (thumbs != null && thumbs.isNotEmpty)
          ? (thumbs.last['url'] ?? '').toString()
          : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg';
      if (thumbUrl.contains('lh3.googleusercontent.com') &&
          thumbUrl.contains('=w')) {
        thumbUrl = thumbUrl.replaceAll(
          RegExp(r'=w\d+-h\d+[^&]*'),
          '=w544-h544-l90-rj',
        );
      }

      tracks.add(
        Track(
          id: vid,
          title: title,
          artist: parsedMeta.artist,
          album: parsedMeta.album,
          artworkUrl: thumbUrl,
          duration: parsedMeta.duration,
          provider: id,
          trackUrl: 'https://music.youtube.com/watch?v=$vid',
        ),
      );
      if (tracks.length >= limit) break;
    }
    return tracks;
  }

  Future<List<Track>> _searchYoutubeWebInnerTube(
    String query, {
    required int limit,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      'https://www.youtube.com/youtubei/v1/search?prettyPrint=false',
      data: {
        'context': {
          'client': {
            'clientName': 'WEB',
            'clientVersion': '2.20250312.04.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'query': query,
        'params': 'EgIQAQ%3D%3D',
      },
    );

    final videos = _collectByKey(res.data, 'videoRenderer');
    final tracks = <Track>[];
    for (final v in videos) {
      final vid = (v['videoId'] ?? '').toString();
      if (vid.isEmpty) continue;
      final title = ((v['title']?['runs'] as List<dynamic>?)?.firstOrNull
              ?['text'] ??
          '')
          .toString();
      if (title.isEmpty) continue;

      final author = ((v['ownerText']?['runs'] as List<dynamic>?)?.firstOrNull
              ?['text'] ??
          'YouTube')
          .toString()
          .replaceAll(' - Topic', '')
          .trim();
      final lenText = (v['lengthText']?['simpleText'] ?? '').toString();
      final dur = parseDurationLabel(lenText);
      if (dur == Duration.zero) continue; // skip live streams

      final thumbs = v['thumbnail']?['thumbnails'] as List<dynamic>?;
      final thumbUrl = (thumbs != null && thumbs.isNotEmpty)
          ? (thumbs.last['url'] ?? '').toString()
          : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg';

      tracks.add(
        Track(
          id: vid,
          title: title,
          artist: author,
          album: 'YouTube',
          artworkUrl: thumbUrl,
          duration: dur,
          provider: id,
          trackUrl: 'https://www.youtube.com/watch?v=$vid',
        ),
      );
      if (tracks.length >= limit) break;
    }
    return tracks;
  }

  @override
  Future<List<Track>> getTrending({int limit = 15}) async {
    return search('anime opening lofi jpop trending music', limit: limit);
  }

  /// Fetches related "Radio" tracks for Endless Autoplay via WEB_REMIX /next.
  Future<List<Track>> getRelatedTracks(
    String videoId, {
    int limit = 20,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      'https://music.youtube.com/youtubei/v1/next?prettyPrint=false',
      options: Options(
        headers: const {
          'Origin': 'https://music.youtube.com',
          'Referer': 'https://music.youtube.com/',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        },
      ),
      data: {
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20250312.01.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'videoId': videoId,
        'playlistId': 'RDAMVM$videoId',
        'isAudioOnly': true,
      },
    );
    return _parsePanelTracks(res.data, skipVideoId: videoId, limit: limit);
  }

  /// Fetches tracks & playlist title for any YouTube / YT Music playlist ID.
  Future<({String title, List<Track> tracks})> fetchPlaylist(
    String playlistId, {
    int limit = 60,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      'https://music.youtube.com/youtubei/v1/next?prettyPrint=false',
      options: Options(
        headers: const {
          'Origin': 'https://music.youtube.com',
          'Referer': 'https://music.youtube.com/',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        },
      ),
      data: {
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20250312.01.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'playlistId': playlistId,
        'isAudioOnly': true,
      },
    );

    final subtitleRuns = res.data?['contents']
        ?['singleColumnMusicWatchNextResultsRenderer']?['tabbedRenderer']
        ?['watchNextTabbedResultsRenderer']?['tabs']?[0]?['tabRenderer']
        ?['content']?['musicQueueRenderer']?['header']
        ?['musicQueueHeaderRenderer']?['subtitle']?['runs'];
    String title = 'YouTube Playlist';
    if (subtitleRuns is List && subtitleRuns.isNotEmpty) {
      final first = subtitleRuns.first;
      if (first is Map && first['text'] != null) {
        title = first['text'].toString();
      }
    }

    final tracks = _parsePanelTracks(res.data, limit: limit);
    return (title: title, tracks: tracks);
  }

  List<Track> _parsePanelTracks(
    dynamic data, {
    String? skipVideoId,
    int limit = 25,
  }) {
    final rows = _collectByKey(data, 'playlistPanelVideoRenderer');
    final tracks = <Track>[];
    final seen = <String>{};

    for (final r in rows) {
      final vid = (r['videoId'] ?? '').toString();
      if (vid.isEmpty || vid == skipVideoId || !seen.add(vid)) continue;

      final titleRuns = r['title']?['runs'] as List<dynamic>?;
      final title = (titleRuns?.firstOrNull as Map<String, dynamic>?)?['text']
          ?.toString();
      if (title == null || title.isEmpty) continue;

      final bylineRuns = r['longBylineText']?['runs'] as List<dynamic>? ??
          r['shortBylineText']?['runs'] as List<dynamic>? ??
          const [];
      final bylineText = bylineRuns
          .whereType<Map<String, dynamic>>()
          .map((e) => (e['text'] ?? '').toString())
          .join('');
      final parsed = parseYtMusicSubtitle(bylineText);

      final lenText = (r['lengthText']?['runs'] as List<dynamic>?)
              ?.firstOrNull?['text']
              ?.toString() ??
          '';
      final dur = lenText.isNotEmpty ? parseDurationLabel(lenText) : parsed.duration;

      final thumbs = r['thumbnail']?['thumbnails'] as List<dynamic>?;
      var thumbUrl = (thumbs != null && thumbs.isNotEmpty)
          ? (thumbs.last['url'] ?? '').toString()
          : 'https://i.ytimg.com/vi/$vid/hqdefault.jpg';
      if (thumbUrl.contains('lh3.googleusercontent.com') &&
          thumbUrl.contains('=w')) {
        thumbUrl = thumbUrl.replaceAll(
          RegExp(r'=w\d+-h\d+[^&]*'),
          '=w544-h544-l90-rj',
        );
      }

      tracks.add(
        Track(
          id: vid,
          title: title,
          artist: parsed.artist,
          album: parsed.album,
          artworkUrl: thumbUrl,
          duration: dur,
          provider: id,
          trackUrl: 'https://music.youtube.com/watch?v=$vid',
        ),
      );
      if (tracks.length >= limit) break;
    }
    return tracks;
  }

  @override
  Future<String?> getStreamUrl(Track track) async {
    final extracted = await extractAudio(track);
    return extracted?.url;
  }

  /// SimpMusic-grade 3-tier YouTube stream extraction:
  /// Tier 1: Native Android Faraday QuickJS -> PipePipe API -> BravePipe (full track, past 1 MB)
  /// Tier 2: YoutubeApiClient.androidSdkless (checked past 1 MB)
  /// Tier 3: YoutubeApiClient.tv (checked past 1 MB)
  Future<YtExtractedAudio?> extractAudio(Track track) async {
    String? videoId;
    if (track.provider == id || track.provider == 'piped') {
      videoId = track.id;
    } else {
      final matches = await search('${track.title} ${track.artist}', limit: 3);
      if (matches.isEmpty) return null;
      videoId = _pickBestMatch(track, matches).id;
    }

    // Tier 1: Native Android Faraday QuickJS / PipePipe / BravePipe
    final native = await _tryNewPipeNative(videoId);
    if (native != null) {
      return native;
    }

    // Tier 2: androidSdkless (only accepted if playable past 1 MB)
    final fastUrl = await _tryExplodeClient(
      videoId,
      YoutubeApiClient.androidSdkless,
      timeout: const Duration(seconds: 5),
    );
    if (fastUrl != null && await _verifyRangeOk(fastUrl, playbackHeaders)) {
      return YtExtractedAudio(
        url: fastUrl,
        sourceLabel: 'YT Music Direct',
        headers: playbackHeaders,
      );
    }

    // Tier 3: TVHTML5 client
    final tvUrl = await _tryExplodeClient(
      videoId,
      YoutubeApiClient.tv,
      timeout: const Duration(seconds: 4),
    );
    if (tvUrl != null && await _verifyRangeOk(tvUrl, null)) {
      return YtExtractedAudio(
        url: tvUrl,
        sourceLabel: 'YT Music TV',
        headers: null,
      );
    }

    return null;
  }

  Future<bool> _verifyRangeOk(
    String url,
    Map<String, String>? headers,
  ) async {
    try {
      final res0 = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (s) => s != null && s < 500,
          headers: {
            ...?headers,
            'Range': 'bytes=0-255',
          },
        ),
      );
      if (res0.statusCode == null ||
          res0.statusCode! < 200 ||
          res0.statusCode! >= 300) {
        return false;
      }

      // Verify past 1 MB gate if total stream size exceeds 1.1 MB
      final cr = res0.headers.value('content-range');
      final total = cr != null && cr.contains('/')
          ? int.tryParse(cr.split('/').last.trim())
          : null;
      if (total != null && total > 1100000) {
        final res1Mb = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            validateStatus: (s) => s != null && s < 500,
            headers: {
              ...?headers,
              'Range': 'bytes=1048576-1048831',
            },
          ),
        );
        return res1Mb.statusCode != null &&
            res1Mb.statusCode! >= 200 &&
            res1Mb.statusCode! < 300;
      }
      return true;
    } catch (_) {
      return false;
    }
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

  Future<YtExtractedAudio?> _tryNewPipeNative(String videoId) async {
    try {
      final res = await _nativeChannel
          .invokeMapMethod<String, dynamic>('extractAudio', {'videoId': videoId})
          .timeout(const Duration(seconds: 14));
      final url = res?['url'] as String?;
      final tier = res?['tier'] as String? ?? 'PipePipe';
      if (url != null && url.isNotEmpty) {
        return YtExtractedAudio(
          url: url,
          sourceLabel: 'YT ($tier)',
          headers: null,
        );
      }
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
    final tracks = await _searchYtMusicInnerTube('lofi', limit: 1);
    sw.stop();
    if (tracks.isEmpty) throw Exception('Empty InnerTube response');
    return sw.elapsedMilliseconds;
  }

  static List<dynamic> _flexColumnRuns(List<dynamic>? cols, int index) {
    if (cols == null || index >= cols.length) return const [];
    final item = cols[index];
    if (item is! Map<String, dynamic>) return const [];
    final renderer = item['musicResponsiveListItemFlexColumnRenderer'];
    if (renderer is! Map<String, dynamic>) return const [];
    final text = renderer['text'];
    if (text is! Map<String, dynamic>) return const [];
    final runs = text['runs'];
    return runs is List<dynamic> ? runs : const [];
  }

  static List<Map<String, dynamic>> _collectByKey(
    dynamic node,
    String targetKey,
  ) {
    final out = <Map<String, dynamic>>[];
    void walk(dynamic n) {
      if (n is Map<String, dynamic>) {
        final match = n[targetKey];
        if (match is Map<String, dynamic>) {
          out.add(match);
        } else {
          for (final v in n.values) {
            walk(v);
          }
        }
      } else if (n is List) {
        for (final item in n) {
          walk(item);
        }
      }
    }

    walk(node);
    return out;
  }

  static ({String artist, String album, Duration duration}) parseYtMusicSubtitle(
    String sub,
  ) {
    final parts = sub
        .split('•')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    var duration = Duration.zero;
    if (parts.isNotEmpty) {
      final lastDur = parseDurationLabel(parts.last);
      if (lastDur > Duration.zero) {
        duration = lastDur;
        parts.removeLast();
      }
    }
    final artist = parts.isNotEmpty ? parts.first : 'YouTube Music';
    final album = parts.length >= 2 ? parts[1] : 'YouTube Music';
    return (artist: artist, album: album, duration: duration);
  }

  static Duration parseDurationLabel(String raw) {
    final parts = raw.trim().split(':').map(int.tryParse).toList();
    if (parts.any((e) => e == null)) return Duration.zero;
    if (parts.length == 2) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!);
    }
    if (parts.length == 3) {
      return Duration(
        hours: parts[0]!,
        minutes: parts[1]!,
        seconds: parts[2]!,
      );
    }
    return Duration.zero;
  }

  void dispose() => _yt.close();
}
