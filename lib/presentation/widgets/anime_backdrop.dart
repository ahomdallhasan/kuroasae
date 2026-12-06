import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/anime_theme.dart';
import '../../player/player_controller.dart';

class AnimeBackdrop extends ConsumerStatefulWidget {
  const AnimeBackdrop({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AnimeBackdrop> createState() => _AnimeBackdropState();
}

class _AnimeBackdropState extends ConsumerState<AnimeBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeSettingsProvider);
    final dynamicGlow = ref.watch(
      playerControllerProvider.select((s) => s.dynamicAccent),
    );
    final accent = dynamicGlow ?? theme.preset.accent;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Base Wallpaper or Anime Gradient Canvas
        _buildBackgroundLayer(theme, accent),

        // Optional animated sakura petals for Sakura Midnight
        if (theme.customWallpaperPath == null &&
            theme.preset == AnimeThemePreset.sakuraMidnight)
          AnimatedBuilder(
            animation: _anim,
            builder: (context, _) => CustomPaint(
              painter: _SakuraPetalsPainter(progress: _anim.value),
            ),
          ),

        // Soft Blur
        if (theme.blurSigma > 0.2)
          BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: theme.blurSigma,
              sigmaY: theme.blurSigma,
            ),
            child: const SizedBox.expand(),
          ),

        // Spotify-dark readability vignette + subtle top glow
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                accent.withValues(alpha: 0.16),
                Color(0xFF0A0A0F).withValues(alpha: theme.darkOverlayOpacity),
                Color(0xFF08080C).withValues(
                  alpha: (theme.darkOverlayOpacity + 0.22).clamp(0.0, 0.96),
                ),
              ],
              stops: const [0.0, 0.42, 1.0],
            ),
          ),
        ),

        widget.child,
      ],
    );
  }

  Widget _buildBackgroundLayer(ThemeSettings theme, Color accent) {
    if (theme.customWallpaperPath != null &&
        File(theme.customWallpaperPath!).existsSync()) {
      return Image.file(
        File(theme.customWallpaperPath!),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _gradientPreset(theme.preset, accent),
      );
    }
    if (theme.preset.assetPath != null) {
      return Image.asset(
        theme.preset.assetPath!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _gradientPreset(theme.preset, accent),
      );
    }
    return _gradientPreset(theme.preset, accent);
  }

  Widget _gradientPreset(AnimeThemePreset preset, Color accent) {
    return Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.65, -0.7),
          radius: 1.35,
          colors: [
            preset.accent.withValues(alpha: 0.48),
            preset.secondaryAccent.withValues(alpha: 0.22),
            const Color(0xFF09090E),
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
    );
  }
}

class _SakuraPetalsPainter extends CustomPainter {
  _SakuraPetalsPainter({required this.progress});

  final double progress;
  static final List<_Petal> _petals = List.generate(22, (i) {
    final rng = Random(i * 1337);
    return _Petal(
      x: rng.nextDouble(),
      y: rng.nextDouble(),
      size: 4.0 + rng.nextDouble() * 5.0,
      speed: 0.6 + rng.nextDouble() * 0.8,
      drift: (rng.nextDouble() - 0.5) * 0.14,
      opacity: 0.25 + rng.nextDouble() * 0.45,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in _petals) {
      final t = (progress * p.speed + p.y) % 1.0;
      final px = ((p.x + sin(t * pi * 2) * 0.04 + p.drift * t) % 1.0) *
          size.width;
      final py = t * size.height;
      final paint = Paint()
        ..color = const Color(0xFFF9A8D4).withValues(alpha: p.opacity);
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(t * pi * 3);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: p.size * 1.4, height: p.size),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SakuraPetalsPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _Petal {
  const _Petal({
    required this.x,
    required this.y,
    required this.size,
    required this.speed,
    required this.drift,
    required this.opacity,
  });

  final double x;
  final double y;
  final double size;
  final double speed;
  final double drift;
  final double opacity;
}
