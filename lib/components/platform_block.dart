import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flame/components.dart';
import '../game/dino_game.dart';
import '../game/game_state.dart';
import '../managers/audio_manager.dart';
import '../utils/vibration_util.dart';
import 'player.dart';

/// Biome-styled elevated one-way cliff terrace that Dino can jump onto,
/// run across, and drop off cleanly without horizontal collision traps.
class PlatformBlock extends PositionComponent with HasGameReference<DinoGame> {
  ui.Picture? _cachedPic;
  String _cachedBiome = '';

  double get topY => position.y;

  static final Paint _shadowPaint = Paint();

  PlatformBlock({required Vector2 position, required Vector2 size})
    : super(position: position, size: size) {
    priority = 4;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (game.state == GameState.playing) {
      position.x -= game.speedManager.currentSpeed * dt;
    }
    if (position.x + size.x < -80) {
      removeFromParent();
    }
  }

  @override
  void render(Canvas canvas) {
    final biome = game.biomeManager.effectiveBiome.name;
    if (_cachedPic == null || _cachedBiome != biome) {
      _cachedPic?.dispose();
      _cachedBiome = biome;
      _cachedPic = _recordTerracePicture(biome, size.x, size.y);
    }

    // Ground cast shadow directly below floating cliff terrace (zero-shader concentric soft ovals).
    final groundLocalY = game.ground.groundY - position.y;
    if (groundLocalY > size.y && groundLocalY < 260) {
      final alphaFade = (1.0 - (groundLocalY - size.y) / 260.0).clamp(0.35, 1.0);
      _shadowPaint.color = Color.fromRGBO(6, 9, 15, 0.14 * alphaFade);
      canvas.drawOval(
        Rect.fromLTWH(6, groundLocalY - 4, size.x - 12, 10),
        _shadowPaint,
      );
      _shadowPaint.color = Color.fromRGBO(6, 9, 15, 0.22 * alphaFade);
      canvas.drawOval(
        Rect.fromLTWH(16, groundLocalY - 2.5, math.max(8.0, size.x - 32), 6),
        _shadowPaint,
      );
    }

    canvas.drawPicture(_cachedPic!);
  }

  @override
  void onRemove() {
    _cachedPic?.dispose();
    _cachedPic = null;
    super.onRemove();
  }

