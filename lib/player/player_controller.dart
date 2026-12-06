import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/anime_theme.dart';
import '../data/providers/lyrics_provider.dart';
import '../data/repositories/library_repo.dart';
import '../data/repositories/unified_music_repo.dart';
import '../domain/models/playlist.dart';
import '../domain/models/track.dart';
import 'audio_handler.dart';

final audioHandlerProvider = Provider<KuroasaeAudioHandler>((ref) {
  throw UnimplementedError('KuroasaeAudioHandler must be overridden in main');
});

final musicRepoProvider = Provider<UnifiedMusicRepository>((ref) {
  final repo = UnifiedMusicRepository(
    libraryRepo: ref.read(libraryRepoProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final libraryRepoProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository();
});

final lyricsApiProvider = Provider<LyricsProvider>((ref) => LyricsProvider());

// ---------------------------------------------------------------------------
// Server Configuration & Health Monitor
// ---------------------------------------------------------------------------
class ServerConfigsNotifier extends Notifier<List<ServerConfig>> {
  @override
  List<ServerConfig> build() {
    _load();
    return UnifiedMusicRepository.defaultConfigs;
  }

  Future<void> _load() async {
    final saved = await ref.read(libraryRepoProvider).getServerConfigs();
    if (saved.isNotEmpty) {
      state = saved;
    }
  }

  Future<void> toggleServer(String id, bool enabled) async {
    state = [
      for (final c in state)
        if (c.id == id) c.copyWith(isEnabled: enabled) else c,
    ];
    await ref.read(libraryRepoProvider).saveServerConfigs(state);
  }

  Future<void> movePriority(String id, int delta) async {
    final sorted = [...state]..sort((a, b) => a.priority.compareTo(b.priority));
    final idx = sorted.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final target = idx + delta;
    if (target < 0 || target >= sorted.length) return;

    final item = sorted.removeAt(idx);
    sorted.insert(target, item);

    final reindexed = <ServerConfig>[];
    for (var i = 0; i < sorted.length; i++) {
      reindexed.add(sorted[i].copyWith(priority: i + 1));
    }
    state = reindexed;
    await ref.read(libraryRepoProvider).saveServerConfigs(state);
  }

  Future<void> setCustomUrl(String id, String? url) async {
    final clean = (url ?? '').trim();
    state = [
      for (final c in state)
        if (c.id == id)
          ServerConfig(
            id: c.id,
            name: c.name,
            subtitle: c.subtitle,
            priority: c.priority,
            isEnabled: c.isEnabled,
            customBaseUrl: clean.isEmpty ? null : clean,
            lastLatencyMs: c.lastLatencyMs,
            isHealthy: c.isHealthy,
            lastError: c.lastError,
          )
        else
          c,
    ];
    await ref.read(libraryRepoProvider).saveServerConfigs(state);
  }

  void updateRuntimeHealth(
    String id,
    int latencyMs,
    bool isHealthy,
    String? error,
  ) {
    state = [
      for (final c in state)
        if (c.id == id)
          c.copyWith(
            lastLatencyMs: latencyMs,
            isHealthy: isHealthy,
            lastError: error,
          )
        else
          c,
    ];
  }

  Future<void> pingAll() async {
    final repo = ref.read(musicRepoProvider);
    final updated = await Future.wait(state.map(repo.pingServer));
    state = updated..sort((a, b) => a.priority.compareTo(b.priority));
  }
}

final serverConfigsProvider =
    NotifierProvider<ServerConfigsNotifier, List<ServerConfig>>(
  ServerConfigsNotifier.new,
);

// ---------------------------------------------------------------------------
// Library State (Favorites, Playlists, Recent, Downloads)
// ---------------------------------------------------------------------------
class LibraryState {
  const LibraryState({
    this.favoriteKeys = const {},
    this.favorites = const [],
    this.playlists = const [],
    this.recent = const [],
    this.downloads = const [],
    this.downloadProgress = const {},
  });

  final Set<String> favoriteKeys;
  final List<Track> favorites;
  final List<UserPlaylist> playlists;
  final List<Track> recent;
  final List<Track> downloads;
  final Map<String, double> downloadProgress;

  bool isFavorite(Track t) => favoriteKeys.contains(t.uniqueKey);
  bool isDownloaded(Track t) =>
      downloads.any((d) => d.uniqueKey == t.uniqueKey);
}

class LibraryNotifier extends Notifier<LibraryState> {
  @override
  LibraryState build() {
    refresh();
    return const LibraryState();
  }

  Future<void> refresh() async {
    final repo = ref.read(libraryRepoProvider);
    final results = await Future.wait([
      repo.getFavoriteKeys(),
      repo.getFavorites(),
      repo.getPlaylists(),
      repo.getRecentTracks(),
      repo.getDownloadedTracks(),
    ]);
    state = LibraryState(
      favoriteKeys: results[0] as Set<String>,
      favorites: results[1] as List<Track>,
      playlists: results[2] as List<UserPlaylist>,
      recent: results[3] as List<Track>,
      downloads: results[4] as List<Track>,
      downloadProgress: state.downloadProgress,
    );
  }

  Future<bool> toggleFavorite(Track track) async {
    final added = await ref.read(libraryRepoProvider).toggleFavorite(track);
    await refresh();
    return added;
  }

  Future<void> createPlaylist(String name) async {
    if (name.trim().isEmpty) return;
    await ref.read(libraryRepoProvider).createPlaylist(name);
    await refresh();
  }

  Future<void> deletePlaylist(int id) async {
    await ref.read(libraryRepoProvider).deletePlaylist(id);
    await refresh();
  }

  Future<void> addTrackToPlaylist(int playlistId, Track track) async {
    await ref.read(libraryRepoProvider).addTrackToPlaylist(playlistId, track);
    await refresh();
  }

  Future<void> removeTrackFromPlaylist(int playlistId, String uniqueKey) async {
    await ref
        .read(libraryRepoProvider)
        .removeTrackFromPlaylist(playlistId, uniqueKey);
    await refresh();
  }

  Future<({String name, int count, String source})> importPlaylistFromUrl(
    String url,
  ) async {
    final importer = ref.read(musicRepoProvider).playlistImporter;
    final imported = await importer.importFromUrl(url);
    await ref.read(libraryRepoProvider).saveImportedPlaylist(
          name: imported.name,
          tracks: imported.tracks,
        );
    await refresh();
    return (
      name: imported.name,
      count: imported.tracks.length,
      source: imported.sourceLabel,
    );
  }

  Future<String?> downloadTrack(Track track) async {
    final key = track.uniqueKey;
    state = LibraryState(
      favoriteKeys: state.favoriteKeys,
      favorites: state.favorites,
      playlists: state.playlists,
      recent: state.recent,
      downloads: state.downloads,
      downloadProgress: {...state.downloadProgress, key: 0.01},
    );

    try {
      final resolved = await ref.read(musicRepoProvider).resolvePlayableStream(
            track,
            configs: ref.read(serverConfigsProvider),
          );
      if (resolved == null) {
        _clearProgress(key);
        return 'No working server returned a downloadable stream.';
      }
      await ref.read(libraryRepoProvider).downloadTrack(
        track,
        resolved.uri,
        headers: resolved.headers,
        onProgress: (p) {
          state = LibraryState(
            favoriteKeys: state.favoriteKeys,
            favorites: state.favorites,
            playlists: state.playlists,
            recent: state.recent,
            downloads: state.downloads,
            downloadProgress: {...state.downloadProgress, key: p},
          );
        },
      );
      _clearProgress(key);
      await refresh();
      return null;
    } catch (e) {
      _clearProgress(key);
      return e.toString();
    }
  }

  Future<void> deleteDownload(Track track) async {
    await ref.read(libraryRepoProvider).deleteDownload(track);
    await refresh();
  }

  void _clearProgress(String key) {
    final next = {...state.downloadProgress}..remove(key);
    state = LibraryState(
      favoriteKeys: state.favoriteKeys,
      favorites: state.favorites,
      playlists: state.playlists,
      recent: state.recent,
      downloads: state.downloads,
      downloadProgress: next,
    );
  }
}

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
);

// ---------------------------------------------------------------------------
// Search & Home Trending Providers
// ---------------------------------------------------------------------------
class SearchState {
  const SearchState({
    this.query = '',
    this.selectedProviderId,
    this.isLoading = false,
    this.results = const [],
    this.errors = const {},
  });

  final String query;
  final String? selectedProviderId;
  final bool isLoading;
  final List<Track> results;
  final Map<String, String> errors;
}

class SearchNotifier extends Notifier<SearchState> {
  @override
  SearchState build() => const SearchState();

  Future<void> search(String query, {String? providerId}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      state = SearchState(selectedProviderId: providerId);
      return;
    }
    state = SearchState(
      query: trimmed,
      selectedProviderId: providerId,
      isLoading: true,
      results: state.results,
    );
    final res = await ref.read(musicRepoProvider).searchAll(
          trimmed,
          configs: ref.read(serverConfigsProvider),
          onlyProviderId: providerId,
        );
    state = SearchState(
      query: trimmed,
      selectedProviderId: providerId,
      isLoading: false,
      results: res.tracks,
      errors: res.errorsByProvider,
    );
  }

  void setFilter(String? providerId) {
    if (state.query.isNotEmpty) {
      search(state.query, providerId: providerId);
    } else {
      state = SearchState(selectedProviderId: providerId);
    }
  }
}

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

