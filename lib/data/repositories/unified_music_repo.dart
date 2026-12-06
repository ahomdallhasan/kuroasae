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
  });

  final String uri;
  final String usedProviderId;
  final String usedProviderName;
  final bool isLocal;
  final bool fallbackUsed;
}

class SearchResponse {
  const SearchResponse({
    required this.tracks,
    required this.errorsByProvider,
  });

  final List<Track> tracks;
  final Map<String, String> errorsByProvider;
}

/// Central Multi-Server Engine:
/// - Searches enabled servers concurrently and merges results.
/// - Resolves playable audio streams with automatic server fallback.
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
      name: 'Saavn HD Pool',
      subtitle: 'Bangla, Hindi & Bollywood 320kbps AAC',
      priority: 2,
      isEnabled: true,
    ),
    ServerConfig(
      id: 'piped',
      name: 'Piped Multi-Node',
      subtitle: 'Auto-rotating public YouTube mirror servers',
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
          final items = await provider.search(query, limit: limitPerProvider);
          resultsByProvider[cfg.id] = items;
        } catch (e) {
          errors[cfg.name] = e.toString();
        }
      }),
    );

    // Interleave results across servers by priority so user sees diverse hits at the top
    final merged = <Track>[];
    final seenTitles = <String>{};
    var index = 0;
    while (true) {
      var addedInRound = false;
      for (final cfg in active) {
        final list = resultsByProvider[cfg.id];
        if (list == null || index >= list.length) continue;
        addedInRound = true;
        final track = list[index];
        final dedupKey =
            '${track.provider}:${track.id}';
        if (seenTitles.add(dedupKey)) {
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
          final list = await provider.getTrending(limit: 10);
          all.addAll(list);
        } catch (_) {}
      }),
    );
    return all;
  }

  /// Auto-Fallback Stream Resolver:
  /// 1. Uses offline downloaded file if available.
  /// 2. Tries track's own provider first.
  /// 3. Automatically falls back across all enabled providers in priority order.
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

    applyConfigs(configs);

    final active = configs.where((c) => c.isEnabled).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));

    // Put the track's own origin provider first, then remaining enabled providers
    final ordered = <ServerConfig>[];
    final origin = active.where((c) => c.id == track.provider).toList();
    ordered.addAll(origin);
    ordered.addAll(active.where((c) => c.id != track.provider));

    // Also include Piped immediately after YT Music if YT Music fails
    if (ordered.isEmpty) {
      ordered.addAll(defaultConfigs.where((c) => c.isEnabled));
    }

    for (final cfg in ordered) {
      final provider = _providers[cfg.id];
      if (provider == null) continue;
      final sw = Stopwatch()..start();
      try {
        final url = await provider.getStreamUrl(track);
        sw.stop();
        if (url != null && url.isNotEmpty) {
          onHealthUpdate?.call(cfg.id, sw.elapsedMilliseconds, true, null);
          return ResolvedStream(
            uri: url,
            usedProviderId: cfg.id,
            usedProviderName: cfg.name,
            isLocal: false,
            fallbackUsed: cfg.id != track.provider,
          );
        } else {
          onHealthUpdate?.call(
            cfg.id,
            sw.elapsedMilliseconds,
            false,
            'No stream returned',
          );
        }
      } catch (e) {
        sw.stop();
        onHealthUpdate?.call(cfg.id, sw.elapsedMilliseconds, false, e.toString());
      }
    }
    return null;
  }

  Future<ServerConfig> pingServer(ServerConfig config) async {
    applyConfigs([config]);
    final provider = _providers[config.id];
    if (provider == null) {
      return config.copyWith(isHealthy: false, lastError: 'Unknown provider');
    }
    try {
      final ms = await provider.ping();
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