  static ui.Picture _recordTerracePicture(
    String biome,
    double w,
    double h,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final palette = _TerracePalette.forBiome(biome);
    final bodyRect = Rect.fromLTWH(2, 6, w - 4, h - 6);
    final bodyRRect = RRect.fromRectAndCorners(
      bodyRect,
      topLeft: const Radius.circular(6),
      topRight: const Radius.circular(6),
      bottomLeft: const Radius.circular(11),
      bottomRight: const Radius.circular(11),
    );

    canvas.drawRRect(
      bodyRRect.shift(const Offset(0, 3)),
      Paint()..color = const Color(0x40070B12),
    );
    canvas.drawRRect(
      bodyRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.wallTop, palette.wallMid, palette.wallBottom],
        ).createShader(bodyRect),
    );

    canvas.save();
    canvas.clipRRect(bodyRRect);
    const cellW = 26.0;
    const cellH = 14.0;
    final tilePaint = Paint();
    for (int row = 0; row * cellH < h; row++) {
      final cy = 12.0 + row * cellH;
      final shift = row.isOdd ? cellW * 0.5 : 0.0;
      for (double cx = -cellW + shift; cx < w + cellW; cx += cellW) {
        final diamond = Path()
          ..moveTo(cx, cy - cellH * 0.42)
          ..lineTo(cx + cellW * 0.42, cy)
          ..lineTo(cx, cy + cellH * 0.42)
          ..lineTo(cx - cellW * 0.42, cy)
          ..close();
        tilePaint.color = row == 0
            ? palette.wallHighlight.withValues(alpha: 0.25)
            : palette.wallShadow.withValues(alpha: 0.28);
        canvas.drawPath(diamond, tilePaint);
        canvas.drawPath(
          diamond,
          Paint()
            ..color = palette.outline.withValues(alpha: 0.16)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      }
    }

    canvas.drawRect(
      Rect.fromLTWH(2, 6, 8, h),
      Paint()..color = palette.wallHighlight.withValues(alpha: 0.28),
    );
    canvas.drawRect(
      Rect.fromLTWH(w - 11, 6, 9, h),
      Paint()..color = palette.wallShadow.withValues(alpha: 0.42),
    );
    canvas.restore();

    canvas.drawRRect(
      bodyRRect,
      Paint()
        ..color = palette.outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final lipPath = Path()..moveTo(0, 7);
    lipPath.quadraticBezierTo(0, 0, 8, 0);
    lipPath.lineTo(w - 8, 0);
    lipPath.quadraticBezierTo(w, 0, w, 7);
    lipPath.lineTo(w, 12);
    const toothW = 16.0;
    for (double x = w; x > 0; x -= toothW) {
      final midX = math.max(0.0, x - toothW * 0.5);
      final endX = math.max(0.0, x - toothW);
      lipPath.lineTo(midX, 17.5);
      lipPath.lineTo(endX, 11.5);
    }
    lipPath.close();

    canvas.drawPath(
      lipPath.shift(const Offset(0, 3.0)),
      Paint()..color = const Color(0x4D070B12),
    );
    canvas.drawPath(
      lipPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.capHighlight, palette.capMid, palette.capShadow],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, 18)),
    );
    canvas.drawLine(
      const Offset(7, 2.2),
      Offset(w - 7, 2.2),
      Paint()
        ..color = palette.capRim
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      lipPath,
      Paint()
        ..color = palette.capOutline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round,
    );

    return recorder.endRecording();
  }
}

enum RelicReward { shield, magnet, giant, guard, cart, jackpotCoins }

typedef QuestionBlock = RelicCrate;

/// Original Dino Relic Crate (paw/amber crest, not a Mario "?" cube) that grants
/// a random power-up or coin jackpot when Dino jumps or spin-dashes through it.
class RelicCrate extends PositionComponent with HasGameReference<DinoGame> {
  bool used = false;
  double _bumpTimer = 0.0;
  static const double _bumpDuration = 0.22;
  double _bobTime = 0.0;
  final math.Random _rng;
  RelicReward? grantedReward;

  static final ui.Picture _activePic = _recordCratePic(used: false);
  static final ui.Picture _usedPic = _recordCratePic(used: true);

  RelicCrate({required Vector2 position, int? seed})
    : _rng = math.Random(seed),
      super(position: position, size: Vector2.all(38)) {
    priority = 6;
  }

  RelicReward? trigger(Player player) {
    if (used) return null;
    used = true;
    _bumpTimer = _bumpDuration;

    final roll = _rng.nextDouble();
    final RelicReward reward;
    if (roll < 0.24) {
      reward = RelicReward.shield;
      player.shieldTimer = math.max(
        player.shieldTimer,
        8.0 + game.coinManager.shieldLevel * 2.0,
      );
    } else if (roll < 0.48) {
      reward = RelicReward.magnet;
      player.magnetTimer = math.max(
        player.magnetTimer,
        8.0 + game.coinManager.magnetLevel * 2.0,
      );
    } else if (roll < 0.68) {
      reward = RelicReward.giant;
      final feetY = player.position.y + player.size.y * player.scale.y;
      player.giantTimer = math.max(player.giantTimer, 6.0);
      player.scale = Vector2.all(1.38);
      player.position.y = feetY - player.size.y * player.scale.y;
    } else if (roll < 0.84) {
      reward = RelicReward.guard;
      player.invincibleTimer = math.max(player.invincibleTimer, 4.5);
    } else if (roll < 0.94 && player.cart.charges == 0 && player.giantTimer <= 0) {
      reward = RelicReward.cart;
      player.collectCart();
    } else {
      reward = RelicReward.jackpotCoins;
      game.coinManager.collectCoins(5);
    }

    grantedReward = reward;
    game.coinManager.collectCoins(2);
    game.score += 60;
    game.hud.triggerCoinPulse();
    game.hud.triggerScorePop();
    AudioManager.playMilestoneChime();
    GameVibration.lightImpact();

    final center = Vector2(position.x + size.x * 0.5, position.y);
    game.particlePool.emitCoinCollect(center);
    game.particlePool.emitNearMiss(center);
    return reward;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _bobTime += dt;
    if (game.state == GameState.playing) {
      position.x -= game.speedManager.currentSpeed * dt;
    }
    if (_bumpTimer > 0) {
      _bumpTimer = math.max(0.0, _bumpTimer - dt);
    }
    if (position.x + size.x < -60) {
      removeFromParent();
    }
  }