final trendingTracksProvider = FutureProvider<List<Track>>((ref) async {
  final configs = ref.read(serverConfigsProvider);
  return ref.read(musicRepoProvider).fetchTrending(configs: configs);
});

// ---------------------------------------------------------------------------
// Player Controller (Playback, Queue, Shuffle/Repeat, Fallback, Dynamic Glow)
// ---------------------------------------------------------------------------
enum RepeatModeState { off, all, one }

class PlayerState {
  const PlayerState({
    this.currentTrack,
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isResolving = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 1.0,
    this.speed = 1.0,
    this.shuffle = false,
    this.autoplay = true,
    this.repeatMode = RepeatModeState.off,
    this.activeServerLabel,
    this.fallbackUsed = false,
    this.error,
    this.dynamicAccent,
    this.lyrics = const LyricsResult.empty(),
    this.isLoadingLyrics = false,
  });

  final Track? currentTrack;
  final List<Track> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isResolving;
  final Duration position;
  final Duration duration;
  final double volume;
  final double speed;
  final bool shuffle;
  final bool autoplay;
  final RepeatModeState repeatMode;
  final String? activeServerLabel;
  final bool fallbackUsed;
  final String? error;
  final Color? dynamicAccent;
  final LyricsResult lyrics;
  final bool isLoadingLyrics;

