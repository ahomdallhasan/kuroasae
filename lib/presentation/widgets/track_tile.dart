import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/track.dart';
import '../../player/player_controller.dart';
import '../details/collection_browse_screen.dart';

class TrackTile extends ConsumerWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.queueContext,
    this.trailingExtra,
    this.onRemoveFromPlaylist,
  });

  final Track track;
  final List<Track> queueContext;
  final Widget? trailingExtra;
  final VoidCallback? onRemoveFromPlaylist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerControllerProvider);
    final library = ref.watch(libraryProvider);
    final theme = ref.watch(themeSettingsProvider);

    final isCurrent = playerState.currentTrack?.uniqueKey == track.uniqueKey;
    final isFav = library.isFavorite(track);
    final isDl = library.isDownloaded(track);
    final dlProgress = library.downloadProgress[track.uniqueKey];
    final accent = playerState.dynamicAccent ?? theme.preset.accent;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      onTap: () => ref
          .read(playerControllerProvider.notifier)
          .playTrack(track, queue: queueContext),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 52,
          height: 52,
          child: Stack(
            fit: StackFit.expand,
            children: [
              TrackArtwork(url: track.artworkUrl),
              if (isCurrent)
                Container(
                  color: Colors.black54,
                  child: Icon(
                    playerState.isPlaying
                        ? Icons.graphic_eq_rounded
                        : Icons.pause_rounded,
                    color: accent,
                  ),
                ),
            ],
          ),
        ),
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: isCurrent ? accent : Colors.white,
          fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
          fontSize: 15,
        ),
      ),
      subtitle: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              isDl ? 'Offline' : providerBadge(track.provider),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              '${track.artist}${track.duration > Duration.zero ? ' • ${formatDuration(track.duration)}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 12.5),
            ),
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dlProgress != null)
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                value: dlProgress,
                strokeWidth: 2.2,
                color: accent,
              ),
            ),
          ?trailingExtra,
          IconButton(
            icon: Icon(
              isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: isFav ? accent : Colors.white54,
              size: 20,
            ),
            onPressed: () =>
                ref.read(libraryProvider.notifier).toggleFavorite(track),
          ),
          IconButton(
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white60),
            onPressed: () => _showTrackOptions(context, ref, isDl),
          ),
        ],
      ),
    );
  }

  void _showTrackOptions(BuildContext context, WidgetRef ref, bool isDl) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF161620),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: TrackArtwork(url: track.artworkUrl),
                  ),
                ),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${track.artist} • ${providerBadge(track.provider)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60),
                ),
              ),
              const Divider(color: Colors.white12),
              ListTile(
                leading: const Icon(Icons.queue_music_rounded, color: Colors.white),
                title: const Text('Add to Queue',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  ref.read(playerControllerProvider.notifier).addToQueue(track);
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Added to queue')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded, color: Colors.white),
                title: const Text('Add to Playlist',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  showAddToPlaylistDialog(context, ref, track);
                },
              ),
              ListTile(
                leading: const Icon(Icons.person_rounded, color: Colors.white),
                title: Text(
                  'View Artist (${track.artist})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CollectionBrowseScreen(
                        kind: CollectionKind.artist,
                        title: track.artist,
                        artworkUrl: track.artworkUrl,
                      ),
                    ),
                  );
                },
              ),
              if (track.album.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.album_rounded, color: Colors.white),
                  title: Text(
                    'View Album (${track.album})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CollectionBrowseScreen(
                          kind: CollectionKind.album,
                          title: track.album,
                          subtitle: track.artist,
                          artworkUrl: track.artworkUrl,
                        ),
                      ),
                    );
                  },
                ),
              ListTile(
                leading: Icon(
                  isDl ? Icons.delete_outline_rounded : Icons.download_rounded,
                  color: Colors.white,
                ),
                title: Text(
                  isDl ? 'Delete Offline File' : 'Download for Offline',
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (isDl) {
                    await ref.read(libraryProvider.notifier).deleteDownload(track);
                  } else {
                    final err = await ref
                        .read(libraryProvider.notifier)
                        .downloadTrack(track);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            err ?? 'Downloaded "${track.title}" for offline play',
                          ),
                        ),
                      );
                    }
                  }
                },
              ),
              if (onRemoveFromPlaylist != null)
                ListTile(
                  leading: const Icon(
                    Icons.remove_circle_outline_rounded,
                    color: Colors.redAccent,
                  ),
                  title: const Text(
                    'Remove from Playlist',
                    style: TextStyle(color: Colors.redAccent),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    onRemoveFromPlaylist?.call();
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showAddToPlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final playlists = ref.read(libraryProvider).playlists;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF161620),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Save to Playlist',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.add_box_rounded, color: Colors.white),
                title: const Text('Create New Playlist',
                    style: TextStyle(color: Colors.white)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final name = await showCreatePlaylistDialog(context);
                  if (name != null && name.isNotEmpty) {
                    await ref
                        .read(libraryProvider.notifier)
                        .createPlaylist(name);
                    final updated = ref.read(libraryProvider).playlists;
                    if (updated.isNotEmpty) {
                      await ref
                          .read(libraryProvider.notifier)
                          .addTrackToPlaylist(updated.first.id, track);
                    }
                  }
                },
              ),
              ...playlists.map(
                (pl) => ListTile(
                  leading: const Icon(Icons.music_note_rounded,
                      color: Colors.white70),
                  title: Text(pl.name,
                      style: const TextStyle(color: Colors.white)),
                  subtitle: Text('${pl.trackCount} songs',
                      style: const TextStyle(color: Colors.white54)),
                  onTap: () async {
                    await ref
                        .read(libraryProvider.notifier)
                        .addTrackToPlaylist(pl.id, track);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Added to ${pl.name}')),
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<String?> showCreatePlaylistDialog(BuildContext context) async {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF1A1A26),
      title: const Text('New Playlist', style: TextStyle(color: Colors.white)),
      content: TextField(
        controller: controller,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(
          hintText: 'e.g. Late Night Anime OST',
          hintStyle: TextStyle(color: Colors.white38),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, controller.text.trim()),
          child: const Text('Create'),
        ),
      ],
    ),
  );
}

class TrackArtwork extends StatelessWidget {
  const TrackArtwork({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return Container(
        color: Colors.white12,
        child: const Icon(Icons.music_note_rounded, color: Colors.white54),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, _) => Container(color: Colors.white10),
      errorWidget: (_, _, _) => Container(
        color: Colors.white12,
        child: const Icon(Icons.music_note_rounded, color: Colors.white54),
      ),
    );
  }
}
