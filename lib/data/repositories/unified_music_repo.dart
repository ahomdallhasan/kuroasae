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

class ResolvedStream {
  const ResolvedStream({
    required this.uri,
    required this.usedProviderId,
    required this.usedProviderName,
    required this.isLocal,
    required this.fallbackUsed,
    this.headers,
  });

  final String uri;
  final String usedProviderId;
  final String usedProviderName;
  final bool isLocal;
  final bool fallbackUsed;
  final Map<String, String>? headers;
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

/// Central Multi-Server Engine:
/// - Searches enabled servers concurrently and merges results.
/// - Zero-ms cache & direct stream fast path.
/// - Parallel race fallback across healthy servers when primary fails.
class UnifiedMusicRepository {
  UnifiedMusicRepository() {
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
      name: 'YT Music Direct',
      subtitle: 'Global, Bangla, Hindi, Anime OST & Videos',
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

  /// Concurrent multi-server search with round-robin interleaving.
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

  /// Fetch Home discovery tracks from top enabled providers.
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

  /// High-speed Auto-Fallback Stream Resolver:
  /// 1. Offline file if downloaded.
  /// 2. Memory stream cache (0ms).
  /// 3. Pre-resolved direct streamUrl from search (0ms for Saavn/Audius).
  /// 4. Origin provider first.
  /// 5. Parallel race across all remaining enabled fallback providers.
  Future<ResolvedStream?> resolvePlayableStream(
    Track track, {
    required List<ServerConfig> configs,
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

    final cached = _streamCache[track.uniqueKey];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.resolved;
    }

    if (track.streamUrl != null && track.streamUrl!.isNotEmpty) {
      final originName = _providers[track.provider]?.displayName ?? track.provider;
      final resolved = ResolvedStream(
        uri: track.streamUrl!,
        usedProviderId: track.provider,
        usedProviderName: originName,
        isLocal: false,
        fallbackUsed: false,
      );
      _cacheStream(track.uniqueKey, resolved);
      return resolved;
    }

    applyConfigs(configs);

    final active = configs.where((c) => c.isEnabled).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    final pool =
        active.isNotEmpty ? active : defaultConfigs.where((c) => c.isEnabled).toList();

    // Try origin provider first
    final originCfg = pool.where((c) => c.id == track.provider).firstOrNull;
    if (originCfg != null) {
      final first = await _trySingleProvider(
        originCfg,
        track,
        fallbackUsed: false,
        onHealthUpdate: onHealthUpdate,
      );
      if (first != null) {
        _cacheStream(track.uniqueKey, first);
        return first;
      }
    }

    // Race remaining fallback providers concurrently so the fastest healthy one wins!
    final fallbacks = pool.where((c) => c.id != track.provider).toList();
    if (fallbacks.isEmpty) return null;

    final winner = await _raceProviders(
      fallbacks,
      track,
      onHealthUpdate: onHealthUpdate,
    );
    if (winner != null) {
      _cacheStream(track.uniqueKey, winner);
    }
    return winner;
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
          headers: cfg.id == 'yt_music' ? YtMusicProvider.playbackHeaders : null,
        );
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

  void _cacheStream(String uniqueKey, ResolvedStream stream) {
    _streamCache[uniqueKey] = _CachedStream(
      stream,
      DateTime.now().add(const Duration(minutes: 20)),
    );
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