  PlayerState copyWith({
    Track? currentTrack,
    List<Track>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isResolving,
    Duration? position,
    Duration? duration,
    double? volume,
    double? speed,
    bool? shuffle,
    bool? autoplay,
    RepeatModeState? repeatMode,
    String? activeServerLabel,
    bool? fallbackUsed,
    String? error,
    bool clearError = false,
    Color? dynamicAccent,
    LyricsResult? lyrics,
    bool? isLoadingLyrics,
  }) {
    return PlayerState(
      currentTrack: currentTrack ?? this.currentTrack,
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isResolving: isResolving ?? this.isResolving,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      speed: speed ?? this.speed,
      shuffle: shuffle ?? this.shuffle,
      autoplay: autoplay ?? this.autoplay,
      repeatMode: repeatMode ?? this.repeatMode,
      activeServerLabel: activeServerLabel ?? this.activeServerLabel,
      fallbackUsed: fallbackUsed ?? this.fallbackUsed,
      error: clearError ? null : (error ?? this.error),
      dynamicAccent: dynamicAccent ?? this.dynamicAccent,
      lyrics: lyrics ?? this.lyrics,
      isLoadingLyrics: isLoadingLyrics ?? this.isLoadingLyrics,
    );
  }
}

class PlayerController extends Notifier<PlayerState> {
  static const MethodChannel _widgetChannel =
      MethodChannel('com.kuroasae.app/widget');
  static const String _kAutoplayPref = 'kuroasae_autoplay_enabled';

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<bool>? _playSub;
  final Random _rng = Random();
  bool _fillingRadio = false;

