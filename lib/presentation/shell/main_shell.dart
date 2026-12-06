import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../player/player_controller.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../player/mini_player.dart';
import '../search/search_screen.dart';
import '../widgets/anime_backdrop.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _tabIndex = 0;
  String? _pendingSearch;

  void _openQuickSearch(String query) {
    setState(() {
      _pendingSearch = query;
      _tabIndex = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeSettingsProvider);
    final accent = ref.watch(
          playerControllerProvider.select((s) => s.dynamicAccent),
        ) ??
        theme.preset.accent;

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimeBackdrop(
        child: Stack(
          children: [
            IndexedStack(
              index: _tabIndex,
              children: [
                HomeScreen(onQuickSearch: _openQuickSearch),
                SearchScreen(externalQuery: _pendingSearch),
                const LibraryScreen(),
              ],
            ),

            // Persistent MiniPlayer + Spotify-style translucent bottom nav
            Align(
              alignment: Alignment.bottomCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const MiniPlayer(),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.72),
                          Colors.black.withValues(alpha: 0.94),
                        ],
                      ),
                    ),
                    child: NavigationBar(
                      height: 66,
                      backgroundColor: Colors.transparent,
                      indicatorColor: accent.withValues(alpha: 0.22),
                      selectedIndex: _tabIndex,
                      onDestinationSelected: (i) =>
                          setState(() => _tabIndex = i),
                      labelBehavior:
                          NavigationDestinationLabelBehavior.alwaysShow,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.home_outlined, color: Colors.white60),
                          selectedIcon:
                              Icon(Icons.home_rounded, color: Colors.white),
                          label: 'Home',
                        ),
                        NavigationDestination(
                          icon:
                              Icon(Icons.search_rounded, color: Colors.white60),
                          selectedIcon:
                              Icon(Icons.search_rounded, color: Colors.white),
                          label: 'Search',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.library_music_outlined,
                              color: Colors.white60),
                          selectedIcon: Icon(Icons.library_music_rounded,
                              color: Colors.white),
                          label: 'Library',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
