import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../player/player_controller.dart';
import 'full_player_screen.dart';
import '../widgets/track_tile.dart';

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerControllerProvider);
    final track = player.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final library = ref.watch(libraryProvider);
    final isFav = library.isFavorite(track);
    final theme = ref.watch(themeSettingsProvider);
    final accent = player.dynamicAccent ?? theme.preset.accent;

    final totalMs = player.duration.inMilliseconds;
    final posMs = player.position.inMilliseconds;
    final progress = totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: GestureDetector(
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -250) {
            ref.read(playerControllerProvider.notifier).next();
          } else if (v > 250) {
            ref.read(playerControllerProvider.notifier).previous();
          }
        },
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => const FullPlayerScreen(),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              decoration: BoxDecoration(
                color: Color.lerp(const Color(0xFF171722), accent, 0.22)!
                    .withValues(alpha: 0.90),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: TrackArtwork(url: track.artworkUrl),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                player.error != null
                                    ? player.error!
                                    : (player.isResolving
                                        ? 'Extracting stream...'
                                        : '${track.artist}${player.activeServerLabel != null ? ' • ${player.activeServerLabel}' : ''}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: player.error != null
                                      ? Colors.redAccent
                                      : Colors.white70,
                                  fontSize: 11.5,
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
                            size: 21,
                          ),
                          onPressed: () => ref
                              .read(libraryProvider.notifier)
                              .toggleFavorite(track),
                        ),
                        if (player.isResolving)
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: accent,
                              ),
                            ),
                          )
                        else
                          IconButton(
                            icon: Icon(
                              player.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                            onPressed: () => ref
                                .read(playerControllerProvider.notifier)
                                .togglePlayPause(),
                          ),
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white60,
                            size: 20,
                          ),
                          tooltip: 'Stop & Close',
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 36,
                          ),
                          padding: EdgeInsets.zero,
                          onPressed: () => ref
                              .read(playerControllerProvider.notifier)
                              .stopAndClear(),
                        ),
                      ],
                    ),
                  ),
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 2.5,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
