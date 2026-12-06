import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../player/player_controller.dart';
import '../settings/settings_screen.dart';
import '../widgets/track_tile.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onQuickSearch});

  final void Function(String query) onQuickSearch;

  static const List<_MoodItem> _moods = [
    _MoodItem('Anime Openings', 'anime opening', Color(0xFFFF4D8D)),
    _MoodItem('Bangla Lofi', 'bangla lofi chill', Color(0xFF38BDF8)),
    _MoodItem('Hindi Hits', 'arijit singh hits', Color(0xFFF59E0B)),
    _MoodItem('Tokyo Night', 'japanese city pop', Color(0xFFA855F7)),
    _MoodItem('Phonk & Drive', 'phonk drift', Color(0xFFEF4444)),
    _MoodItem('Study Beats', 'lofi hip hop beats', Color(0xFF1DB954)),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final trendingAsync = ref.watch(trendingTracksProvider);
    final theme = ref.watch(themeSettingsProvider);
    final accent = ref.watch(
          playerControllerProvider.select((s) => s.dynamicAccent),
        ) ??
        theme.preset.accent;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: accent,
        onRefresh: () async {
          ref.invalidate(trendingTracksProvider);
          await ref.read(libraryProvider.notifier).refresh();
        },
        child: CustomScrollView(
          slivers: [
            // Top Greeting & Settings Bar
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [accent, theme.preset.secondaryAccent],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.music_note_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'Kuroasae • Multi-Server Anime Audio',
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.tune_rounded, color: Colors.white),
                      tooltip: 'Anime Theme & Servers',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Spotify-style 2-column Recently Played Grid
            if (library.recent.isNotEmpty) ...[
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, idx) {
                      final track = library.recent[idx];
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => ref
                            .read(playerControllerProvider.notifier)
                            .playTrack(track, queue: library.recent),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(8),
                                ),
                                child: SizedBox(
                                  width: 54,
                                  height: 54,
                                  child: TrackArtwork(url: track.artworkUrl),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Text(
                                    track.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                    childCount: library.recent.take(6).length,
                  ),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    mainAxisExtent: 54,
                  ),
                ),
              ),
            ],

            // Quick Anime & Music Vibes
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'Anime & Music Vibes',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  scrollDirection: Axis.horizontal,
                  itemCount: _moods.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final m = _moods[i];
                    return ActionChip(
                      backgroundColor: m.color.withValues(alpha: 0.22),
                      side: BorderSide(color: m.color.withValues(alpha: 0.5)),
                      label: Text(
                        m.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => onQuickSearch(m.query),
                    );
                  },
                ),
              ),
            ),

            // Trending Discovery Section
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 20, 16, 6),
                child: Text(
                  'Discover Across Servers',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            trendingAsync.when(
              data: (tracks) {
                if (tracks.isEmpty) {
                  return const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Search any song in the Search tab or check Server Status in Settings.',
                        style: TextStyle(color: Colors.white60),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => TrackTile(
                      track: tracks[i],
                      queueContext: tracks,
                    ),
                    childCount: tracks.length,
                  ),
                );
              },
              loading: () => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: CircularProgressIndicator(color: accent),
                  ),
                ),
              ),
              error: (err, _) => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Could not load discovery right now. Use Search or check Servers.\n$err',
                    style: const TextStyle(color: Colors.white60),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 150)),
          ],
        ),
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }
}

class _MoodItem {
  const _MoodItem(this.label, this.query, this.color);
  final String label;
  final String query;
  final Color color;
}
