import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AnimeThemePreset {
  cyberRain(
    id: 'cyber_rain',
    label: 'Cyber Rain Studio',
    accent: Color(0xFFFF4D8D),
    secondaryAccent: Color(0xFF38BDF8),
    assetPath: 'assets/wallpapers/cyber_rain.jpg',
  ),
  sakuraMidnight(
    id: 'sakura_midnight',
    label: 'Sakura Midnight',
    accent: Color(0xFFF472B6),
    secondaryAccent: Color(0xFFA855F7),
    assetPath: null,
  ),
  crimsonShrine(
    id: 'crimson_shrine',
    label: 'Crimson Shrine',
    accent: Color(0xFFFB7185),
    secondaryAccent: Color(0xFFF59E0B),
    assetPath: null,
  ),
  spotifyPure(
    id: 'spotify_emerald',
    label: 'Obsidian Emerald',
    accent: Color(0xFF1DB954),
    secondaryAccent: Color(0xFF22D3EE),
    assetPath: null,
  );

  const AnimeThemePreset({
    required this.id,
    required this.label,
    required this.accent,
    required this.secondaryAccent,
    required this.assetPath,
  });

  final String id;
  final String label;
  final Color accent;
  final Color secondaryAccent;
  final String? assetPath;

  static AnimeThemePreset fromId(String? id) {
    return AnimeThemePreset.values.firstWhere(
      (e) => e.id == id,
      orElse: () => AnimeThemePreset.cyberRain,
    );
  }
}

class ThemeSettings {
  const ThemeSettings({
    required this.preset,
    this.customWallpaperPath,
    this.blurSigma = 6.0,
    this.darkOverlayOpacity = 0.68,
  });

  final AnimeThemePreset preset;
  final String? customWallpaperPath;
  final double blurSigma;
  final double darkOverlayOpacity;

  ThemeSettings copyWith({
    AnimeThemePreset? preset,
    String? customWallpaperPath,
    bool clearCustomWallpaper = false,
    double? blurSigma,
    double? darkOverlayOpacity,
  }) {
    return ThemeSettings(
      preset: preset ?? this.preset,
      customWallpaperPath: clearCustomWallpaper
          ? null
          : (customWallpaperPath ?? this.customWallpaperPath),
      blurSigma: blurSigma ?? this.blurSigma,
      darkOverlayOpacity: darkOverlayOpacity ?? this.darkOverlayOpacity,
    );
  }
}

class ThemeSettingsNotifier extends Notifier<ThemeSettings> {
  static const _kPreset = 'anime_theme_preset';
  static const _kCustomPath = 'anime_custom_wallpaper';
  static const _kBlur = 'anime_blur_sigma';
  static const _kOverlay = 'anime_overlay_opacity';

  @override
  ThemeSettings build() {
    _load();
    return const ThemeSettings(preset: AnimeThemePreset.cyberRain);
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = ThemeSettings(
      preset: AnimeThemePreset.fromId(prefs.getString(_kPreset)),
      customWallpaperPath: prefs.getString(_kCustomPath),
      blurSigma: prefs.getDouble(_kBlur) ?? 6.0,
      darkOverlayOpacity: prefs.getDouble(_kOverlay) ?? 0.68,
    );
  }

  Future<void> setPreset(AnimeThemePreset preset) async {
    state = state.copyWith(preset: preset, clearCustomWallpaper: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPreset, preset.id);
    await prefs.remove(_kCustomPath);
  }

  Future<void> setCustomWallpaper(String path) async {
    state = state.copyWith(customWallpaperPath: path);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCustomPath, path);
  }

  Future<void> setBlur(double blur) async {
    state = state.copyWith(blurSigma: blur);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kBlur, blur);
  }

  Future<void> setOverlayOpacity(double opacity) async {
    state = state.copyWith(darkOverlayOpacity: opacity);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kOverlay, opacity);
  }
}

final themeSettingsProvider =
    NotifierProvider<ThemeSettingsNotifier, ThemeSettings>(
  ThemeSettingsNotifier.new,
);

/// Extracts a soft vibrant glow color from the current album cover without discontinued plugins.
Future<Color> extractArtworkAccent(String imageUrl, Color fallback) async {
  if (imageUrl.isEmpty) return fallback;
  try {
    final scheme = await ColorScheme.fromImageProvider(
      provider: NetworkImage(imageUrl),
      brightness: Brightness.dark,
    );
    return scheme.primary;
  } catch (_) {
    return fallback;
  }
}
