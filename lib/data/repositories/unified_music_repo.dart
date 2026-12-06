import 'dart:async';
import 'dart:io';

import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';
import '../providers/archive_provider.dart';
import '../providers/audius_provider.dart';
import '../providers/jiosaavn_provider.dart';
import '../providers/piped_provider.dart';
import '../providers/yt_music_provider.dart';
import '../services/playlist_importer.dart';
import 'library_repo.dart';

class ResolvedStream {
  const ResolvedStream({
    required this.uri,
    required this.usedProviderId,
    required this.usedProviderName,
    required this.isLocal,
    required this.fallbackUsed,
    this.headers,
    this.fromCache = false,
  });

  final String uri;
  final String usedProviderId;
  final String usedProviderName;
  final bool isLocal;
  final bool fallbackUsed;
  final Map<String, String>? headers;
  final bool fromCache;
}

class SearchResponse {
  const SearchResponse({
    required this.tracks,
    required this.errorsByProvider,
  });

  final List<Track> tracks;
  final Map<String, String> errorsByProvider;
}

class _CachedStream {
  _CachedStream(this.resolved, this.expiresAt);
  final ResolvedStream resolved;
  final DateTime expiresAt;
}

/// Central Multi-Server Engine (SimpMusic-inspired):
/// - Persistent SQLite stream_cache (survives restarts, tracks ?expire= epoch)
/// - In-memory hot cache + zero-ms direct streamUrl fast path
/// - Tiered YT extraction (androidSdkless -> Native NewPipeExtractor -> TV)
/// - Parallel fallback race across healthy backup servers
class UnifiedMusicRepository {
  UnifiedMusicRepository({this.libraryRepo}) {
    _yt = YtMusicProvider();
    _piped = PipedProvider();
    _saavn = JioSaavnProvider();
    _audius = AudiusProvider();
    _archive = ArchiveProvider();

    _providers = {
      _yt.id: _yt,
      _saavn.id: _saavn,
      _piped.id: _piped,
      _audius.id: _audius,
      _archive.id: _archive,
    };
  }

  final LibraryRepository? libraryRepo;
  late final YtMusicProvider _yt;
  late final PipedProvider _piped;
  late final JioSaavnProvider _saavn;
  late final AudiusProvider _audius;
  late final ArchiveProvider _archive;
  late final Map<String, MusicProvider> _providers;

  final Map<String, _CachedStream> _streamCache = {};

  static const List<ServerConfig> defaultConfigs = [
    ServerConfig(
      id: 'yt_music',
      name: 'YT Music + NewPipe',
      subtitle: 'androidSdkless + Native NewPipeExtractor JS solver',
      priority: 1,
      isEnabled: true,
    ),
    ServerConfig(
      id: 'jiosaavn',
      name: 'Saavn HD Direct',
      subtitle: 'Bangla, Hindi & Bollywood 320kbps AAC (~250ms)',
      priority: 2,
      isEnabled: true,
    ),
    ServerConfig(
      id: 'piped',
      name: 'Invidious / Piped',
      subtitle: 'Auto-rotating YouTube mirror nodes',
      priority: 3,
      isEnabled: true,
    ),
    ServerConfig(
      id: 'audius',
      name: 'Audius Open',
      subtitle: 'Decentralized indie & electronic music',
      priority: 4,
      isEnabled: true,
    ),
    ServerConfig(
      id: 'archive',
      name: 'Archive.org',
      subtitle: 'Open live recordings & classic audio',
      priority: 5,
      isEnabled: false,
    ),
  ];

  void applyConfigs(List<ServerConfig> configs) {
    for (final cfg in configs) {
      if (cfg.id == 'piped') {
        _piped.customBaseUrl = cfg.customBaseUrl;
      } else if (cfg.id == 'jiosaavn') {
        _saavn.customBaseUrl = cfg.customBaseUrl;
      } else if (cfg.id == 'audius') {
        _audius.customBaseUrl = cfg.customBaseUrl;
      }
    }
  }

  MusicProvider? providerById(String id) => _providers[id];

