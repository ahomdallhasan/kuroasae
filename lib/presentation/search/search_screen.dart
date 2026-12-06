import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../player/player_controller.dart';
import '../widgets/track_tile.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.externalQuery});

  final String? externalQuery;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();

  static const List<_BrowseCategory> _categories = [
    _BrowseCategory('Anime OST', 'anime ost opening', Color(0xFFFF4D8D)),
    _BrowseCategory('Bangla Music', 'bangla songs hits', Color(0xFF10B981)),
    _BrowseCategory('Hindi Hits', 'bollywood hindi songs', Color(0xFFF59E0B)),
    _BrowseCategory('J-Pop / Vocaloid', 'jpop yoasobi ado', Color(0xFF8B5CF6)),
    _BrowseCategory('English Pop', 'english pop hits', Color(0xFF3B82F6)),
    _BrowseCategory('Lo-Fi Night', 'lofi anime chill', Color(0xFFEC4899)),
  ];

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.externalQuery != null &&
        widget.externalQuery!.isNotEmpty &&
        widget.externalQuery != oldWidget.externalQuery) {
      _controller.text = widget.externalQuery!;
      Future.microtask(() {
        ref.read(searchProvider.notifier).search(widget.externalQuery!);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searchState = ref.watch(searchProvider);
    final servers = ref.watch(serverConfigsProvider);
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
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Text(
              'Search',
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),

          // Spotify-style Search Field
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              style: const TextStyle(color: Colors.white),
              onSubmitted: (q) => ref.read(searchProvider.notifier).search(
                    q,
                    providerId: searchState.selectedProviderId,
                  ),
              decoration: InputDecoration(
                hintText: 'Songs, artists, anime OST...',
                hintStyle: const TextStyle(color: Colors.white54),
                prefixIcon: const Icon(Icons.search_rounded, color: Colors.white),
                suffixIcon: _controller.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded,
                            color: Colors.white70),
                        onPressed: () {
                          _controller.clear();
                          ref.read(searchProvider.notifier).search('');
                          setState(() {});
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),

          // Multi-Server Filter Chips
          SizedBox(
            height: 50,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              scrollDirection: Axis.horizontal,
              children: [
                _filterChip(
                  label: 'All Servers',
                  selected: searchState.selectedProviderId == null,
                  accent: accent,
                  onTap: () => ref.read(searchProvider.notifier).setFilter(null),
                ),
                const SizedBox(width: 8),
                ...servers.where((s) => s.isEnabled).map(
                      (s) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _filterChip(
                          label: s.name,
                          selected: searchState.selectedProviderId == s.id,
                          accent: accent,
                          onTap: () =>
                              ref.read(searchProvider.notifier).setFilter(s.id),
                        ),
                      ),
                    ),
              ],
            ),
          ),

          if (searchState.errors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Text(
                'Some servers timed out: ${searchState.errors.keys.join(', ')} (using active servers)',
                style: const TextStyle(color: Colors.amberAccent, fontSize: 11.5),
              ),
            ),

          Expanded(
            child: searchState.isLoading
                ? Center(child: CircularProgressIndicator(color: accent))
                : searchState.query.isEmpty
                    ? _buildBrowseCategories()
                    : searchState.results.isEmpty
                        ? const Center(
                            child: Text(
                              'No matching tracks found across active servers.',
                              style: TextStyle(color: Colors.white60),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.only(bottom: 150),
                            itemCount: searchState.results.length,
                            itemBuilder: (_, i) => TrackTile(
                              track: searchState.results[i],
                              queueContext: searchState.results,
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.black : Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
      selected: selected,
      selectedColor: accent,
      backgroundColor: Colors.white.withValues(alpha: 0.1),
      side: BorderSide.none,
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildBrowseCategories() {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 150),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 86,
      ),
      itemCount: _categories.length,
      itemBuilder: (_, i) {
        final c = _categories[i];
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            _controller.text = c.query;
            setState(() {});
            ref.read(searchProvider.notifier).search(c.query);
          },
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  c.color.withValues(alpha: 0.85),
                  c.color.withValues(alpha: 0.35),
                ],
              ),
            ),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                c.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BrowseCategory {
  const _BrowseCategory(this.title, this.query, this.color);
  final String title;
  final String query;
  final Color color;
}
