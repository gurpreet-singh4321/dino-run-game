import 'package:material_ui/material_ui.dart';
import 'package:flame/components.dart';
import '../game/dino_game.dart';
import '../game/game_state.dart';

/// Cinematic foreground layer adding:
/// 1. High-speed foreground silhouettes (1.45x parallax) along the bottom edge.
/// 2. Soft photographic vignette + warm biome horizon glow.
/// 3. Velocity-based aerodynamic wind streaks.
class ForegroundAtmosphere extends PositionComponent with HasGameReference<DinoGame> {
  double _scrollOffset = 0;
  final Paint _streakPaint = Paint()
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round;
  final Paint _vignettePaint = Paint();
  final Paint _horizonGlowPaint = Paint();
  final Paint _foregroundSilhouettePaint = Paint();
  final Path _tuftPath = Path();
  String? _cachedVignetteKey;
  String? _cachedGlowKey;

  ForegroundAtmosphere() {
    priority = 25; // Renders in front of gameplay plane, behind UI HUD
  }

  @override
  Future<void> onLoad() async {
    size = game.size;
  }

  @override
  void update(double dt) {
    super.update(dt);
    size = game.size;

    if (game.state == GameState.playing || game.state == GameState.spaceMode) {
      _scrollOffset += game.speedManager.currentSpeed * 1.45 * dt;
    }
  }

  @override
  void render(Canvas canvas) {
    if (game.state == GameState.menu) return;

    final w = size.x;
    final h = size.y;
    if (w <= 0 || h <= 0) return;

    final biomeName = game.biomeManager.effectiveBiome.name;

    // 1. Subtle horizon atmospheric haze tying background into ground plane
    if (game.state != GameState.spaceMode) {
      final groundY = game.ground.groundY;
      final glowKey = '$biomeName|${w.toInt()}|${groundY.toInt()}';
      if (_cachedGlowKey != glowKey) {
        _cachedGlowKey = glowKey;
        final glowColor = switch (biomeName) {
          'DESERT' => const Color(0x36FFD480),
          'FOREST' => const Color(0x309CE89A),
          'RAIN' || 'STORM' => const Color(0x2E74D4EC),
          'ICE' => const Color(0x38D6F8FF),
          'VOLCANO' => const Color(0x3CFF7034),
          'COSMOS' => const Color(0x2EA98BFF),
          _ => const Color(0x24FFE6A8),
        };
        final glowRect = Rect.fromLTWH(0, groundY - 46, w, 54);
        _horizonGlowPaint.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, glowColor, Colors.transparent],
          stops: const [0.0, 0.78, 1.0],
        ).createShader(glowRect);
      }
      canvas.drawRect(
        Rect.fromLTWH(0, game.ground.groundY - 46, w, 54),
        _horizonGlowPaint,
      );

      // 2. High-speed foreground depth silhouettes along the bottom edge
      _renderForegroundSilhouettes(canvas, w, h, biomeName);
    }

    // 3. Soft edge photographic vignette framing
    final vKey = '${w.toInt()}x${h.toInt()}';
    if (_cachedVignetteKey != vKey) {
      _cachedVignetteKey = vKey;
      final rect = Rect.fromLTWH(0, 0, w, h);
      _vignettePaint.shader = const RadialGradient(
        center: Alignment.center,
        radius: 0.92,
        colors: [
          Color(0x00000000),
          Color(0x00000000),
          Color(0x2B070C14),
        ],
        stops: [0.0, 0.62, 1.0],
      ).createShader(rect);
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), _vignettePaint);

    // 4. High-speed Aerodynamic Wind Streaks (Triggers at speed > 320)
    _renderSpeedStreaks(canvas, w, h);
  }

  void _renderForegroundSilhouettes(
    Canvas canvas,
    double w,
    double h,
    String biome,
  ) {
    final silhouetteColor = switch (biome) {
      'DESERT' => const Color(0x40381C13),
      'FOREST' => const Color(0x46152916),
      'RAIN' || 'STORM' => const Color(0x4410232D),
      'ICE' => const Color(0x401D3D54),
      'VOLCANO' => const Color(0x4A180907),
      'COSMOS' => const Color(0x44140B29),
      _ => const Color(0x381A1412),
    };
    _foregroundSilhouettePaint.color = silhouetteColor;

    final span = w + 260.0;
    for (int i = 0; i < 6; i++) {
      final seed = i * 213.7;
      final px = span - ((_scrollOffset + seed * 1.9) % span) - 130.0;
      final baseW = 24.0 + (i % 3) * 14.0;
      final peakH = 12.0 + (i % 2) * 8.0;
      final baseY = h + 2.0;

      _tuftPath.reset();
      if (biome == 'ICE' || biome == 'COSMOS') {
        _tuftPath
          ..moveTo(px - baseW * 0.5, baseY)
          ..lineTo(px - baseW * 0.22, baseY - peakH)
          ..lineTo(px + baseW * 0.05, baseY - peakH * 0.55)
          ..lineTo(px + baseW * 0.25, baseY - peakH * 0.85)
          ..lineTo(px + baseW * 0.5, baseY)
          ..close();
      } else {
        final tilt = -4.0 - (i % 3) * 2.0;
        _tuftPath
          ..moveTo(px - baseW * 0.5, baseY)
          ..quadraticBezierTo(
            px - baseW * 0.25 + tilt,
            baseY - peakH * 0.8,
            px - baseW * 0.1 + tilt,
            baseY - peakH,
          )
          ..quadraticBezierTo(
            px + tilt * 0.3,
            baseY - peakH * 0.45,
            px + baseW * 0.14,
            baseY - peakH * 0.72,
          )
          ..quadraticBezierTo(
            px + baseW * 0.32,
            baseY - peakH * 0.35,
            px + baseW * 0.5,
            baseY,
          )
          ..close();
      }
      canvas.drawPath(_tuftPath, _foregroundSilhouettePaint);
    }
  }

  void _renderSpeedStreaks(Canvas canvas, double w, double h) {
    final currentSpeed = game.speedManager.currentSpeed;
    if (currentSpeed < 320) return;

    final intensity = ((currentSpeed - 320) / 130.0).clamp(0.0, 1.0);
    _streakPaint.color = Colors.white.withValues(alpha: 0.22 * intensity);

    for (int i = 0; i < 8; i++) {
      final seed = i * 137.5;
      final speedFactor = 1.6 + (i % 3) * 0.4;
      final sx = (w + 200) - ((_scrollOffset * speedFactor + seed * 2) % (w + 400));
      final sy = (i < 4) ? (25.0 + (i * 22.0)) : (h - 90.0 + ((i - 4) * 20.0));
      final len = 65.0 + (i % 4) * 45.0;

      canvas.drawLine(Offset(sx, sy), Offset(sx + len, sy), _streakPaint);
    }
  }
}