  @override
  PlayerState build() {
    final handler = ref.read(audioHandlerProvider);
    handler.onSkipNextRequested = next;
    handler.onSkipPreviousRequested = previous;
    handler.onTrackCompleted = _handleTrackCompleted;

    _posSub?.cancel();
    _durSub?.cancel();
    _playSub?.cancel();

    _posSub = handler.player.positionStream.listen((pos) {
      state = state.copyWith(position: pos);
    });
    _durSub = handler.player.durationStream.listen((dur) {
      if (dur != null) state = state.copyWith(duration: dur);
    });
    _playSub = handler.player.playingStream.listen((playing) {
      state = state.copyWith(isPlaying: playing);
      _syncHomeWidget();
    });

    ref.onDispose(() {
      _posSub?.cancel();
      _durSub?.cancel();
      _playSub?.cancel();
    });

    unawaited(_loadAutoplayPref());
    return const PlayerState();
  }

  Future<void> _loadAutoplayPref() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_kAutoplayPref) ?? true;
    state = state.copyWith(autoplay: enabled);
  }

  Future<void> toggleAutoplay() async {
    final nextVal = !state.autoplay;
    state = state.copyWith(autoplay: nextVal);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAutoplayPref, nextVal);
    if (nextVal) {
      unawaited(_refillRadioQueueIfNeeded());
    }
  }

  void _syncHomeWidget() {
    final t = state.currentTrack;
    unawaited(
      _widgetChannel.invokeMethod<void>('updateWidget', {
        'title': t?.title ?? 'Kuroasae',
        'artist': t?.artist ?? 'Tap to play music',
        'isPlaying': state.isPlaying,
      }).catchError((_) {}),
    );
  }

  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    final nextQueue = queue != null && queue.isNotEmpty
        ? queue
        : (state.queue.isEmpty ? [track] : state.queue);
    var idx = nextQueue.indexWhere((t) => t.uniqueKey == track.uniqueKey);
    final finalQueue = idx >= 0 ? nextQueue : [track, ...nextQueue];
    if (idx < 0) idx = 0;

    // Prefer downloaded local copy if already saved
    final downloaded = ref
        .read(libraryProvider)
        .downloads
        .where((d) => d.uniqueKey == track.uniqueKey)
        .firstOrNull;
    final effectiveTrack = downloaded ?? track;

    state = state.copyWith(
      currentTrack: effectiveTrack,
      queue: finalQueue,
      currentIndex: idx,
      isResolving: true,
      position: Duration.zero,
      duration: effectiveTrack.duration,
      clearError: true,
      isLoadingLyrics: true,
      lyrics: const LyricsResult.empty(),
    );

    // Fetch dynamic glow & lyrics concurrently with stream resolution
    unawaited(_loadArtworkAccent(effectiveTrack));
    unawaited(_loadLyrics(effectiveTrack));

    final repo = ref.read(musicRepoProvider);
    final configs = ref.read(serverConfigsProvider);

    var resolved = await repo.resolvePlayableStream(
      effectiveTrack,
      configs: configs,
      onHealthUpdate: (id, ms, ok, err) {
        ref
            .read(serverConfigsProvider.notifier)
            .updateRuntimeHealth(id, ms, ok, err);
      },
    );

    // Abort if user switched songs while resolving
    if (state.currentTrack?.uniqueKey != effectiveTrack.uniqueKey) return;

    if (resolved == null) {
      state = state.copyWith(
        isResolving: false,
        error: 'All enabled servers failed to extract audio for this track.',
      );
      return;
    }

    final handler = ref.read(audioHandlerProvider);
    final mediaItem = MediaItem(
      id: effectiveTrack.uniqueKey,
      title: effectiveTrack.title,
      artist: effectiveTrack.artist,
      album: effectiveTrack.album.isEmpty
          ? resolved.usedProviderName
          : effectiveTrack.album,
      duration: effectiveTrack.duration == Duration.zero
          ? null
          : effectiveTrack.duration,
      artUri: effectiveTrack.artworkUrl.isNotEmpty
          ? Uri.tryParse(effectiveTrack.artworkUrl)
          : null,
    );

    try {
      await handler.loadAndPlayTrack(
        uri: resolved.uri,
        isLocalFile: resolved.isLocal,
        headers: resolved.headers,
        item: mediaItem,
      );
    } catch (_) {
      // Auto-recovery on 403 / expired cache / proxy failure
      await repo.invalidateStream(effectiveTrack.uniqueKey);
      await handler.clearCachedAudio(effectiveTrack.uniqueKey);

      resolved = await repo.resolvePlayableStream(
        effectiveTrack,
        configs: configs,
        bypassCache: true,
      );
      if (state.currentTrack?.uniqueKey != effectiveTrack.uniqueKey) return;
      if (resolved == null) {
        state = state.copyWith(
          isResolving: false,
          error: 'Playback failed across all servers.',
        );
        return;
      }

      try {
        await handler.loadAndPlayTrack(
          uri: resolved.uri,
          isLocalFile: resolved.isLocal,
          headers: resolved.headers,
          useDiskCache: false,
          item: mediaItem.copyWith(
            album: effectiveTrack.album.isEmpty
                ? resolved.usedProviderName
                : effectiveTrack.album,
          ),
        );
      } catch (e) {
        state = state.copyWith(
          isResolving: false,
          error: 'Playback error: $e',
        );
        return;
      }
    }

    if (state.speed != 1.0) {
      await handler.setSpeed(state.speed);
    }

    state = state.copyWith(
      isResolving: false,
      activeServerLabel: resolved.fromCache
          ? '${resolved.usedProviderName} (Cached)'
          : resolved.usedProviderName,
      fallbackUsed: resolved.fallbackUsed,
    );

    await ref.read(libraryRepoProvider).recordPlay(effectiveTrack);
    unawaited(ref.read(libraryProvider.notifier).refresh());
    _prefetchNextInQueue();
    _syncHomeWidget();
    unawaited(_refillRadioQueueIfNeeded());
  }

  Future<void> _loadArtworkAccent(Track track) async {
    final fallback = ref.read(themeSettingsProvider).preset.accent;
    final color = await extractArtworkAccent(track.artworkUrl, fallback);
    if (state.currentTrack?.uniqueKey == track.uniqueKey) {
      state = state.copyWith(dynamicAccent: color);
    }
  }

  Future<void> _loadLyrics(Track track) async {
    final lyrics = await ref.read(lyricsApiProvider).fetchLyrics(track);
    if (state.currentTrack?.uniqueKey == track.uniqueKey) {
      state = state.copyWith(lyrics: lyrics, isLoadingLyrics: false);
    }
  }

  void _prefetchNextInQueue() {
    final nextIdx = state.currentIndex + 1;
    if (nextIdx >= 0 && nextIdx < state.queue.length) {
      final nextTrack = state.queue[nextIdx];
      unawaited(
        ref.read(musicRepoProvider).prefetchTrack(
              nextTrack,
              configs: ref.read(serverConfigsProvider),
            ),
      );
    }
  }

  Future<void> togglePlayPause() async {
    final handler = ref.read(audioHandlerProvider);
    if (state.isPlaying) {
      await handler.pause();
    } else {
      await handler.play();
    }
  }

  Future<void> seek(Duration pos) async {
    await ref.read(audioHandlerProvider).seek(pos);
  }

  Future<void> seekBy(Duration delta) async {
    var target = state.position + delta;
    if (target < Duration.zero) {
      target = Duration.zero;
    } else if (state.duration > Duration.zero && target > state.duration) {
      target = state.duration;
    }
    await seek(target);
  }

  Future<void> stopAndClear() async {
    await ref.read(audioHandlerProvider).stop();
    state = PlayerState(autoplay: state.autoplay);
    _syncHomeWidget();
  }

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    await ref.read(audioHandlerProvider).player.setVolume(clamped);
    state = state.copyWith(volume: clamped);
  }

  Future<void> cycleSpeed() async {
    const speeds = [1.0, 1.25, 1.5, 0.75];
    final currentIdx = speeds.indexWhere((s) => (s - state.speed).abs() < 0.05);
    final nextSpeed = speeds[(currentIdx + 1) % speeds.length];
    await ref.read(audioHandlerProvider).setSpeed(nextSpeed);
    state = state.copyWith(speed: nextSpeed);
  }

  void toggleShuffle() {
    state = state.copyWith(shuffle: !state.shuffle);
  }

  void cycleRepeat() {
    final nextMode = switch (state.repeatMode) {
      RepeatModeState.off => RepeatModeState.all,
      RepeatModeState.all => RepeatModeState.one,
      RepeatModeState.one => RepeatModeState.off,
    };
    state = state.copyWith(repeatMode: nextMode);
  }

  void addToQueue(Track track) {
    if (state.queue.any((t) => t.uniqueKey == track.uniqueKey)) return;
    state = state.copyWith(queue: [...state.queue, track]);
  }

  Future<void> _refillRadioQueueIfNeeded() async {
    if (!state.autoplay || _fillingRadio) return;
    final seed = state.currentTrack;
    if (seed == null) return;
    if (state.currentIndex < state.queue.length - 2 && state.queue.length > 1) {
      return;
    }

    _fillingRadio = true;
    try {
      final related = await ref.read(musicRepoProvider).fetchRelated(
            seed,
            configs: ref.read(serverConfigsProvider),
          );
      if (related.isEmpty) return;
      final existing = state.queue.map((t) => t.uniqueKey).toSet();
      final additions =
          related.where((t) => !existing.contains(t.uniqueKey)).toList();
      if (additions.isNotEmpty) {
        state = state.copyWith(queue: [...state.queue, ...additions]);
        _prefetchNextInQueue();
      }
    } finally {
      _fillingRadio = false;
    }
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    int nextIdx;
    if (state.shuffle && state.queue.length > 1) {
      do {
        nextIdx = _rng.nextInt(state.queue.length);
      } while (nextIdx == state.currentIndex);
    } else {
      nextIdx = state.currentIndex + 1;
      if (nextIdx >= state.queue.length) {
        if (state.autoplay && state.currentTrack != null) {
          await _refillRadioQueueIfNeeded();
          if (nextIdx < state.queue.length) {
            await playTrack(state.queue[nextIdx], queue: state.queue);
            return;
          }
        }
        if (state.repeatMode == RepeatModeState.all) {
          nextIdx = 0;
        } else {
          return;
        }
      }
    }
    await playTrack(state.queue[nextIdx], queue: state.queue);
  }

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 4) {
      await seek(Duration.zero);
      return;
    }
    var prevIdx = state.currentIndex - 1;
    if (prevIdx < 0) {
      prevIdx = state.repeatMode == RepeatModeState.all
          ? state.queue.length - 1
          : 0;
    }
    await playTrack(state.queue[prevIdx], queue: state.queue);
  }

  Future<void> _handleTrackCompleted() async {
    if (state.repeatMode == RepeatModeState.one && state.currentTrack != null) {
      await seek(Duration.zero);
      await ref.read(audioHandlerProvider).play();
      return;
    }
    await next();
  }
}

final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerState>(
  PlayerController.new,
);
