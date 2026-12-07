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
    final (backColor, frontColor) = switch (biome) {
      'DESERT' => (const Color(0x664A2115), const Color(0x8E2F140C)),
      'FOREST' => (const Color(0x6E183A18), const Color(0x980D240E)),
      'RAIN' || 'STORM' => (const Color(0x6E122C38), const Color(0x980A1C24)),
      'ICE' => (const Color(0x661C415C), const Color(0x8A11283B)),
      'VOLCANO' => (const Color(0x761E0A08), const Color(0xA4100403)),
      'COSMOS' => (const Color(0x701A0E33), const Color(0x9A0E061E)),
      _ => (const Color(0x60261913), const Color(0x88160E0A)),
    };

    // Continuous dense lower cutaway foliage/terrain silhouette strip
    // anchored strictly in the lower ground cutaway (never covering obstacles).
    final bandBaseY = h + 2.0;
    const scallopSpan = 64.0;
    final shift = _scrollOffset % scallopSpan;

    _tuftPath.reset();
    _tuftPath.moveTo(-scallopSpan, bandBaseY);
    for (double x = -scallopSpan - shift; x <= w + scallopSpan; x += scallopSpan) {
      final crest = 18.0 + ((x + shift) / scallopSpan).round().abs() % 3 * 5.0;
      _tuftPath.quadraticBezierTo(
        x + scallopSpan * 0.25,
        bandBaseY - crest - 6.0,
        x + scallopSpan * 0.5,
        bandBaseY - crest * 0.65,
      );
      _tuftPath.quadraticBezierTo(
        x + scallopSpan * 0.78,
        bandBaseY - crest - 3.0,
        x + scallopSpan,
        bandBaseY - 12.0,
      );
    }
    _tuftPath.lineTo(w + scallopSpan, bandBaseY);
    _tuftPath.close();
    _foregroundSilhouettePaint.color = backColor;
    canvas.drawPath(_tuftPath, _foregroundSilhouettePaint);

    // Deeper darker front layer offset faster across bottom 14px edge
    final frontShift = (_scrollOffset * 1.18) % 52.0;
    _tuftPath.reset();
    _tuftPath.moveTo(-52.0, bandBaseY);
    for (double x = -52.0 - frontShift; x <= w + 52.0; x += 52.0) {
      _tuftPath.quadraticBezierTo(
        x + 26.0,
        bandBaseY - 22.0,
        x + 52.0,
        bandBaseY - 8.0,
      );
    }
    _tuftPath.lineTo(w + 52.0, bandBaseY);
    _tuftPath.close();
    _foregroundSilhouettePaint.color = frontColor;
    canvas.drawPath(_tuftPath, _foregroundSilhouettePaint);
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