  @override
  void render(Canvas canvas) {
    final bumpOffset = _bumpTimer > 0
        ? -12.0 * math.sin((_bumpTimer / _bumpDuration) * math.pi)
        : 0.0;
    final idleBob = used ? 0.0 : math.sin(_bobTime * 3.8) * 1.8;

    canvas.save();
    canvas.translate(0, bumpOffset + idleBob);
    canvas.drawPicture(used ? _usedPic : _activePic);
    canvas.restore();
  }

  static ui.Picture _recordCratePic({required bool used}) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const s = 38.0;
    const rect = Rect.fromLTWH(0, 0, s, s);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(9));

    // Soft cast shadow
    canvas.drawRRect(
      rrect.shift(const Offset(0, 3)),
      Paint()..color = const Color(0x45070A10),
    );

    // Original Dino Explorer Emerald-Teal & Warm Amber Crate (distinct from Mario "?")
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: used
              ? const [Color(0xFF7B6A5A), Color(0xFF56493E), Color(0xFF393029)]
              : const [Color(0xFF59E8C8), Color(0xFF1AA78D), Color(0xFF0E685C)],
        ).createShader(rect),
    );

    // Recessed gold/timber inner bevel frame
    final innerRRect = RRect.fromRectAndRadius(
      rect.deflate(4.0),
      const Radius.circular(6.0),
    );
    canvas.drawRRect(
      innerRRect,
      Paint()
        ..color = used ? const Color(0x28000000) : const Color(0xFFFFD86F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Corner gold studs
    final studColor = used
        ? const Color(0xFF332A23)
        : const Color(0xFFFFE599);
    for (final pt in const [
      Offset(6.5, 6.5),
      Offset(s - 6.5, 6.5),
      Offset(6.5, s - 6.5),
      Offset(s - 6.5, s - 6.5),
    ]) {
      canvas.drawCircle(pt, 1.8, Paint()..color = studColor);
    }

    // Crisp outer rim
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = used ? const Color(0xFF251E19) : const Color(0xFF0A3D36)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    // Centered glowing Dino Paw / Relic Crest emblem when active
    if (!used) {
      final glowPaint = Paint()..color = const Color(0x44FFF6B3);
      canvas.drawCircle(const Offset(s * 0.5, s * 0.5), 10.5, glowPaint);

      final pawShadow = Paint()..color = const Color(0x99083A33);
      final pawFill = Paint()..color = const Color(0xFFFFF6D1);

      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(s * 0.5, s * 0.58 + 1.2),
          width: 12.5,
          height: 10.0,
        ),
        pawShadow,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(s * 0.5, s * 0.58),
          width: 12.5,
          height: 10.0,
        ),
        pawFill,
      );
      for (final toe in const [
        Offset(11.5, 13.5),
        Offset(19.0, 10.8),
        Offset(26.5, 13.5),
      ]) {
        canvas.drawCircle(toe.translate(0, 1.2), 2.7, pawShadow);
        canvas.drawCircle(toe, 2.7, pawFill);
      }
    }

    return recorder.endRecording();
  }
}

