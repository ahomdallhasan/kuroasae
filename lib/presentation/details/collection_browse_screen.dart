import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../domain/models/track.dart';
import '../../player/player_controller.dart';
import '../widgets/anime_backdrop.dart';
import '../widgets/track_tile.dart';

enum CollectionKind { artist, album }

class CollectionBrowseScreen extends ConsumerStatefulWidget {
  const CollectionBrowseScreen({
    super.key,
    required this.kind,
    required this.title,
    this.subtitle,
    this.artworkUrl = '',
  });

  final CollectionKind kind;
  final String title;
  final String? subtitle;
  final String artworkUrl;

  @override
  ConsumerState<CollectionBrowseScreen> createState() =>
      _CollectionBrowseScreenState();
}

class _CollectionBrowseScreenState
    extends ConsumerState<CollectionBrowseScreen> {
  List<Track> _tracks = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = widget.kind == CollectionKind.artist
          ? widget.title
          : '${widget.title} ${widget.subtitle ?? ''}';
      final res = await ref.read(musicRepoProvider).searchAll(
            query.trim(),
            configs: ref.read(serverConfigsProvider),
            limitPerProvider: 15,
          );
      if (mounted) {
        setState(() {
          _tracks = res.tracks;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeSettingsProvider);
    final accent = ref.watch(
          playerControllerProvider.select((s) => s.dynamicAccent),
        ) ??
        theme.preset.accent;

    final heroArt = widget.artworkUrl.isNotEmpty
        ? widget.artworkUrl
        : (_tracks.isNotEmpty ? _tracks.first.artworkUrl : '');

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimeBackdrop(
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              expandedHeight: 240,
              pinned: true,
              backgroundColor: Colors.black.withValues(alpha: 0.65),
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (heroArt.isNotEmpty)
                      TrackArtwork(url: heroArt)
                    else
                      Container(color: accent.withValues(alpha: 0.25)),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.15),
                            Colors.black.withValues(alpha: 0.88),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: accent.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        widget.kind == CollectionKind.artist
                            ? 'Artist Radio & Top Tracks'
                            : 'Album Tracks',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (_tracks.isNotEmpty) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white30),
                        ),
                        onPressed: () {
                          final idx = Random().nextInt(_tracks.length);
                          ref
                              .read(playerControllerProvider.notifier)
                              .playTrack(_tracks[idx], queue: _tracks);
                        },
                        icon: const Icon(Icons.shuffle_rounded, size: 18),
                        label: const Text('Shuffle'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                        ),
                        onPressed: () => ref
                            .read(playerControllerProvider.notifier)
                            .playTrack(_tracks.first, queue: _tracks),
                        icon: const Icon(Icons.play_arrow_rounded, size: 20),
                        label: const Text('Play'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_loading)
              SliverFillRemaining(
                child: Center(
                  child: CircularProgressIndicator(color: accent),
                ),
              )
            else if (_error != null)
              SliverFillRemaining(
                child: Center(
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.white60),
                  ),
                ),
              )
            else if (_tracks.isEmpty)
              const SliverFillRemaining(
                child: Center(
                  child: Text(
                    'No tracks found.',
                    style: TextStyle(color: Colors.white60),
                  ),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (_, i) => TrackTile(
                    track: _tracks[i],
                    queueContext: _tracks,
                  ),
                  childCount: _tracks.length,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ),
      ),
    );
  }
}