  Future<SearchResponse> searchAll(
    String query, {
    required List<ServerConfig> configs,
    String? onlyProviderId,
    int limitPerProvider = 12,
  }) async {
    final active = configs
        .where((c) => c.isEnabled)
        .where((c) => onlyProviderId == null || c.id == onlyProviderId)
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));

    if (active.isEmpty || query.trim().isEmpty) {
      return const SearchResponse(tracks: [], errorsByProvider: {});
    }

    final resultsByProvider = <String, List<Track>>{};
    final errors = <String, String>{};

    await Future.wait(
      active.map((cfg) async {
        final provider = _providers[cfg.id];
        if (provider == null) return;
        try {
          final items = await provider
              .search(query, limit: limitPerProvider)
              .timeout(const Duration(seconds: 7));
          resultsByProvider[cfg.id] = items;
        } catch (e) {
          errors[cfg.name] = e.toString();
        }
      }),
    );

    final merged = <Track>[];
    final seenIds = <String>{};
    var index = 0;
    while (true) {
      var addedInRound = false;
      for (final cfg in active) {
        final list = resultsByProvider[cfg.id];
        if (list == null || index >= list.length) continue;
        addedInRound = true;
        final track = list[index];
        if (seenIds.add(track.uniqueKey)) {
          merged.add(track);
        }
      }
      if (!addedInRound) break;
      index++;
    }

    return SearchResponse(tracks: merged, errorsByProvider: errors);
  }

  Future<List<Track>> fetchTrending({
    required List<ServerConfig> configs,
  }) async {
    final active = configs.where((c) => c.isEnabled).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    if (active.isEmpty) return const [];

    final all = <Track>[];
    final topTwo = active.take(2).toList();
    await Future.wait(
      topTwo.map((cfg) async {
        final provider = _providers[cfg.id];
        if (provider == null) return;
        try {
          final list = await provider
              .getTrending(limit: 10)
              .timeout(const Duration(seconds: 7));
          all.addAll(list);
        } catch (_) {}
      }),
    );
    return all;
  }

  /// Endless Radio: fetches related tracks for [seed].
  Future<List<Track>> fetchRelated(
    Track seed, {
    required List<ServerConfig> configs,
  }) async {
    if (seed.provider == 'yt_music' || seed.provider == 'piped') {
      try {
        final related = await _yt
            .getRelatedTracks(seed.id, limit: 15)
            .timeout(const Duration(seconds: 7));
        if (related.isNotEmpty) return related;
      } catch (_) {}
    }

    try {
      final res = await searchAll(
        '${seed.artist} songs',
        configs: configs,
        limitPerProvider: 8,
      );
      return res.tracks
          .where((t) => t.uniqueKey != seed.uniqueKey)
          .take(15)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  PlaylistImportService get playlistImporter =>
      PlaylistImportService(ytProvider: _yt);

  Future<ResolvedStream?> resolvePlayableStream(
    Track track, {
    required List<ServerConfig> configs,
    bool bypassCache = false,
    void Function(String providerId, int latencyMs, bool ok, String? err)?
        onHealthUpdate,
  }) async {
    if (track.localPath != null && track.localPath!.isNotEmpty) {
      final file = File(track.localPath!);
      if (await file.exists()) {
        return ResolvedStream(
          uri: track.localPath!,
          usedProviderId: 'local',
          usedProviderName: 'Offline File',
          isLocal: true,
          fallbackUsed: false,
        );
      }
    }

    if (!bypassCache) {
      final mem = _streamCache[track.uniqueKey];
      if (mem != null && DateTime.now().isBefore(mem.expiresAt)) {
        return mem.resolved;
      }

      if (libraryRepo != null) {
        try {
          final dbRow = await libraryRepo!.getValidCachedStream(track.uniqueKey);
          if (dbRow != null) {
            final resolved = ResolvedStream(
              uri: dbRow.streamUrl,
              usedProviderId: dbRow.providerId,
              usedProviderName: dbRow.providerName,
              isLocal: false,
              fallbackUsed: dbRow.providerId != track.provider,
              headers: dbRow.headers,
              fromCache: true,
            );
            _streamCache[track.uniqueKey] = _CachedStream(
              resolved,
              DateTime.fromMillisecondsSinceEpoch(dbRow.expiresAtMs),
            );
            return resolved;
          }
        } catch (_) {}
      }

      if (track.streamUrl != null && track.streamUrl!.isNotEmpty) {
        final originName =
            _providers[track.provider]?.displayName ?? track.provider;
        final resolved = ResolvedStream(
          uri: track.streamUrl!,
          usedProviderId: track.provider,
          usedProviderName: originName,
          isLocal: false,
          fallbackUsed: false,
        );
        await _persistStreamCache(track.uniqueKey, resolved);
        return resolved;
      }
    }

    applyConfigs(configs);

    final active = configs.where((c) => c.isEnabled).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    final pool = active.isNotEmpty
        ? active
        : defaultConfigs.where((c) => c.isEnabled).toList();

    final originCfg = pool.where((c) => c.id == track.provider).firstOrNull;
    if (originCfg != null) {
      final first = await _trySingleProvider(
        originCfg,
        track,
        fallbackUsed: false,
        onHealthUpdate: onHealthUpdate,
      );
      if (first != null) {
        await _persistStreamCache(track.uniqueKey, first);
        return first;
      }
    }

    final fallbacks = pool.where((c) => c.id != track.provider).toList();
    if (fallbacks.isEmpty) return null;

    final winner = await _raceProviders(
      fallbacks,
      track,
      onHealthUpdate: onHealthUpdate,
    );
    if (winner != null) {
      await _persistStreamCache(track.uniqueKey, winner);
    }
    return winner;
  }

  Future<void> invalidateStream(String uniqueKey) async {
    _streamCache.remove(uniqueKey);
    if (libraryRepo != null) {
      try {
        await libraryRepo!.invalidateCachedStream(uniqueKey);
      } catch (_) {}
    }
  }

  Future<void> prefetchTrack(
    Track track, {
    required List<ServerConfig> configs,
  }) async {
    if (_streamCache.containsKey(track.uniqueKey)) return;
    try {
      await resolvePlayableStream(track, configs: configs);
    } catch (_) {}
  }

  Future<ResolvedStream?> _trySingleProvider(
    ServerConfig cfg,
    Track track, {
    required bool fallbackUsed,
    void Function(String providerId, int latencyMs, bool ok, String? err)?
        onHealthUpdate,
  }) async {
    final provider = _providers[cfg.id];
    if (provider == null) return null;

    final sw = Stopwatch()..start();
    try {
      if (cfg.id == 'yt_music') {
        final extracted = await _yt
            .extractAudio(track)
            .timeout(const Duration(seconds: 18));
        sw.stop();
        if (extracted != null && extracted.url.isNotEmpty) {
          onHealthUpdate?.call(cfg.id, sw.elapsedMilliseconds, true, null);
          return ResolvedStream(
            uri: extracted.url,
            usedProviderId: cfg.id,
            usedProviderName: extracted.sourceLabel,
            isLocal: false,
            fallbackUsed: fallbackUsed,
            headers: extracted.headers,
          );
        }
      } else {
        final url = await provider
            .getStreamUrl(track)
            .timeout(const Duration(seconds: 7));
        sw.stop();
        if (url != null && url.isNotEmpty) {
          onHealthUpdate?.call(cfg.id, sw.elapsedMilliseconds, true, null);
          return ResolvedStream(
            uri: url,
            usedProviderId: cfg.id,
            usedProviderName: cfg.name,
            isLocal: false,
            fallbackUsed: fallbackUsed,
          );
        }
      }
      onHealthUpdate?.call(
        cfg.id,
        sw.elapsedMilliseconds,
        false,
        'No stream returned',
      );
    } catch (e) {
      sw.stop();
      onHealthUpdate?.call(cfg.id, sw.elapsedMilliseconds, false, e.toString());
    }
    return null;
  }

  Future<ResolvedStream?> _raceProviders(
    List<ServerConfig> fallbacks,
    Track track, {
    void Function(String providerId, int latencyMs, bool ok, String? err)?
        onHealthUpdate,
  }) {
    final completer = Completer<ResolvedStream?>();
    var remaining = fallbacks.length;

    for (final cfg in fallbacks) {
      _trySingleProvider(
        cfg,
        track,
        fallbackUsed: true,
        onHealthUpdate: onHealthUpdate,
      ).then((res) {
        if (res != null && !completer.isCompleted) {
          completer.complete(res);
          return;
        }
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future;
  }

  Future<void> _persistStreamCache(
    String uniqueKey,
    ResolvedStream stream,
  ) async {
    final expiresAt = _inferExpiry(stream.uri);
    _streamCache[uniqueKey] = _CachedStream(stream, expiresAt);
    if (libraryRepo != null && !stream.isLocal) {
      try {
        await libraryRepo!.saveCachedStream(
          uniqueKey: uniqueKey,
          streamUrl: stream.uri,
          providerId: stream.usedProviderId,
          providerName: stream.usedProviderName,
          headers: stream.headers,
          expiresAtMs: expiresAt.millisecondsSinceEpoch,
        );
      } catch (_) {}
    }
  }

  DateTime _inferExpiry(String url) {
    final uri = Uri.tryParse(url);
    final expireParam = uri?.queryParameters['expire'];
    if (expireParam != null) {
      final epochSec = int.tryParse(expireParam);
      if (epochSec != null && epochSec > 1000000000) {
        return DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
      }
    }
    return DateTime.now().add(const Duration(hours: 4));
  }

  Future<ServerConfig> pingServer(ServerConfig config) async {
    applyConfigs([config]);
    final provider = _providers[config.id];
    if (provider == null) {
      return config.copyWith(isHealthy: false, lastError: 'Unknown provider');
    }
    try {
      final ms = await provider.ping().timeout(const Duration(seconds: 6));
      return config.copyWith(
        isHealthy: true,
        lastLatencyMs: ms,
        lastError: null,
      );
    } catch (e) {
      return config.copyWith(
        isHealthy: false,
        lastError: e.toString(),
      );
    }
  }

  void dispose() => _yt.dispose();
}
