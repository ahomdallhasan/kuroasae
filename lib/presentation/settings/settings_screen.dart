import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/anime_theme.dart';
import '../../domain/models/playlist.dart';
import '../../player/player_controller.dart';
import '../widgets/anime_backdrop.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _pinging = false;

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeSettingsProvider);
    final servers = ref.watch(serverConfigsProvider);
    final accent = theme.preset.accent;

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimeBackdrop(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const Text(
                    'Anime Theme & Server Control',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // ---------------- Anime Theme Section ----------------
              _sectionTitle('Anime Background Theme'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AnimeThemePreset.values.map((p) {
                  final selected =
                      theme.customWallpaperPath == null && theme.preset == p;
                  return ChoiceChip(
                    label: Text(
                      p.label,
                      style: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    selected: selected,
                    selectedColor: p.accent,
                    backgroundColor: Colors.white.withValues(alpha: 0.1),
                    side: BorderSide.none,
                    onSelected: (_) => ref
                        .read(themeSettingsProvider.notifier)
                        .setPreset(p),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: accent.withValues(alpha: 0.7)),
                ),
                onPressed: () async {
                  final picker = ImagePicker();
                  final file =
                      await picker.pickImage(source: ImageSource.gallery);
                  if (file != null) {
                    await ref
                        .read(themeSettingsProvider.notifier)
                        .setCustomWallpaper(file.path);
                  }
                },
                icon: const Icon(Icons.wallpaper_rounded),
                label: Text(
                  theme.customWallpaperPath != null
                      ? 'Change Custom Anime Wallpaper'
                      : 'Pick Anime Wallpaper from Gallery',
                ),
              ),
              const SizedBox(height: 12),
              _sliderRow(
                label: 'Background Blur (${theme.blurSigma.toStringAsFixed(1)})',
                value: theme.blurSigma,
                min: 0,
                max: 20,
                accent: accent,
                onChanged: (v) =>
                    ref.read(themeSettingsProvider.notifier).setBlur(v),
              ),
              _sliderRow(
                label:
                    'Dark Readability (${(theme.darkOverlayOpacity * 100).round()}%)',
                value: theme.darkOverlayOpacity,
                min: 0.25,
                max: 0.90,
                accent: accent,
                onChanged: (v) => ref
                    .read(themeSettingsProvider.notifier)
                    .setOverlayOpacity(v),
              ),

              const SizedBox(height: 22),

              // ---------------- Multi-Server Engine Section ----------------
              Row(
                children: [
                  Expanded(child: _sectionTitle('Multi-Server Priority & Health')),
                  FilledButton.tonalIcon(
                    onPressed: _pinging
                        ? null
                        : () async {
                            setState(() => _pinging = true);
                            await ref
                                .read(serverConfigsProvider.notifier)
                                .pingAll();
                            if (mounted) setState(() => _pinging = false);
                          },
                    icon: _pinging
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.speed_rounded, size: 18),
                    label: const Text('Test All'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Kuroasae extracts audio from top priority first and auto-falls back down this list if a server fails.',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 10),

              ...servers.map((s) => _serverCard(s, accent)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required Color accent,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          activeColor: accent,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _serverCard(ServerConfig s, Color accent) {
    final statusColor = s.isHealthy == null
        ? Colors.white38
        : (s.isHealthy! ? Colors.greenAccent : Colors.redAccent);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: accent.withValues(alpha: 0.25),
                child: Text(
                  '${s.priority}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          s.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusColor,
                          ),
                        ),
                        if (s.lastLatencyMs != null) ...[
                          const SizedBox(width: 5),
                          Text(
                            '${s.lastLatencyMs}ms',
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      s.subtitle,
                      style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Switch(
                value: s.isEnabled,
                activeThumbColor: accent,
                onChanged: (v) => ref
                    .read(serverConfigsProvider.notifier)
                    .toggleServer(s.id, v),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_upward_rounded,
                    color: Colors.white70, size: 19),
                onPressed: () => ref
                    .read(serverConfigsProvider.notifier)
                    .movePriority(s.id, -1),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward_rounded,
                    color: Colors.white70, size: 19),
                onPressed: () => ref
                    .read(serverConfigsProvider.notifier)
                    .movePriority(s.id, 1),
              ),
              if (s.id == 'piped' || s.id == 'jiosaavn' || s.id == 'audius')
                TextButton.icon(
                  onPressed: () => _editCustomUrl(s),
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: Text(
                    s.customBaseUrl != null
                        ? 'Custom URL set'
                        : 'Custom Mirror URL',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          if (s.lastError != null && s.lastError!.isNotEmpty)
            Text(
              s.lastError!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.redAccent, fontSize: 11),
            ),
        ],
      ),
    );
  }

  Future<void> _editCustomUrl(ServerConfig s) async {
    final ctrl = TextEditingController(text: s.customBaseUrl ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A26),
        title: Text('Custom URL (${s.name})',
            style: const TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'https://your-mirror.example.com (blank = auto)',
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null) {
      await ref.read(serverConfigsProvider.notifier).setCustomUrl(s.id, result);
    }
  }
}
