import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../core/utils/formatters.dart';
import '../../player/player_controller.dart';
import '../details/collection_browse_screen.dart';
import '../widgets/anime_backdrop.dart';
import '../widgets/track_tile.dart';

class FullPlayerScreen extends ConsumerStatefulWidget {
  const FullPlayerScreen({super.key});

  @override
  ConsumerState<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

class _FullPlayerScreenState extends ConsumerState<FullPlayerScreen> {
  bool _showLyrics = false;

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerControllerProvider);
    final track = player.currentTrack;
    final theme = ref.watch(themeSettingsProvider);
    final library = ref.watch(libraryProvider);

    if (track == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text('No track playing', style: TextStyle(color: Colors.white)),
        ),
      );
    }

    final accent = player.dynamicAccent ?? theme.preset.accent;
    final isFav = library.isFavorite(track);
    final isDl = library.isDownloaded(track);
    final dlProgress = library.downloadProgress[track.uniqueKey];

    final maxMs = player.duration.inMilliseconds.toDouble();
    final posMs = player.position.inMilliseconds
        .toDouble()
        .clamp(0.0, maxMs > 0 ? maxMs : 1.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimeBackdrop(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Column(
              children: [
                // Top Bar
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            player.fallbackUsed
                                ? 'AUTO-FALLBACK SERVER'
                                : 'PLAYING FROM',
                            style: TextStyle(
                              color: player.fallbackUsed ? accent : Colors.white60,
                              fontSize: 10.5,
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            player.activeServerLabel ??
                                providerBadge(track.provider),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        _showLyrics
                            ? Icons.album_rounded
                            : Icons.lyrics_rounded,
                        color: _showLyrics ? accent : Colors.white,
                      ),
                      tooltip: _showLyrics ? 'Show Cover' : 'Show Lyrics',
                      onPressed: () =>
                          setState(() => _showLyrics = !_showLyrics),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                        size: 26,
                      ),
                      tooltip: 'Stop & Close',
                      onPressed: () async {
                        await ref
                            .read(playerControllerProvider.notifier)
                            .stopAndClear();
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ],
                ),

                // Main Artwork or Live Synced Lyrics
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 280),
                    child: _showLyrics
                        ? _buildLyricsView(player, accent)
                        : GestureDetector(
                            onHorizontalDragEnd: (details) {
                              final v = details.primaryVelocity ?? 0;
                              if (v < -250) {
                                ref
                                    .read(playerControllerProvider.notifier)
                                    .next();
                              } else if (v > 250) {
                                ref
                                    .read(playerControllerProvider.notifier)
                                    .previous();
                              }
                            },
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    boxShadow: [
                                      BoxShadow(
                                        color: accent.withValues(alpha: 0.38),
                                        blurRadius: 34,
                                        spreadRadius: 2,
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(18),
                                    child: TrackArtwork(url: track.artworkUrl),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),

                const SizedBox(height: 16),

                // Title, Artist & Favorite
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => CollectionBrowseScreen(
                                  kind: CollectionKind.artist,
                                  title: track.artist,
                                  artworkUrl: track.artworkUrl,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 14.5,
                                      decoration: TextDecoration.underline,
                                      decorationColor: Colors.white30,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: Colors.white54,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        isFav
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: isFav ? accent : Colors.white70,
                        size: 28,
                      ),
                      onPressed: () => ref
                          .read(libraryProvider.notifier)
                          .toggleFavorite(track),
                    ),
                  ],
                ),

                if (player.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      player.error!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ),

                // Seek Bar
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.5,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: accent,
                    inactiveTrackColor: Colors.white24,
                    thumbColor: Colors.white,
                  ),
                  child: Slider(
                    value: posMs,
                    max: maxMs > 0 ? maxMs : 1.0,
                    onChanged: maxMs > 0
                        ? (v) => ref
                            .read(playerControllerProvider.notifier)
                            .seek(Duration(milliseconds: v.round()))
                        : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        formatDuration(player.position),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        formatDuration(player.duration),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 6),

                // Playback Controls (Shuffle, Prev, -10s, Play/Pause, +10s, Next, Repeat)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.shuffle_rounded,
                        size: 22,
                        color: player.shuffle ? accent : Colors.white60,
                      ),
                      onPressed: () => ref
                          .read(playerControllerProvider.notifier)
                          .toggleShuffle(),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.skip_previous_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                      onPressed: () =>
                          ref.read(playerControllerProvider.notifier).previous(),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
                      padding: EdgeInsets.zero,
                      tooltip: 'Backward 10s',
                      icon: const Icon(
                        Icons.replay_10_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                      onPressed: () => ref
                          .read(playerControllerProvider.notifier)
                          .seekBy(const Duration(seconds: -10)),
                    ),
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.45),
                            blurRadius: 18,
                          ),
                        ],
                      ),
                      child: player.isResolving
                          ? Padding(
                              padding: const EdgeInsets.all(17),
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: accent,
                              ),
                            )
                          : IconButton(
                              icon: Icon(
                                player.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 36,
                              ),
                              onPressed: () => ref
                                  .read(playerControllerProvider.notifier)
                                  .togglePlayPause(),
                            ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
                      padding: EdgeInsets.zero,
                      tooltip: 'Forward 10s',
                      icon: const Icon(
                        Icons.forward_10_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                      onPressed: () => ref
                          .read(playerControllerProvider.notifier)
                          .seekBy(const Duration(seconds: 10)),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.skip_next_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                      onPressed: () =>
                          ref.read(playerControllerProvider.notifier).next(),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        player.repeatMode == RepeatModeState.one
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        size: 22,
                        color: player.repeatMode != RepeatModeState.off
                            ? accent
                            : Colors.white60,
                      ),
                      onPressed: () => ref
                          .read(playerControllerProvider.notifier)
                          .cycleRepeat(),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                // Volume & Action Row
                Row(
                  children: [
                    const Icon(
                      Icons.volume_down_rounded,
                      color: Colors.white54,
                      size: 18,
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5),
                          activeTrackColor: Colors.white70,
                          inactiveTrackColor: Colors.white12,
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          value: player.volume,
                          onChanged: (v) => ref
                              .read(playerControllerProvider.notifier)
                              .setVolume(v),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: dlProgress != null
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                value: dlProgress,
                                strokeWidth: 2,
                                color: accent,
                              ),
                            )
                          : Icon(
                              isDl
                                  ? Icons.download_done_rounded
                                  : Icons.download_rounded,
                              color: isDl ? accent : Colors.white70,
                            ),
                      onPressed: () async {
                        if (!isDl) {
                          final err = await ref
                              .read(libraryProvider.notifier)
                              .downloadTrack(track);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(err ?? 'Saved for offline play!'),
                              ),
                            );
                          }
                        }
                      },
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.playlist_add_rounded,
                        color: Colors.white70,
                      ),
                      onPressed: () =>
                          showAddToPlaylistDialog(context, ref, track),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () => ref
                          .read(playerControllerProvider.notifier)
                          .cycleSpeed(),
                      child: Text(
                        '${player.speed.toStringAsFixed(player.speed == 1.0 ? 1 : 2)}x',
                        style: TextStyle(
                          color: player.speed != 1.0 ? accent : Colors.white70,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.queue_music_rounded,
                        color: Colors.white70,
                      ),
                      onPressed: () => _showQueueSheet(context, player, accent),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLyricsView(PlayerState player, Color accent) {
    if (player.isLoadingLyrics) {
      return Center(child: CircularProgressIndicator(color: accent));
    }
    final synced = player.lyrics.syncedLines;
    if (synced.isNotEmpty) {
      var activeIdx = 0;
      for (var i = 0; i < synced.length; i++) {
        if (synced[i].timestamp <= player.position) activeIdx = i;
      }
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: ListView.builder(
          itemCount: synced.length,
          itemBuilder: (_, i) {
            final line = synced[i];
            final isActive = i == activeIdx;
            return GestureDetector(
              onTap: () => ref
                  .read(playerControllerProvider.notifier)
                  .seek(line.timestamp),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  line.text,
                  style: TextStyle(
                    color: isActive ? Colors.white : Colors.white54,
                    fontSize: isActive ? 20 : 16,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    shadows: isActive
                        ? [Shadow(color: accent, blurRadius: 12)]
                        : null,
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    if (player.lyrics.plainLyrics.trim().isNotEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12),
        ),
        child: SingleChildScrollView(
          child: Text(
            player.lyrics.plainLyrics,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              height: 1.6,
            ),
          ),
        ),
      );
    }

    return const Center(
      child: Text(
        'No synced lyrics found for this track on LRCLIB.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white60),
      ),
    );
  }

  void _showQueueSheet(
    BuildContext context,
    PlayerState player,
    Color accent,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF14141E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Consumer(
                  builder: (context, sheetRef, _) {
                    final livePlayer = sheetRef.watch(playerControllerProvider);
                    return Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Up Next (${livePlayer.queue.length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Text(
                          'Autoplay',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                        const SizedBox(width: 6),
                        Switch(
                          value: livePlayer.autoplay,
                          activeThumbColor: accent,
                          onChanged: (_) => sheetRef
                              .read(playerControllerProvider.notifier)
                              .toggleAutoplay(),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const Divider(color: Colors.white12, height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: player.queue.length,
                  itemBuilder: (_, i) {
                    final t = player.queue[i];
                    final isCurrent = i == player.currentIndex;
                    return ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          width: 42,
                          height: 42,
                          child: TrackArtwork(url: t.artworkUrl),
                        ),
                      ),
                      title: Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCurrent ? accent : Colors.white,
                          fontWeight:
                              isCurrent ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(
                        t.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        ref
                            .read(playerControllerProvider.notifier)
                            .playTrack(t, queue: player.queue);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
