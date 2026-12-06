import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';
import '../../player/player_controller.dart';
import '../widgets/anime_backdrop.dart';
import '../widgets/track_tile.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final theme = ref.watch(themeSettingsProvider);
    final accent = ref.watch(
          playerControllerProvider.select((s) => s.dynamicAccent),
        ) ??
        theme.preset.accent;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Your Library',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.link_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                  tooltip: 'Import Spotify / YouTube Playlist',
                  onPressed: () => _showImportDialog(context),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.add_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                  tooltip: 'Create Playlist',
                  onPressed: () async {
                    final name = await showCreatePlaylistDialog(context);
                    if (name != null && name.isNotEmpty) {
                      await ref
                          .read(libraryProvider.notifier)
                          .createPlaylist(name);
                    }
                  },
                ),
              ],
            ),
          ),

          // Library Filter Pills
          SizedBox(
            height: 46,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              scrollDirection: Axis.horizontal,
              children: [
                _pill('Playlists (${library.playlists.length})', 0, accent),
                const SizedBox(width: 8),
                _pill('Liked (${library.favorites.length})', 1, accent),
                const SizedBox(width: 8),
                _pill('Offline (${library.downloads.length})', 2, accent),
                const SizedBox(width: 8),
                _pill('History (${library.recent.length})', 3, accent),
              ],
            ),
          ),

          Expanded(
            child: switch (_tabIndex) {
              0 => _buildPlaylists(library.playlists, accent),
              1 => _buildTrackList(
                  library.favorites,
                  'No liked songs yet. Tap the heart icon on any track!',
                ),
              2 => _buildTrackList(
                  library.downloads,
                  'No offline tracks yet. Use the menu -> Download on any song.',
                ),
              _ => _buildTrackList(
                  library.recent,
                  'Nothing played yet. Play a track to see your history.',
                ),
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showImportDialog(BuildContext context) async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A26),
        title: const Text(
          'Import Playlist',
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Paste Spotify or YouTube playlist URL',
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
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (url == null || url.isEmpty || !context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Importing playlist tracks...')),
    );
    try {
      final res =
          await ref.read(libraryProvider.notifier).importPlaylistFromUrl(url);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Imported "${res.name}" (${res.count} tracks from ${res.source})',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  Widget _pill(String label, int idx, Color accent) {
    final selected = _tabIndex == idx;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.black : Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
        ),
      ),
      selected: selected,
      selectedColor: accent,
      backgroundColor: Colors.white.withValues(alpha: 0.1),
      side: BorderSide.none,
      onSelected: (_) => setState(() => _tabIndex = idx),
    );
  }

  Widget _buildPlaylists(List<UserPlaylist> playlists, Color accent) {
    if (playlists.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'No playlists yet',
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  onPressed: () async {
                    final name = await showCreatePlaylistDialog(context);
                    if (name != null && name.isNotEmpty) {
                      await ref
                          .read(libraryProvider.notifier)
                          .createPlaylist(name);
                    }
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Create Playlist'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white30),
                  ),
                  onPressed: () => _showImportDialog(context),
                  icon: const Icon(Icons.link_rounded),
                  label: const Text('Import Link'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 150),
      itemCount: playlists.length,
      itemBuilder: (_, i) {
        final pl = playlists[i];
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 52,
              height: 52,
              child: TrackArtwork(url: pl.coverUrl ?? ''),
            ),
          ),
          title: Text(
            pl.name,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            '${pl.trackCount} tracks',
            style: const TextStyle(color: Colors.white60),
          ),
          trailing: IconButton(
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: Colors.white54,
            ),
            onPressed: () =>
                ref.read(libraryProvider.notifier).deletePlaylist(pl.id),
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _PlaylistDetailScreen(playlist: pl),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTrackList(List<Track> tracks, String emptyMsg) {
    if (tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyMsg,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 150),
      itemCount: tracks.length,
      itemBuilder: (_, i) => TrackTile(
        track: tracks[i],
        queueContext: tracks,
      ),
    );
  }
}

class _PlaylistDetailScreen extends ConsumerStatefulWidget {
  const _PlaylistDetailScreen({required this.playlist});

  final UserPlaylist playlist;

  @override
  ConsumerState<_PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<_PlaylistDetailScreen> {
  List<Track> _tracks = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await ref
        .read(libraryRepoProvider)
        .getPlaylistTracks(widget.playlist.id);
    if (mounted) {
      setState(() {
        _tracks = rows;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimeBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                title: Text(widget.playlist.name),
                actions: [
                  if (_tracks.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.play_circle_fill_rounded, size: 32),
                      onPressed: () => ref
                          .read(playerControllerProvider.notifier)
                          .playTrack(_tracks.first, queue: _tracks),
                    ),
                ],
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _tracks.isEmpty
                        ? const Center(
                            child: Text(
                              'No tracks in this playlist yet.',
                              style: TextStyle(color: Colors.white60),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _tracks.length,
                            itemBuilder: (_, i) {
                              final track = _tracks[i];
                              return TrackTile(
                                track: track,
                                queueContext: _tracks,
                                onRemoveFromPlaylist: () async {
                                  await ref
                                      .read(libraryProvider.notifier)
                                      .removeTrackFromPlaylist(
                                        widget.playlist.id,
                                        track.uniqueKey,
                                      );
                                  await _load();
                                },
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