class _TerracePalette {
  final Color capHighlight;
  final Color capMid;
  final Color capShadow;
  final Color capRim;
  final Color capOutline;
  final Color wallTop;
  final Color wallMid;
  final Color wallBottom;
  final Color wallHighlight;
  final Color wallShadow;
  final Color outline;

  const _TerracePalette({
    required this.capHighlight,
    required this.capMid,
    required this.capShadow,
    required this.capRim,
    required this.capOutline,
    required this.wallTop,
    required this.wallMid,
    required this.wallBottom,
    required this.wallHighlight,
    required this.wallShadow,
    required this.outline,
  });

  static _TerracePalette forBiome(String biome) {
    return switch (biome) {
      'FOREST' || 'RAIN' => const _TerracePalette(
        capHighlight: Color(0xFF8CFF4A),
        capMid: Color(0xFF47C728),
        capShadow: Color(0xFF23861C),
        capRim: Color(0xFFE7FF9E),
        capOutline: Color(0xFF174F15),
        wallTop: Color(0xFFCBD9E3),
        wallMid: Color(0xFF9FB1BE),
        wallBottom: Color(0xFF708495),
        wallHighlight: Color(0xFFF0F6FA),
        wallShadow: Color(0xFF465A69),
        outline: Color(0xFF334350),
      ),
      'ICE' => const _TerracePalette(
        capHighlight: Color(0xFFE4FCFF),
        capMid: Color(0xFF7EE5FB),
        capShadow: Color(0xFF32A5CF),
        capRim: Color(0xFFFFFFFF),
        capOutline: Color(0xFF1A587E),
        wallTop: Color(0xFF80C6DF),
        wallMid: Color(0xFF5198BB),
        wallBottom: Color(0xFF2D678B),
        wallHighlight: Color(0xFFD6F7FF),
        wallShadow: Color(0xFF1E4460),
        outline: Color(0xFF17364F),
      ),
      'VOLCANO' => const _TerracePalette(
        capHighlight: Color(0xFFFF963E),
        capMid: Color(0xFFD94A1E),
        capShadow: Color(0xFF7C1F0C),
        capRim: Color(0xFFFFE092),
        capOutline: Color(0xFF3F0F08),
        wallTop: Color(0xFF564A5C),
        wallMid: Color(0xFF3A3142),
        wallBottom: Color(0xFF221B28),
        wallHighlight: Color(0xFF8F7B94),
        wallShadow: Color(0xFF150E17),
        outline: Color(0xFF120B13),
      ),
      'COSMOS' => const _TerracePalette(
        capHighlight: Color(0xFF9DFDF1),
        capMid: Color(0xFF43C9BF),
        capShadow: Color(0xFF227A84),
        capRim: Color(0xFFE8FFFD),
        capOutline: Color(0xFF184552),
        wallTop: Color(0xFF6B5AB0),
        wallMid: Color(0xFF4A3B86),
        wallBottom: Color(0xFF2F235D),
        wallHighlight: Color(0xFFA799E5),
        wallShadow: Color(0xFF1E1442),
        outline: Color(0xFF1A123B),
      ),
      _ => const _TerracePalette(
        capHighlight: Color(0xFFFFEA8A),
        capMid: Color(0xFFF0AD42),
        capShadow: Color(0xFFC26C25),
        capRim: Color(0xFFFFF8D2),
        capOutline: Color(0xFF613111),
        wallTop: Color(0xFFAF6B45),
        wallMid: Color(0xFF8A4B35),
        wallBottom: Color(0xFF5D3129),
        wallHighlight: Color(0xFFE29D6C),
        wallShadow: Color(0xFF43211D),
        outline: Color(0xFF3C1C17),
      ),
    };
  }
}
