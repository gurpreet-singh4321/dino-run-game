import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flame/components.dart';
import 'package:flame/collisions.dart';
import '../game/dino_game.dart';
import '../game/game_state.dart';
import '../game/hazard_contact.dart';

enum ObstacleType {
  cactusSmall,
  cactusTall,
  rock,
  bird,
  bush,
  pillar,
  ceilingPipe,
  pipePair,
  lavaPit,
}

class Obstacle extends PositionComponent
    with CollisionCallbacks, HasGameReference<DinoGame>, HazardContact {
  @override
  HazardMaterial impactMaterial = HazardMaterial.stone;
  @override
  bool get impactReady => isEntranceComplete;
  ui.Picture? _themedArt;
  String _epoch = 'DESERT';
  final ObstacleType type;
  final double speed; // kept for reference but we use live speed
  bool passed = false;
  bool nearMissTriggered = false;

  double age = 0;

  // Per-instance randomization seed
  late final int _seed;
  late final double _wobblePhase;
  late final double _wobbleSpeed;

  // Bird specifics
  int _birdFrame = 0;
  double _birdTimer = 0;
  bool _lockedHeight = false;

  // PipePair gap boundaries & dynamic oscillation
  double gapTopY = 0;
  double gapBottomY = 0;
  double liveGapTopY = 0;
  double liveGapBottomY = 0;
  double _pipeOscillationPhase = 0;
  RectangleHitbox? _topPipeHitbox;
  RectangleHitbox? _bottomPipeHitbox;

  // Falling pillar fields (dropping from sky!)
  bool isFallingFromSky = false;
  double targetGroundY = 0;
  double fallVelocityY = 0;
  bool hasLanded = false;

  // Spawn entrance animation & hitbox gating
  double entranceTimer = 0.0;
  static const double entranceDuration = 0.20;
  bool _hitboxesActivated = false;

  bool get isEntranceComplete {
    if (type == ObstacleType.pillar && isFallingFromSky) {
      return hasLanded;
    }
    return entranceTimer >= entranceDuration;
  }

  Obstacle({required this.type, required this.speed}) {
    final rng = math.Random();
    _seed = rng.nextInt(99999);
    _wobblePhase = rng.nextDouble() * math.pi * 2;
    _wobbleSpeed = 1.5 + rng.nextDouble() * 2.0;

    switch (type) {
      case ObstacleType.cactusSmall:
        // Variable short cactus (48 - 85px high)
        size = Vector2(40 + rng.nextDouble() * 16, 48 + rng.nextDouble() * 37);
        break;
      case ObstacleType.cactusTall:
        // Variable tall cactus (105 - 170px high)
        size = Vector2(50 + rng.nextDouble() * 18, 105 + rng.nextDouble() * 65);
        break;
      case ObstacleType.rock:
        // Variable rocks (45 - 125px high)
        final isBigRock = rng.nextBool();
        if (isBigRock) {
          size = Vector2(
            95 + rng.nextDouble() * 35,
            80 + rng.nextDouble() * 45,
          );
        } else {
          size = Vector2(
            65 + rng.nextDouble() * 25,
            45 + rng.nextDouble() * 20,
          );
        }
        break;
      case ObstacleType.bush:
        // Variable bush (45 - 75px high)
        size = Vector2(70 + rng.nextDouble() * 25, 45 + rng.nextDouble() * 30);
        break;
      case ObstacleType.bird:
        size = Vector2(64, 48);
        break;
      case ObstacleType.pillar:
        // Variable stone column (85 - 165px high)
        size = Vector2(55 + rng.nextDouble() * 14, 85 + rng.nextDouble() * 80);
        break;
      case ObstacleType.ceilingPipe:
        size = Vector2(60 + rng.nextDouble() * 10, 150 + rng.nextDouble() * 50);
        break;
      case ObstacleType.pipePair:
        size = Vector2(65, 300);
        break;
      case ObstacleType.lavaPit:
        // 1 or 2 vents clustered (matching reference image)
        final isDoubleVent = rng.nextDouble() < 0.45;
        final w = isDoubleVent
            ? (88.0 + rng.nextDouble() * 16.0)
            : (52.0 + rng.nextDouble() * 10.0);
        final h = 65.0 + rng.nextDouble() * 35.0; // 65-100px eruption height
        size = Vector2(w, h);
        break;
    }
  }

  @override
  Future<void> onLoad() async {
    if (type == ObstacleType.pipePair) {
      liveGapTopY = gapTopY > 0 ? gapTopY : 90;
      liveGapBottomY = gapBottomY > 0 ? gapBottomY : 265;

      // Forgiving inset padding on pipe hitboxes for fair, smooth jump clearance!
      _topPipeHitbox = RectangleHitbox(
        position: Vector2(8, 0),
        size: Vector2(
          math.max(10.0, size.x - 16),
          math.max(10.0, liveGapTopY - 10),
        ),
      );
      _bottomPipeHitbox = RectangleHitbox(
        position: Vector2(8, liveGapBottomY + 10),
        size: Vector2(
          math.max(10.0, size.x - 16),
          math.max(10.0, size.y - liveGapBottomY - 10),
        ),
      );
      add(_topPipeHitbox!);
      add(_bottomPipeHitbox!);
    } else if (type == ObstacleType.lavaPit) {
      // Inset hitbox for fair and clean jump clearance over volcanic eruption
      add(
        RectangleHitbox(
          position: Vector2(size.x * 0.12, size.y * 0.15),
          size: Vector2(size.x * 0.76, size.y * 0.85),
        ),
      );
    } else {
      add(RectangleHitbox(size: size * 0.85, position: size * 0.075));
    }

    // Initially deactivate hitboxes until entrance animation completes (Layer 1 gating)
    for (final child in children) {
      if (child is ShapeHitbox) {
        child.collisionType = CollisionType.inactive;
      }
    }

    final biome = game.biomeManager.effectiveBiome.name;
    _epoch = biome;
    impactMaterial = switch (type) {
      ObstacleType.cactusSmall ||
      ObstacleType.cactusTall => HazardMaterial.plant,
      ObstacleType.bush => switch (biome) {
        'FOREST' || 'RAIN' => HazardMaterial.wood,
        'ICE' => HazardMaterial.ice,
        'COSMOS' => HazardMaterial.crystal,
        'VOLCANO' => HazardMaterial.stone,
        _ => HazardMaterial.plant,
      },
      ObstacleType.bird => HazardMaterial.feathers,
      ObstacleType.ceilingPipe || ObstacleType.pipePair => switch (biome) {
        'FOREST' || 'RAIN' => HazardMaterial.wood,
        'ICE' => HazardMaterial.ice,
        'COSMOS' => HazardMaterial.crystal,
        _ => HazardMaterial.stone,
      },
      ObstacleType.lavaPit => HazardMaterial.fire,
      _ => switch (biome) {
        'ICE' => HazardMaterial.ice,
        'COSMOS' => HazardMaterial.crystal,
        'FOREST' || 'RAIN' =>
          type == ObstacleType.pillar
              ? HazardMaterial.wood
              : HazardMaterial.stone,
        _ => HazardMaterial.stone,
      },
    };
    if ([
      ObstacleType.rock,
      ObstacleType.bush,
      ObstacleType.pillar,
    ].contains(type)) {
      final recorder = ui.PictureRecorder();
      _paintEpochObstacle(Canvas(recorder), biome);
      _themedArt = recorder.endRecording();
    }
    priority = 5;
  }

  @override
  void update(double dt) {
    // dt comes from the authoritative simulation clock.
    super.update(dt);

    entranceTimer += dt;
    if (!_hitboxesActivated && isEntranceComplete) {
      _hitboxesActivated = true;
      for (final child in children) {
        if (child is ShapeHitbox) {
          child.collisionType = CollisionType.active;
        }
      }
    }

    if (game.state == GameState.playing || game.state == GameState.spaceMode) {
      // Use LIVE speed from speedManager so obstacles match the ground
      final liveSpeed = game.speedManager.currentSpeed;
      final moveSpeed = type == ObstacleType.bird
          ? liveSpeed * 1.15
          : liveSpeed;
      position.x -= moveSpeed * dt;
      age += dt;

      // Sky Falling Pillar Physics (slamming down from sky!)
      if (isFallingFromSky && !hasLanded) {
        fallVelocityY += 1800 * dt;
        position.y += fallVelocityY * dt;

        if (position.y >= targetGroundY) {
          position.y = targetGroundY;
          hasLanded = true;
          fallVelocityY = 0;
          game.particlePool.emitJumpDust(
            position + Vector2(size.x / 2, size.y),
          );
        }
      }

      // Pipe pair dynamic vertical oscillation (moving top & bottom pipes smoothly together!)
      if (type == ObstacleType.pipePair && gapBottomY > gapTopY) {
        _pipeOscillationPhase += dt * 2.2;
        final gapHeight = gapBottomY - gapTopY;
        final offset =
            math.sin(_pipeOscillationPhase + _wobblePhase) *
            20.0; // Gentle 20px wave

        liveGapTopY = (gapTopY + offset).clamp(20.0, size.y - gapHeight - 20.0);
        liveGapBottomY = liveGapTopY + gapHeight;

        // Update child hitboxes live with forgiving inset padding
        if (_topPipeHitbox != null && _bottomPipeHitbox != null) {
          _topPipeHitbox!.position = Vector2(8, 0);
          _topPipeHitbox!.size = Vector2(
            math.max(10.0, size.x - 16),
            math.max(10.0, liveGapTopY - 10),
          );
          _bottomPipeHitbox!.position = Vector2(8, liveGapBottomY + 10);
          _bottomPipeHitbox!.size = Vector2(
            math.max(10.0, size.x - 16),
            math.max(10.0, size.y - liveGapBottomY - 10),
          );
        }
      }
    }

    if (type == ObstacleType.bird) {
      _birdTimer += dt;
      if (_birdTimer >= 0.15) {
        _birdTimer -= 0.15;
        _birdFrame = (_birdFrame + 1) % 2;
      }

      final playerX = game.player.position.x;
      final distToPlayer = position.x - playerX;

      if (distToPlayer > 400) {
        position.y += math.sin(position.x * 0.05) * 0.5;
      } else if (distToPlayer > 150 && !_lockedHeight) {
        final playerY = game.player.position.y;
        final diff = playerY - position.y;
        position.y += diff * 2.5 * dt;
      } else if (distToPlayer <= 150 && !_lockedHeight) {
        _lockedHeight = true;
      }
    }

    if (position.x + size.x < -20) {
      removeFromParent();
    }

    _checkNearMiss();
  }

  void _checkNearMiss() {
    if (passed || nearMissTriggered) return;
    final player = game.player;
    final dx = (position.x + size.x / 2 - player.position.x - player.size.x / 2)
        .abs();
    final dy = (position.y + size.y / 2 - player.position.y - player.size.y / 2)
        .abs();

    // Adjusted near miss distance for bigger dino (80x96)
    if (dx < 60 && dy < 70) {
      final myRect = toRect();
      final playerRect = player.toRect();
      if (!myRect.overlaps(playerRect)) {
        nearMissTriggered = true;
        game.combo++;
        game.comboTimer = 1.6;
        game.score += game.combo * 12;
        game.comboDisplay.show(game.combo);

        game.triggerNearMissSlowMo();
        game.particlePool.emitSpeedLines();

        if (game.biomeManager.effectiveBiome.name == 'DESERT') {
          game.particlePool.emitDesertNearMiss(position + size / 2);
        } else {
          game.particlePool.emitNearMiss(position + size / 2);
        }
      }
    }
  }

  @override
  void render(Canvas canvas) {
    if (type == ObstacleType.ceilingPipe || type == ObstacleType.pipePair) {
      _renderEpochPassage(canvas);
      return;
    }
    if (_themedArt != null) {
      if (isFallingFromSky && !hasLanded) {
        final landing = targetGroundY - position.y + size.y;
        canvas.drawOval(
          Rect.fromLTWH(-4, landing - 4, size.x + 8, 8),
          Paint()..color = const Color(0x664D342D),
        );
        canvas.drawLine(
          Offset(size.x / 2, size.y),
          Offset(size.x / 2, landing - 8),
          Paint()
            ..color = const Color(0x88FFD367)
            ..strokeWidth = 2,
        );
        canvas.drawPicture(_themedArt!);
      } else {
        _renderGroundObstacle(canvas, (_) => canvas.drawPicture(_themedArt!));
      }
      return;
    }
    switch (type) {
      case ObstacleType.cactusSmall:
        _renderCactus(canvas, size.x.toDouble(), size.y.toDouble(), false);
        break;
      case ObstacleType.cactusTall:
        _renderCactus(canvas, size.x.toDouble(), size.y.toDouble(), true);
        break;
      case ObstacleType.rock:
        _renderRock(canvas);
        break;
      case ObstacleType.bush:
        _renderBush(canvas);
        break;
      case ObstacleType.bird:
        _renderBird(canvas);
        break;
      case ObstacleType.pillar:
        _renderPillar(canvas);
        break;
      case ObstacleType.ceilingPipe:
        _renderCeilingPipe(canvas);
        break;
      case ObstacleType.pipePair:
        _renderPipePair(canvas);
        break;
      case ObstacleType.lavaPit:
        _renderLavaPit(canvas);
        break;
    }
  }

  @override
  void onRemove() {
    _themedArt?.dispose();
    _themedArt = null;
    super.onRemove();
  }

  void _paintEpochObstacle(Canvas canvas, String biome) {
    final w = size.x, h = size.y;
    final forest = biome == 'FOREST' || biome == 'RAIN';
    final ice = biome == 'ICE';
    final lava = biome == 'VOLCANO';
    final desert = biome == 'DESERT';
    final base = desert
        ? const Color(0xFFC57B45)
        : forest
        ? const Color(0xFF774E38)
        : ice
        ? const Color(0xFF5FBAD7)
        : lava
        ? const Color(0xFF3E3446)
        : const Color(0xFF5D4EA0);
    final light = desert
        ? const Color(0xFFFFDF9B)
        : forest
        ? const Color(0xFFB5865A)
        : ice
        ? const Color(0xFFE7FCFF)
        : lava
        ? const Color(0xFF936A77)
        : const Color(0xFFC4A7F2);
    final outline = desert
        ? const Color(0xFF6B3F26)
        : forest
        ? const Color(0xFF3D2A20)
        : ice
        ? const Color(0xFF2D709E)
        : lava
        ? const Color(0xFF1F161D)
        : const Color(0xFF2C234A);

    // Grounded contact ambient shadow directly under the obstacle base (inside [0, h] for Condition 3 clip safety).
    final aoRect = Rect.fromLTWH(w * .02, h - 9, w * .98, 9);
    canvas.drawOval(
      aoRect,
      Paint()
        ..shader = RadialGradient(
          colors: const [
            Color(0x6E070B12),
            Color(0x36070B12),
            Color(0x00070B12),
          ],
          stops: const [0.0, 0.6, 1.0],
        ).createShader(aoRect),
    );
    canvas.drawOval(
      Rect.fromLTWH(w * .10, h - 4.5, w * .82, 4.5),
      Paint()..color = const Color(0x6606090F),
    );

    if (forest && type == ObstacleType.bush) {
      // Sculpted hollow mossy timber log with concentric heartwood, shelf fungi & hanging vines.
      final rect = Rect.fromLTRB(w * .02, h * .07, w * .98, h - 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(h * .32)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [light, base, outline],
            stops: const [0, .48, 1],
          ).createShader(rect),
      );
      // Warm end-grain cut face with concentric growth rings + dark hollow cavity.
      final end = Rect.fromLTWH(w * .68, h * .11, w * .28, h * .82);
      canvas.drawOval(
        end,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.2, -.2),
            colors: const [Color(0xFFF3CF93), Color(0xFFCC9757)],
          ).createShader(end),
      );
      for (var i = 0; i < 3; i++) {
        canvas.drawOval(
          end.deflate(3.5 + i * 3.5),
          Paint()
            ..color = base.withValues(alpha: .72)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
      canvas.drawOval(
        end.deflate(end.width * .28),
        Paint()..color = outline,
      );
      // Curved bark ridges + knot + sunlit highlight.
      for (var i = 0; i < 4; i++) {
        canvas.drawPath(
          Path()
            ..moveTo(w * .07, h * (.22 + i * .18))
            ..quadraticBezierTo(w * .38, h * (.13 + i * .18), w * .68, h * (.25 + i * .18)),
          Paint()
            ..color = outline.withValues(alpha: .78)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round,
        );
      }
      // Small golden bracket fungi growing on trunk side.
      for (final f in [(w * .26, h * .58, 9.0), (w * .44, h * .46, 7.0)]) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(f.$1, f.$2), width: f.$3 * 1.6, height: f.$3 * .7),
          Paint()..color = const Color(0xFFFFD885),
        );
      }
    } else if (forest && type != ObstacleType.rock) {
      // Sculpted ancient gnarled woodland totem trunk with flared roots & vine band.
      final trunk = Path()
        ..moveTo(w * .14, h * .08)
        ..lineTo(w * .86, h * .08)
        ..quadraticBezierTo(w * .82, h * .55, w * .95, h - 1)
        ..lineTo(w * .05, h - 1)
        ..quadraticBezierTo(w * .18, h * .55, w * .14, h * .08)
        ..close();
      canvas.drawPath(
        trunk,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [light, base, outline],
            stops: const [0, .48, 1],
          ).createShader(Rect.fromLTWH(0, 0, w, h)),
      );
      for (var i = 0; i < 5; i++) {
        final x = w * (.22 + i * .13);
        canvas.drawPath(
          Path()
            ..moveTo(x, h * .20)
            ..quadraticBezierTo(x + (i.isEven ? 3 : -3), h * .56, x + w * .02, h * .92),
          Paint()
            ..color = outline.withValues(alpha: .65)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.9
            ..strokeCap = StrokeCap.round,
        );
      }
      // Beveled wood crown ring & lush hanging moss collar.
      canvas.drawOval(Rect.fromLTWH(w * .09, h * .02, w * .82, h * .18), Paint()..color = light);
      canvas.drawOval(
        Rect.fromLTWH(w * .24, h * .06, w * .52, h * .09),
        Paint()..color = base..style = PaintingStyle.stroke..strokeWidth = 1.8,
      );
      canvas.drawPath(
        Path()
          ..moveTo(w * .16, h * .34)
          ..quadraticBezierTo(w * .52, h * .46, w * .84, h * .38),
        Paint()
          ..color = biome == 'RAIN' ? const Color(0xFF42A88B) : const Color(0xFF69B54E)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..strokeCap = StrokeCap.round,
      );
    } else {
      final path = Path()
        ..moveTo(w * .06, h)
        ..lineTo(w * .02, h * .57)
        ..lineTo(w * .23, h * .16)
        ..lineTo(w * .48, 0)
        ..lineTo(w * .76, h * .12)
        ..lineTo(w * .98, h * .55)
        ..lineTo(w * .94, h)
        ..close();
      if (desert) {
        // Multi-lobed organic desert canyon sandstone formation (no uniform dome arch).
        path.reset();
        path.moveTo(w * .03, h);
        path.cubicTo(w * .02, h * .62, w * .12, h * .28, w * .34, h * .12);
        path.quadraticBezierTo(w * .49, 0, w * .64, h * .14);
        path.quadraticBezierTo(w * .79, h * .10, w * .90, h * .34);
        path.quadraticBezierTo(w * .99, h * .62, w * .96, h);
        path.close();
      } else if (ice && type == ObstacleType.rock) {
        path.reset();
        path.moveTo(w * .04, h);
        path.lineTo(w * .10, h * .44);
        path.lineTo(w * .34, h * .06);
        path.lineTo(w * .62, h * .18);
        path.lineTo(w * .78, h * .09);
        path.lineTo(w * .96, h * .52);
        path.lineTo(w * .96, h);
        path.close();
      } else if (biome == 'RAIN' && type == ObstacleType.rock) {
        path.reset();
        path.moveTo(w * .03, h);
        path.quadraticBezierTo(w * .02, h * .28, w * .28, h * .07);
        path.quadraticBezierTo(w * .65, h * .01, w * .91, h * .16);
        path.quadraticBezierTo(w * 1.0, h * .55, w * .97, h);
        path.close();
      } else if (biome == 'COSMOS' && type == ObstacleType.pillar) {
        path.reset();
        path.moveTo(w * .08, h);
        path.lineTo(w * .14, h * .10);
        path.lineTo(w * .34, h * .02);
        path.lineTo(w * .80, h * .04);
        path.lineTo(w * .92, h);
        path.close();
      }

      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            colors: [light, base, outline],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, .52, 1],
          ).createShader(Rect.fromLTWH(0, 0, w, h)),
      );

      // Clipped biome surface strata, shaded planes, fossils & glowing fissures.
      canvas.save();
      canvas.clipPath(path);
      if (desert) {
        // Upper sunlit cap crescent + layered red-ochre canyon sandstone terraces.
        canvas.drawPath(
          Path()
            ..moveTo(w * .14, h * .34)
            ..quadraticBezierTo(w * .45, h * .02, w * .84, h * .24)
            ..quadraticBezierTo(w * .48, h * .14, w * .14, h * .34)
            ..close(),
          Paint()..color = const Color(0x52FFF2C8),
        );
        for (final b in [(h * .30, .20), (h * .52, .26), (h * .74, .34)]) {
          canvas.drawPath(
            Path()
              ..moveTo(0, b.$1)
              ..quadraticBezierTo(w * .42, b.$1 - 6, w, b.$1 + 4)
              ..lineTo(w, b.$1 + 12)
              ..quadraticBezierTo(w * .42, b.$1 + 4, 0, b.$1 + 11)
              ..close(),
            Paint()..color = outline.withValues(alpha: b.$2),
          );
        }
        // Subtle sunlit right-shoulder secondary boulder shelf.
        canvas.drawOval(
          Rect.fromLTWH(w * .56, h * .40, w * .44, h * .52),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [base, outline],
            ).createShader(Rect.fromLTWH(w * .56, h * .40, w * .44, h * .52)),
        );
        // Subtle grounded base ambient darkening so boulder anchors onto the track.
        canvas.drawRect(
          Rect.fromLTWH(0, h * .82, w, h * .18),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [const Color(0x00000000), outline.withValues(alpha: .42)],
            ).createShader(Rect.fromLTWH(0, h * .82, w, h * .18)),
        );
      } else if (ice) {
        // Internal translucent crystal refraction planes.
        canvas.drawPath(
          Path()
            ..moveTo(w * .36, h * .06)
            ..lineTo(w * .66, h * .38)
            ..lineTo(w * .46, h * .98)
            ..lineTo(w * .98, h * .98)
            ..lineTo(w * .98, 0)
            ..close(),
          Paint()..color = const Color(0x380E4266),
        );
      } else {
        // Right-side chiseled rock shadow plane.
        canvas.drawPath(
          Path()
            ..moveTo(w * .48, 0)
            ..lineTo(w * .42, h * .55)
            ..lineTo(w * .96, h)
            ..lineTo(w, 0)
            ..close(),
          Paint()..color = outline.withValues(alpha: .36),
        );
      }

      if (!desert) {
        canvas.drawPath(
          Path()
            ..moveTo(w * .48, 3)
            ..lineTo(w * .40, h * .52)
            ..lineTo(w * .14, h * .88),
          Paint()
            ..color = light.withValues(alpha: .42)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = ice ? 2.2 : 1.5,
        );
      }

      if (lava) {
        final lavaCrack = Path()
          ..moveTo(w * .63, h * .14)
          ..lineTo(w * .50, h * .39)
          ..lineTo(w * .65, h * .53)
          ..lineTo(w * .46, h * .88);
        canvas.drawPath(
          lavaCrack,
          Paint()
            ..color = const Color(0x99FF5722)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 6,
        );
        canvas.drawPath(
          lavaCrack,
          Paint()
            ..color = const Color(0xFFFFE57F)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2.2,
        );
      }
      if (!forest && !ice && !lava && !desert) {
        // Glowing etched Cosmic monolith glyph & cyan crystals.
        canvas.drawCircle(
          Offset(w * .50, h * .44),
          w * .14,
          Paint()
            ..color = const Color(0xFF7AF6EA)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
        canvas.drawCircle(
          Offset(w * .50, h * .44),
          w * .05,
          Paint()..color = const Color(0xFFFFD8FF),
        );
        for (var i = 0; i < 3; i++) {
          final x = w * (.25 + i * .25), y = h * (.24 + i * .19);
          canvas.drawPath(
            Path()
              ..moveTo(x, y - 6)
              ..lineTo(x + 4, y)
              ..lineTo(x, y + 6)
              ..lineTo(x - 4, y)
              ..close(),
            Paint()..color = const Color(0xFF82F2E5),
          );
        }
      }
      canvas.restore();

      canvas.drawPath(
        path,
        Paint()
          ..color = outline.withValues(alpha: desert ? .42 : .72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = desert ? 1.4 : 1.6,
      );
    }

    // Crisp granular rock/sand flecks anchored via deterministic seed.
    final grain = math.Random(_seed);
    for (var i = 0; i < 24; i++) {
      canvas.drawOval(
        Rect.fromLTWH(
          w * (.18 + grain.nextDouble() * .64),
          h * (.25 + grain.nextDouble() * .65),
          1.2 + grain.nextDouble() * 2.6,
          1.2,
        ),
        Paint()..color = light.withValues(alpha: .32),
      );
    }

    if (desert) {
      // Subtle weathered ammonite fossil relief etched organically into rock face.
      final fossil = Path();
      for (var i = 0; i < 28; i++) {
        final t = i / 27 * math.pi * 3.2;
        final r = w * .018 + i / 27 * w * .115;
        final point = Offset(w * .42 + math.cos(t) * r, h * .54 + math.sin(t) * r);
        if (i == 0) {
          fossil.moveTo(point.dx, point.dy);
        } else {
          fossil.lineTo(point.dx, point.dy);
        }
      }
      canvas.drawPath(
        fossil,
        Paint()
          ..color = outline.withValues(alpha: .42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawPath(
        fossil.shift(const Offset(-0.7, -0.7)),
        Paint()
          ..color = light.withValues(alpha: .55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }

    if (biome == 'COSMOS' && type != ObstacleType.pillar) {
      for (var i = 0; i < 3; i++) {
        final x = w * (.08 + i * .29), top = h * (.10 + (i % 2) * .16);
        final shard = Path()
          ..moveTo(x, h * .96)
          ..lineTo(x, top + h * .16)
          ..lineTo(x + w * .12, top)
          ..lineTo(x + w * .24, top + h * .14)
          ..lineTo(x + w * .24, h * .96)
          ..close();
        canvas.drawPath(
          shard,
          Paint()
            ..shader = LinearGradient(
              colors: [const Color(0xFFBCFFF8), light, base],
            ).createShader(Rect.fromLTWH(x, top, w * .24, h)),
        );
        canvas.drawLine(
          Offset(x + w * .12, top),
          Offset(x + w * .12, h * .9),
          Paint()..color = const Color(0x99FFFFFF)..strokeWidth = 1.4,
        );
      }
    }

    if (forest) {
      // Plush layered emerald foliage / rainforest fern puffs crowning the trunk/log.
      final leafLight = biome == 'RAIN' ? const Color(0xFF49BD9F) : const Color(0xFF72BA52);
      final leafDark = biome == 'RAIN' ? const Color(0xFF216B62) : const Color(0xFF397029);
      for (var i = 0; i < 5; i++) {
        final rect = Rect.fromLTWH(w * (.06 + i * .16), h * (.06 + (i % 2) * .06), w * .26, h * .14);
        canvas.drawOval(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [leafLight, leafDark],
            ).createShader(rect),
        );
      }
    }

    if (ice) {
      canvas.drawPath(
        Path()
          ..moveTo(w * .23, h * .16)
          ..lineTo(w * .48, 0)
          ..lineTo(w * .76, h * .12)
          ..quadraticBezierTo(w * .66, h * .24, w * .52, h * .16)
          ..quadraticBezierTo(w * .36, h * .26, w * .23, h * .16)
          ..close(),
        Paint()..color = const Color(0xFFF5FEFF),
      );
    }
  }

  void _renderGroundShadow(
    Canvas canvas,
    double w,
    double h, [
    double shadowAlphaMultiplier = 1.0,
  ]) {
    final alpha = (0.25 * shadowAlphaMultiplier).clamp(0.0, 0.35);
    if (alpha <= 0.01) return;
    // +4px horizontal offset to match top-left rim lighting casting shadow to bottom-right
    final shadowRect = Rect.fromCenter(
      center: Offset(w * 0.5 + 4.0, h - 2.0),
      width: w * 0.9,
      height: 7.0,
    );
    final shadowShader = RadialGradient(
      colors: [
        Color(0xFF000000).withValues(alpha: alpha),
        Color(0xFF000000).withValues(alpha: alpha * 0.5),
        Colors.transparent,
      ],
      stops: const [0.0, 0.65, 1.0],
    ).createShader(shadowRect);
    canvas.drawOval(shadowRect, Paint()..shader = shadowShader);
  }

  void _renderGroundObstacle(
    Canvas canvas,
    void Function(double shadowMult) renderBody,
  ) {
    final easeProgress = (entranceTimer / entranceDuration).clamp(0.0, 1.0);
    final isEntrance = entranceTimer < entranceDuration;

    if (isEntrance) {
      final curvedProgress = Curves.easeOutCubic.transform(easeProgress);
      final offsetY = (1.0 - curvedProgress) * 20.0;

      canvas.save();
      // Clip at ground line (local y = size.y)
      // Both obstacle and shadow are translated together and clipped at size.y (Condition 3)
      canvas.clipRect(Rect.fromLTRB(-60, -200, size.x + 60, size.y));
      canvas.translate(0, offsetY);
      renderBody(curvedProgress);
      canvas.restore();
    } else {
      renderBody(1.0);
    }
  }

  void _renderBirdGroundShadow(
    Canvas canvas,
    double w,
    double h,
    double easeProgress,
  ) {
    try {
      final groundYLocal = game.ground.groundY - position.y;
      if (groundYLocal > h) {
        final altitude = (groundYLocal - h).clamp(20.0, 300.0);
        final shadowScale = (1.0 + altitude * 0.002).clamp(1.0, 1.6);
        final shadowAlpha = (0.22 * (1.0 - (altitude / 450.0)) * easeProgress)
            .clamp(0.05, 0.22);
        final shadowRect = Rect.fromCenter(
          center: Offset(w * 0.5 + 4.0, groundYLocal - 2.0),
          width: w * 0.85 * shadowScale,
          height: 6.0 * shadowScale,
        );
        final shadowShader = RadialGradient(
          colors: [
            Color(0xFF000000).withValues(alpha: shadowAlpha),
            Color(0xFF000000).withValues(alpha: shadowAlpha * 0.4),
            Colors.transparent,
          ],
          stops: const [0.0, 0.6, 1.0],
        ).createShader(shadowRect);
        canvas.drawOval(shadowRect, Paint()..shader = shadowShader);
      }
    } catch (_) {
      // Fallback
    }
  }

  void _renderCactus(Canvas canvas, double w, double h, bool tall) {
    if (age >= 2.0) {
      final recorder = ui.PictureRecorder();
      _paintCactusBody(Canvas(recorder), w, h, tall, 1.0);
      _themedArt = recorder.endRecording();
      _renderGroundObstacle(canvas, (_) => canvas.drawPicture(_themedArt!));
      return;
    }
    _renderGroundObstacle(canvas, (shadowMult) {
      _paintCactusBody(canvas, w, h, tall, shadowMult);
    });
  }

  void _paintCactusBody(
    Canvas canvas,
    double w,
    double h,
    bool tall,
    double shadowMult,
  ) {
    final rng = math.Random(_seed);

    // Ground shadow (+4px offset, radial gradient)
    _renderGroundShadow(canvas, w, h, shadowMult);

    final trunkWidth = w * 0.44;
    final trunkRect = Rect.fromLTWH((w - trunkWidth) / 2, 0, trunkWidth, h);
    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [
          Color(0xFF8BE07C),
          Color(0xFF429B47),
          Color(0xFF1F5D25),
          Color(0xFF133B17),
        ],
        stops: [0.0, 0.36, 0.78, 1.0],
      ).createShader(trunkRect);

    void drawBloom(Offset center, double r) {
      final petal = Paint()..color = const Color(0xFFFF5C93);
      final inner = Paint()..color = const Color(0xFFFFD54F);
      for (var k = 0; k < 5; k++) {
        final a = k * (math.pi * 2 / 5) - math.pi / 2;
        canvas.drawCircle(
          center + Offset(math.cos(a) * r * .58, math.sin(a) * r * .58),
          r * .56,
          petal,
        );
      }
      canvas.drawCircle(center, r * .46, inner);
    }

    // Curved sculpted saguaro arms rendered first behind trunk highlight.
    final double branchScale = (age / 2.0).clamp(0.05, 1.0);
    final branchCount = tall ? (2 + rng.nextInt(2)) : (1 + rng.nextInt(2));
    for (int i = 0; i < branchCount; i++) {
      final isRight = (i % 2 == 0);
      final yPos = h * (0.24 + i * 0.26);
      final branchLen = w * (0.30 + rng.nextDouble() * 0.24) * branchScale;
      final upLen = h * (0.18 + rng.nextDouble() * 0.14) * branchScale;
      final dir = isRight ? 1.0 : -1.0;
      final armStart = Offset(w * 0.5 + dir * trunkWidth * 0.34, yPos);
      final armElbow = Offset(
        w * 0.5 + dir * (trunkWidth * 0.34 + branchLen),
        yPos,
      );
      final armTip = Offset(armElbow.dx, yPos - upLen);

      final armStroke = Paint()
        ..shader = paint.shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        Path()
          ..moveTo(armStart.dx, armStart.dy)
          ..quadraticBezierTo(armElbow.dx, armElbow.dy, armTip.dx, armTip.dy),
        armStroke,
      );
      drawBloom(armTip.translate(0, -4.5), 4.0);
    }

    // Main sculpted central trunk + sunlit rim + organic rib flutes.
    canvas.drawRRect(
      RRect.fromRectAndRadius(trunkRect, Radius.circular(trunkWidth * 0.48)),
      paint,
    );
    final ribPaint = Paint()
      ..color = const Color(0xFFA5F090).withValues(alpha: 0.65)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.41, h * 0.06),
      Offset(w * 0.41, h * 0.94),
      ribPaint,
    );
    canvas.drawLine(
      Offset(w * 0.57, h * 0.06),
      Offset(w * 0.57, h * 0.94),
      Paint()
        ..color = const Color(0xFF14421A).withValues(alpha: .5)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    // Grouped radial spine needle tufts along left & right rib ridges.
    final spinePaint = Paint()
      ..color = const Color(0xFFF3F9D2)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (double sy = h * 0.15; sy < h * 0.88; sy += 15) {
      final leftX = (w - trunkWidth) / 2;
      final rightX = (w + trunkWidth) / 2;
      canvas.drawLine(
        Offset(leftX, sy),
        Offset(leftX - 4.0, sy - 2.2),
        spinePaint,
      );
      canvas.drawLine(
        Offset(leftX, sy),
        Offset(leftX - 4.2, sy + 1.8),
        spinePaint,
      );
      canvas.drawLine(
        Offset(rightX, sy),
        Offset(rightX + 4.0, sy - 2.2),
        spinePaint,
      );
      canvas.drawLine(
        Offset(rightX, sy),
        Offset(rightX + 4.2, sy + 1.8),
        spinePaint,
      );
    }

    drawBloom(Offset(w / 2, 1.5), 5.6);
  }

  void _renderRock(Canvas canvas) {
    _renderGroundObstacle(canvas, (shadowMult) {
      final rng = math.Random(_seed);

      // 1. Soft Ground Contact AO Shadow (+4px offset, radial gradient, Condition 3)
      _renderGroundShadow(canvas, size.x, size.y, shadowMult);

      // Dynamic wobble
      final wobble = math.sin(age * _wobbleSpeed + _wobblePhase) * 1.5;

      canvas.save();
      canvas.translate(size.x / 2, size.y);
      canvas.rotate(wobble * math.pi / 180);
      canvas.translate(-size.x / 2, -size.y);

      // Chunky irregular rock vertices
      final pts = <Offset>[];
      final vertexCount = 8 + rng.nextInt(3);
      for (int i = 0; i < vertexCount; i++) {
        final angle = (i / vertexCount) * math.pi * 2 - math.pi / 2;
        final radiusX = size.x * 0.45 * (0.75 + rng.nextDouble() * 0.25);
        final radiusY = size.y * 0.45 * (0.75 + rng.nextDouble() * 0.25);
        pts.add(
          Offset(
            size.x / 2 + math.cos(angle) * radiusX,
            size.y / 2 + math.sin(angle) * radiusY,
          ),
        );
      }

      // Normalize vertices so rock sits flush on ground [0, size.x] & [0, size.y]
      final maxY = pts.fold(0.0, (maxVal, p) => math.max(maxVal, p.dy));
      final minY = pts.fold(size.y, (minVal, p) => math.min(minVal, p.dy));
      final heightRange = (maxY - minY) > 0 ? (maxY - minY) : 1.0;

      final maxX = pts.fold(0.0, (maxVal, p) => math.max(maxVal, p.dx));
      final minX = pts.fold(size.x, (minVal, p) => math.min(minVal, p.dx));
      final widthRange = (maxX - minX) > 0 ? (maxX - minX) : 1.0;

      final adjustedPts = pts.map((p) {
        final normX = (p.dx - minX) / widthRange;
        final normY = (p.dy - minY) / heightRange;
        return Offset(normX * size.x, normY * size.y);
      }).toList();

      final path = Path();
      path.moveTo(adjustedPts[0].dx, adjustedPts[0].dy);
      for (int i = 1; i < adjustedPts.length; i++) {
        path.lineTo(adjustedPts[i].dx, adjustedPts[i].dy);
      }
      path.close();

      // 2. Base Rock Body Gradient (3D Shading)
      final rockGradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const [
          Color(0xFF8D6E63), // Lit top-left facet
          Color(0xFF5D4037), // Mid rock body
          Color(0xFF3E2723), // Shadowed bottom-right
        ],
        stops: const [0.0, 0.5, 1.0],
      );
      canvas.drawPath(
        path,
        Paint()
          ..shader = rockGradient.createShader(
            Rect.fromLTWH(0, 0, size.x, size.y),
          ),
      );

      // 3. 3D Facet Shading Lines (Chiseled Rock Planes)
      final centerPt = Offset(size.x * 0.45, size.y * 0.45);
      final shadowFacetPaint = Paint()
        ..color = const Color(0xFF261815).withValues(alpha: 0.45)
        ..style = PaintingStyle.fill;

      // Draw shaded facet triangles
      for (int i = 0; i < adjustedPts.length; i++) {
        final p1 = adjustedPts[i];
        final p2 = adjustedPts[(i + 1) % adjustedPts.length];
        if (p1.dx > size.x * 0.4 || p1.dy > size.y * 0.5) {
          final facetPath = Path()
            ..moveTo(centerPt.dx, centerPt.dy)
            ..lineTo(p1.dx, p1.dy)
            ..lineTo(p2.dx, p2.dy)
            ..close();
          canvas.drawPath(facetPath, shadowFacetPaint);
        }
      }

      // 4. Branching Fissures & Deep Cracks with Specular Edges
      final crackDarkPaint = Paint()
        ..color = const Color(0xFF1B0000)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke;
      final crackLitPaint = Paint()
        ..color = const Color(0xFFD7CCC8).withValues(alpha: 0.7)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;

      for (int i = 0; i < 3; i++) {
        final cx = size.x * (0.25 + (i * 0.25));
        final cy = size.y * (0.25 + rng.nextDouble() * 0.5);
        final cx2 = cx + (rng.nextDouble() - 0.5) * size.x * 0.35;
        final cy2 = cy + rng.nextDouble() * size.y * 0.35;

        canvas.drawLine(
          Offset(cx + 1, cy + 1),
          Offset(cx2 + 1, cy2 + 1),
          crackLitPaint,
        );
        canvas.drawLine(Offset(cx, cy), Offset(cx2, cy2), crackDarkPaint);
      }

      // 5. Mineral Ore Gold & Quartz Micro-speckles
      final orePaint = Paint()..color = const Color(0xFFFFD54F);
      for (int k = 0; k < 4; k++) {
        final ox = size.x * (0.2 + rng.nextDouble() * 0.6);
        final oy = size.y * (0.2 + rng.nextDouble() * 0.6);
        canvas.drawCircle(
          Offset(ox, oy),
          1.2 + rng.nextDouble() * 1.0,
          orePaint,
        );
      }

      // 6. Sunlight Specular Edge Outline (Top-Left Edge Highlight)
      final highlightStroke = Paint()
        ..color = const Color(0xFFE0D7D3).withValues(alpha: 0.8)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      final hlPath = Path();
      hlPath.moveTo(adjustedPts[0].dx, adjustedPts[0].dy);
      for (int i = 1; i < adjustedPts.length / 2; i++) {
        hlPath.lineTo(adjustedPts[i].dx, adjustedPts[i].dy);
      }
      canvas.drawPath(hlPath, highlightStroke);

      canvas.restore();
    });
  }

  void _renderBush(Canvas canvas) {
    _renderGroundObstacle(canvas, (shadowMult) {
      final rng = math.Random(_seed);

      // Soft ground contact shadow (+4px offset, radial gradient, Condition 3)
      _renderGroundShadow(canvas, size.x, size.y, shadowMult);

      final sway = math.sin(age * 2.5 + _wobblePhase) * 2.0;

      canvas.save();
      canvas.translate(size.x / 2, size.y);
      canvas.rotate(sway * math.pi / 180);
      canvas.translate(-size.x / 2, -size.y);

      // Low-lying dark base shadow foliage
      final basePaint = Paint()..color = const Color(0xFF1B5E20);
      canvas.drawCircle(
        Offset(size.x * 0.22, size.y * 0.65),
        size.x * 0.28,
        basePaint,
      );
      canvas.drawCircle(
        Offset(size.x * 0.78, size.y * 0.65),
        size.x * 0.28,
        basePaint,
      );
      canvas.drawCircle(
        Offset(size.x * 0.5, size.y * 0.45),
        size.x * 0.36,
        basePaint,
      );

      // Fluffy round main green bush foliage
      final mainPaint = Paint()..color = const Color(0xFF2E7D32);
      canvas.drawCircle(
        Offset(size.x * 0.25, size.y * 0.6),
        size.x * 0.25,
        mainPaint,
      );
      canvas.drawCircle(
        Offset(size.x * 0.75, size.y * 0.6),
        size.x * 0.25,
        mainPaint,
      );
      canvas.drawCircle(
        Offset(size.x * 0.5, size.y * 0.4),
        size.x * 0.33,
        mainPaint,
      );

      // Top bright leaf highlights
      final highlightPaint = Paint()..color = const Color(0xFF66BB6A);
      canvas.drawCircle(
        Offset(size.x * 0.35, size.y * 0.38),
        size.x * 0.18,
        highlightPaint,
      );
      canvas.drawCircle(
        Offset(size.x * 0.65, size.y * 0.38),
        size.x * 0.18,
        highlightPaint,
      );
      canvas.drawCircle(
        Offset(size.x * 0.5, size.y * 0.28),
        size.x * 0.2,
        highlightPaint,
      );

      // Little round berries/flowers
      final flowerPaint = Paint()
        ..color = (rng.nextBool())
            ? const Color(0xFFE91E63)
            : const Color(0xFFFFCA28);
      for (int i = 0; i < 5; i++) {
        final fx = size.x * (0.2 + (i * 0.15));
        final fy = size.y * (0.35 + (i % 2) * 0.2);
        canvas.drawCircle(Offset(fx, fy), 2.5, flowerPaint);
      }

      canvas.restore();
    });
  }

  void _renderBird(Canvas canvas) {
    final w = size.x;
    final h = size.y;

    final easeProgress = (entranceTimer / entranceDuration).clamp(0.0, 1.0);
    final isEntrance = entranceTimer < entranceDuration;

    // 1. Ground Shadow (projected to terrain below)
    _renderBirdGroundShadow(canvas, w, h, easeProgress);

    canvas.save();

    // 2. Render-only swoop offset: returns to exactly 0 when entrance completes (Condition 1)
    if (isEntrance) {
      final curvedProgress = Curves.easeOutQuad.transform(easeProgress);
      final swoopY = math.sin((1.0 - curvedProgress) * math.pi) * 15.0;
      final swoopX = (1.0 - curvedProgress) * 20.0;
      canvas.translate(swoopX, swoopY);
    }

    // Smooth continuous 60fps wing flap physics
    final flapPhase = math.sin(age * 18.0);
    final wingFlexY = flapPhase * (h * 0.48);
    final wingTipFlexY = flapPhase * (h * 0.65);

    // 1. Far Back Wing (Darker depth layer)
    final backWingPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [const Color(0xFF381452), const Color(0xFF1E0A2E)],
      ).createShader(Rect.fromLTWH(w * 0.4, -h * 0.8, w * 0.6, h * 2.2));

    final backWingPath = Path()
      ..moveTo(w * 0.52, h * 0.45)
      ..cubicTo(
        w * 0.60,
        h * 0.45 - wingFlexY * 0.8,
        w * 0.76,
        h * 0.40 - wingTipFlexY * 0.8,
        w * 0.90,
        h * 0.35 - wingTipFlexY * 0.8,
      )
      ..quadraticBezierTo(
        w * 0.82,
        h * 0.50 - wingFlexY * 0.4,
        w * 0.74,
        h * 0.54,
      )
      ..quadraticBezierTo(
        w * 0.66,
        h * 0.52 - wingFlexY * 0.2,
        w * 0.58,
        h * 0.58,
      )
      ..close();
    canvas.drawPath(backWingPath, backWingPaint);

    // 2. Main Cute Bat Body & Belly
    final bodyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF512DA8), Color(0xFF311B92), Color(0xFF1A0A3A)],
      ).createShader(Rect.fromLTWH(w * 0.15, h * 0.25, w * 0.65, h * 0.65));

    // Torso & Hind body
    final bodyPath = Path()
      ..moveTo(w * 0.32, h * 0.38)
      ..cubicTo(w * 0.58, h * 0.30, w * 0.75, h * 0.42, w * 0.72, h * 0.64)
      ..cubicTo(w * 0.70, h * 0.82, w * 0.48, h * 0.86, w * 0.32, h * 0.72)
      ..cubicTo(w * 0.24, h * 0.65, w * 0.22, h * 0.45, w * 0.32, h * 0.38)
      ..close();
    canvas.drawPath(bodyPath, bodyPaint);

    // Soft Violet/Lilac Belly Patch
    final bellyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF9575CD), Color(0xFF7E57C2)],
      ).createShader(Rect.fromLTWH(w * 0.35, h * 0.48, w * 0.28, h * 0.28));
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.46, h * 0.60),
        width: w * 0.24,
        height: h * 0.22,
      ),
      bellyPaint,
    );

    // Tiny tucked feet talons
    final footPaint = Paint()..color = const Color(0xFFD1C4E9);
    canvas.drawCircle(Offset(w * 0.56, h * 0.74), 2.2, footPaint);
    canvas.drawCircle(Offset(w * 0.64, h * 0.72), 2.2, footPaint);

    // 3. Bat Head, Pointy Ears & Expressive Cute Face
    final headCenter = Offset(w * 0.28, h * 0.48);
    canvas.drawCircle(headCenter, w * 0.16, bodyPaint);

    // Left & Right Pointy Bat Ears
    final earPaint = Paint()..color = const Color(0xFF311B92);
    final earInnerPaint = Paint()
      ..color = const Color(0xFFFF80AB).withValues(alpha: 0.85);

    // Front ear (facing viewer)
    final ear1 = Path()
      ..moveTo(w * 0.22, h * 0.36)
      ..lineTo(w * 0.18, h * 0.14)
      ..lineTo(w * 0.32, h * 0.32)
      ..close();
    canvas.drawPath(ear1, earPaint);

    final ear1Inner = Path()
      ..moveTo(w * 0.23, h * 0.34)
      ..lineTo(w * 0.20, h * 0.18)
      ..lineTo(w * 0.30, h * 0.32)
      ..close();
    canvas.drawPath(ear1Inner, earInnerPaint);

    // Back ear
    final ear2 = Path()
      ..moveTo(w * 0.34, h * 0.34)
      ..lineTo(w * 0.36, h * 0.16)
      ..lineTo(w * 0.44, h * 0.36)
      ..close();
    canvas.drawPath(ear2, earPaint);

    // Cute Snub Nose & Mouth
    final nosePaint = Paint()..color = const Color(0xFFFF80AB);
    canvas.drawCircle(Offset(w * 0.18, h * 0.50), 2.0, nosePaint);

    // Tiny Cute Vampire Fangs
    final fangPaint = Paint()..color = Colors.white;
    final fangPath = Path()
      ..moveTo(w * 0.17, h * 0.54)
      ..lineTo(w * 0.19, h * 0.60)
      ..lineTo(w * 0.21, h * 0.54)
      ..close();
    canvas.drawPath(fangPath, fangPaint);

    // Big Glowing Amber Eyes with Specular Sparkle Glint
    final eyeOuter = Paint()..color = const Color(0xFFFFD54F);
    final eyePupil = Paint()..color = const Color(0xFF1A0A3A);
    final eyeGlint = Paint()..color = Colors.white;

    // Left eye (closer, bigger)
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.22, h * 0.44),
        width: 7.0,
        height: 8.5,
      ),
      eyeOuter,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.21, h * 0.44),
        width: 4.5,
        height: 6.0,
      ),
      eyePupil,
    );
    canvas.drawCircle(Offset(w * 0.20, h * 0.42), 1.5, eyeGlint);
    canvas.drawCircle(Offset(w * 0.23, h * 0.46), 0.7, eyeGlint);

    // Soft Blush Cheek
    canvas.drawCircle(
      Offset(w * 0.26, h * 0.54),
      3.0,
      Paint()..color = const Color(0xFFFF4081).withValues(alpha: 0.45),
    );

    // 4. Foreground Scalloped Leather Wing (Articulated with smooth Béziers)
    final foreWingPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFBA68C8),
          const Color(0xFF7B1FA2),
          const Color(0xFF4A148C),
        ],
      ).createShader(Rect.fromLTWH(w * 0.35, -h * 0.8, w * 0.65, h * 2.2));

    final wingOrigin = Offset(w * 0.44, h * 0.46);
    final wingElbow = Offset(w * 0.56, h * 0.40 + wingFlexY);
    final wingTip = Offset(w * 0.86, h * 0.30 + wingTipFlexY);

    final foreWingPath = Path()
      ..moveTo(wingOrigin.dx, wingOrigin.dy)
      ..quadraticBezierTo(
        wingElbow.dx,
        wingElbow.dy,
        wingTip.dx,
        wingTip.dy,
      ) // Top wing bone
      ..quadraticBezierTo(
        w * 0.76,
        h * 0.48 + wingFlexY * 0.6,
        w * 0.68,
        h * 0.64 + wingFlexY * 0.4,
      ) // Scallop 1
      ..quadraticBezierTo(
        w * 0.60,
        h * 0.56 + wingFlexY * 0.3,
        w * 0.52,
        h * 0.66,
      ) // Scallop 2
      ..quadraticBezierTo(
        w * 0.48,
        h * 0.58,
        wingOrigin.dx,
        wingOrigin.dy,
      ) // Scallop 3
      ..close();
    canvas.drawPath(foreWingPath, foreWingPaint);

    // Wing Bone Finger Struts & Highlights
    final wingBonePaint = Paint()
      ..color = const Color(0xFFE1BEE7).withValues(alpha: 0.85)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Main forearm bone
    canvas.drawLine(wingOrigin, wingElbow, wingBonePaint);
    canvas.drawLine(wingElbow, wingTip, wingBonePaint);

    // Thumb claw
    canvas.drawLine(
      wingElbow,
      Offset(wingElbow.dx - 2, wingElbow.dy - 3),
      wingBonePaint,
    );

    // Webbing rib struts
    final ribPaint = Paint()
      ..color = const Color(0xFFCE93D8).withValues(alpha: 0.60)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      wingElbow,
      Offset(w * 0.68, h * 0.64 + wingFlexY * 0.4),
      ribPaint,
    );
    canvas.drawLine(wingOrigin, Offset(w * 0.52, h * 0.66), ribPaint);

    // Tiny magical night trail sparkles behind bat
    final trailSparkle = Paint()
      ..color = const Color(0xFFE1BEE7).withValues(alpha: 0.7);
    final t1 = (age * 6.0) % 1.0;
    canvas.drawCircle(
      Offset(w * 0.88 + t1 * 12.0, h * 0.36 + math.sin(age * 8.0) * 4.0),
      1.2 * (1.0 - t1),
      trailSparkle,
    );

    canvas.restore();
  }

  void _renderPillar(Canvas canvas) {
    final w = size.x;
    final h = size.y;

    if (isFallingFromSky) {
      // 1. Soft Ground Shadow projected to landing target
      final distanceToGround = (targetGroundY - position.y).clamp(0.0, 500.0);
      final proximity = 1.0 - (distanceToGround / 500.0).clamp(0.0, 1.0);
      final localGroundY = h + distanceToGround;
      final shadowRect = Rect.fromCenter(
        center: Offset(w * 0.5 + 4.0, localGroundY - 2.0),
        width: w * (0.6 + 0.4 * proximity),
        height: 7.0,
      );
      final shadowShader = RadialGradient(
        colors: [
          Color(0xFF000000).withValues(alpha: 0.25 * proximity),
          Color(0xFF000000).withValues(alpha: 0.12 * proximity),
          Colors.transparent,
        ],
        stops: const [0.0, 0.65, 1.0],
      ).createShader(shadowRect);
      canvas.drawOval(shadowRect, Paint()..shader = shadowShader);

      _renderPillarBody(canvas, w, h);
    } else {
      _renderGroundObstacle(canvas, (shadowMult) {
        _renderGroundShadow(canvas, w, h, shadowMult);
        _renderPillarBody(canvas, w, h);
      });
    }
  }

  void _renderPillarBody(Canvas canvas, double w, double h) {
    // 2. Base Pillar Shaft (Stone / Pipe Column)
    final shaftWidth = w * 0.72;
    final shaftLeft = (w - shaftWidth) / 2;
    final shaftRect = Rect.fromLTWH(shaftLeft, 14, shaftWidth, h - 26);

    final shaftGradient = const LinearGradient(
      colors: [
        Color(0xFFB0BEC5), // Lit left face
        Color(0xFF78909C), // Mid shaft body
        Color(0xFF455A64), // Shadowed right face
      ],
      stops: [0.0, 0.45, 1.0],
    );
    canvas.drawRect(
      shaftRect,
      Paint()..shader = shaftGradient.createShader(shaftRect),
    );

    // 3. Fluted Vertical Grooves / Pipe Lines
    final groovePaint = Paint()
      ..color = const Color(0xFF37474F).withValues(alpha: 0.5)
      ..strokeWidth = 2.0;
    final grooveHlPaint = Paint()
      ..color = const Color(0xFFECEFF1).withValues(alpha: 0.6)
      ..strokeWidth = 1.2;

    for (double gx = shaftLeft + 8; gx < shaftLeft + shaftWidth - 6; gx += 12) {
      canvas.drawLine(Offset(gx, 15), Offset(gx, h - 13), groovePaint);
      canvas.drawLine(
        Offset(gx + 1.5, 15),
        Offset(gx + 1.5, h - 13),
        grooveHlPaint,
      );
    }

    // 4. Capital Top Cap & Base Trim (Classic Column / Pipe Lip)
    final capRect = Rect.fromLTWH(0, 0, w, 16);
    final capGradient = const LinearGradient(
      colors: [Color(0xFFCFD8DC), Color(0xFF90A4AE), Color(0xFF37474F)],
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(capRect, const Radius.circular(3)),
      Paint()..shader = capGradient.createShader(capRect),
    );

    final baseRect = Rect.fromLTWH(0, h - 16, w, 16);
    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect, const Radius.circular(3)),
      Paint()..shader = capGradient.createShader(baseRect),
    );

    // Capital & Base Trim Highlights
    final capHlPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = 1.8;
    canvas.drawLine(Offset(2, 2), Offset(w - 2, 2), capHlPaint);
    canvas.drawLine(Offset(2, h - 14), Offset(w - 2, h - 14), capHlPaint);
  }

  void _renderEpochPassage(Canvas canvas) {
    final colors = switch (_epoch) {
      'RAIN' => [
        const Color(0xFF98B99A),
        const Color(0xFF567465),
        const Color(0xFF334A43),
      ],
      'FOREST' => [
        const Color(0xFFC99864),
        const Color(0xFF865739),
        const Color(0xFF4D362A),
      ],
      'ICE' => [
        const Color(0xFFF1FCFF),
        const Color(0xFF8DDCEC),
        const Color(0xFF427EAA),
      ],
      'VOLCANO' => [
        const Color(0xFF8F7586),
        const Color(0xFF4D4057),
        const Color(0xFF292637),
      ],
      'COSMOS' => [
        const Color(0xFFDAC2FF),
        const Color(0xFF9572C4),
        const Color(0xFF514477),
      ],
      _ => [
        const Color(0xFFFFDE9D),
        const Color(0xFFCB945D),
        const Color(0xFF805134),
      ],
    };
    void section(double top, double bottom, bool hanging) {
      if (bottom - top < 2) return;
      final w = size.x, h = bottom - top;
      canvas.save();
      canvas.translate(0, top);
      final rect = Rect.fromLTWH(6, 0, w - 12, h);
      final body = Path()
        ..moveTo(8, 0)
        ..lineTo(w - 8, 0)
        ..lineTo(w - 5, h * .36)
        ..lineTo(w - 9, h * .68)
        ..lineTo(w - 5, h)
        ..lineTo(5, h)
        ..lineTo(9, h * .64)
        ..lineTo(5, h * .3)
        ..close();
      canvas.drawPath(
        body,
        Paint()..shader = LinearGradient(colors: colors).createShader(rect),
      );
      canvas.drawPath(
        body,
        Paint()
          ..color = colors.last
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final lipY = hanging ? h - 18 : 0.0;
      final capRect = Rect.fromLTWH(0, lipY, w, 18);
      canvas.drawRRect(
        RRect.fromRectAndRadius(capRect, const Radius.circular(6)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [colors[0], colors[1], colors[2]],
          ).createShader(capRect),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(capRect, const Radius.circular(6)),
        Paint()..color = colors.last..style = PaintingStyle.stroke..strokeWidth = 1.6,
      );
      canvas.drawLine(
        Offset(5, lipY + 3.5),
        Offset(w - 5, lipY + 3.5),
        Paint()
          ..color = colors.first.withValues(alpha: .85)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.2,
      );
      if (type == ObstacleType.pipePair) {
        final glowEdgeY = hanging ? h : 0.0;
        final glowRect = Rect.fromLTWH(2, hanging ? h : -12, w - 4, 12);
        canvas.drawRect(
          glowRect,
          Paint()
            ..shader = LinearGradient(
              begin: hanging ? Alignment.topCenter : Alignment.bottomCenter,
              end: hanging ? Alignment.bottomCenter : Alignment.topCenter,
              colors: [colors.first.withValues(alpha: .36), Colors.transparent],
            ).createShader(glowRect),
        );
        canvas.drawLine(
          Offset(4, glowEdgeY),
          Offset(w - 4, glowEdgeY),
          Paint()..color = colors.first.withValues(alpha: .72)..strokeWidth = 1.6,
        );
      }
      for (var y = 28.0; y < h - 22; y += 34) {
        if (_epoch == 'FOREST' || _epoch == 'RAIN') {
          canvas.drawOval(
            Rect.fromLTWH(w * .3, y, w * .3, 12),
            Paint()
              ..color = colors.last
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
          canvas.drawLine(
            Offset(12, y - 18),
            Offset(15, y + 18),
            Paint()
              ..color = colors.last
              ..strokeWidth = 2,
          );
          if (_epoch == 'RAIN') {
            canvas.drawOval(
              Rect.fromLTWH(w * .65, y, 12, 8),
              Paint()..color = const Color(0xFF7AA754),
            );
          }
        } else if (_epoch == 'ICE' || _epoch == 'COSMOS') {
          final shard = Path()
            ..moveTo(w * .5, y - 10)
            ..lineTo(w * .7, y + 1)
            ..lineTo(w * .5, y + 14)
            ..lineTo(w * .3, y + 1)
            ..close();
          canvas.drawPath(
            shard,
            Paint()..color = colors.first.withValues(alpha: .75),
          );
        } else {
          final crack = Path()
            ..moveTo(10, y)
            ..lineTo(w * .55, y + 5)
            ..lineTo(w * .45, y + 16)
            ..lineTo(w - 10, y + 20);
          canvas.drawPath(
            crack,
            Paint()
              ..color = _epoch == 'VOLCANO'
                  ? const Color(0xFFFFA65C)
                  : colors.last
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
          if (_epoch == 'DESERT') {
            canvas.drawCircle(
              Offset(w * .5, y + 8),
              5,
              Paint()
                ..color = colors.first
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5,
            );
          }
        }
      }
      if (_epoch == 'ICE') {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(2, lipY, w - 4, 5),
            const Radius.circular(3),
          ),
          Paint()..color = colors.first,
        );
      }
      canvas.restore();
    }

    if (type == ObstacleType.ceilingPipe) {
      section(0, size.y, true);
    } else {
      section(0, liveGapTopY > 0 ? liveGapTopY : gapTopY, true);
      section(liveGapBottomY > 0 ? liveGapBottomY : gapBottomY, size.y, false);
    }
  }

  void _renderCeilingPipe(Canvas canvas) {
    final w = size.x;
    final h = size.y;

    final easeProgress = (entranceTimer / entranceDuration).clamp(0.0, 1.0);
    final isEntrance = entranceTimer < entranceDuration;

    canvas.save();
    if (isEntrance) {
      final curvedProgress = Curves.easeOutCubic.transform(easeProgress);
      final offsetY = -(1.0 - curvedProgress) * 30.0;
      canvas.clipRect(Rect.fromLTWH(-30, 0, w + 60, h + 50));
      canvas.translate(0, offsetY);
    }

    // 1. Pipe Shaft (Top to Bottom)
    final shaftWidth = w * 0.76;
    final shaftLeft = (w - shaftWidth) / 2;
    final shaftRect = Rect.fromLTWH(shaftLeft, 0, shaftWidth, h - 18);

    final shaftGradient = const LinearGradient(
      colors: [
        Color(0xFF4CAF50), // Bright green pipe highlight
        Color(0xFF2E7D32), // Deep green pipe body
        Color(0xFF1B5E20), // Dark green pipe shadow
      ],
      stops: [0.0, 0.5, 1.0],
    );
    canvas.drawRect(
      shaftRect,
      Paint()..shader = shaftGradient.createShader(shaftRect),
    );

    // 2. Vertical Pipe Shine Line
    final shinePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..strokeWidth = 3.0;
    canvas.drawLine(
      Offset(shaftLeft + 6, 0),
      Offset(shaftLeft + 6, h - 18),
      shinePaint,
    );

    // 3. Hanging Pipe Rim Cap at Bottom Lip
    final capRect = Rect.fromLTWH(0, h - 22, w, 22);
    final capGradient = const LinearGradient(
      colors: [Color(0xFF66BB6A), Color(0xFF388E3C), Color(0xFF1B5E20)],
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(capRect, const Radius.circular(4)),
      Paint()..shader = capGradient.createShader(capRect),
    );

    // Cap Highlights & Rim Border
    final capBorderPaint = Paint()
      ..color = const Color(0xFF0D5314)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(capRect, const Radius.circular(4)),
      capBorderPaint,
    );

    final capHlPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..strokeWidth = 2.0;
    canvas.drawLine(Offset(4, h - 20), Offset(w - 4, h - 20), capHlPaint);

    canvas.restore();
  }

  void _renderPipePair(Canvas canvas) {
    final w = size.x;
    final h = size.y;
    final shaftWidth = w * 0.76;
    final shaftLeft = (w - shaftWidth) / 2;

    final gTop = liveGapTopY > 0 ? liveGapTopY : gapTopY;
    final gBottom = liveGapBottomY > 0 ? liveGapBottomY : gapBottomY;

    final easeProgress = (entranceTimer / entranceDuration).clamp(0.0, 1.0);
    final isEntrance = entranceTimer < entranceDuration;
    final curvedProgress = Curves.easeOutCubic.transform(easeProgress);
    final topOffsetY = isEntrance ? -(1.0 - curvedProgress) * 30.0 : 0.0;
    final bottomOffsetY = isEntrance ? (1.0 - curvedProgress) * 30.0 : 0.0;

    final shaftGradient = const LinearGradient(
      colors: [
        Color(0xFF4CAF50), // Bright green pipe highlight
        Color(0xFF2E7D32), // Deep green pipe body
        Color(0xFF1B5E20), // Dark green pipe shadow
      ],
      stops: [0.0, 0.5, 1.0],
    );

    final capGradient = const LinearGradient(
      colors: [Color(0xFF66BB6A), Color(0xFF388E3C), Color(0xFF1B5E20)],
    );

    final capBorderPaint = Paint()
      ..color = const Color(0xFF0D5314)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    final capHlPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..strokeWidth = 2.0;

    final shinePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..strokeWidth = 3.0;

    // --- 1. TOP PIPE (Hanging down from top of screen y=0 to gTop) ---
    if (gTop > 15) {
      canvas.save();
      if (isEntrance) {
        canvas.translate(0, topOffsetY);
      }
      final topShaftRect = Rect.fromLTWH(
        shaftLeft,
        0,
        shaftWidth,
        math.max(0.0, gTop - 18),
      );
      canvas.drawRect(
        topShaftRect,
        Paint()..shader = shaftGradient.createShader(topShaftRect),
      );
      canvas.drawLine(
        Offset(shaftLeft + 6, 0),
        Offset(shaftLeft + 6, math.max(0.0, gTop - 18)),
        shinePaint,
      );

      // Top pipe bottom rim cap
      final topCapRect = Rect.fromLTWH(0, gTop - 22, w, 22);
      canvas.drawRRect(
        RRect.fromRectAndRadius(topCapRect, const Radius.circular(4)),
        Paint()..shader = capGradient.createShader(topCapRect),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(topCapRect, const Radius.circular(4)),
        capBorderPaint,
      );
      canvas.drawLine(
        Offset(4, gTop - 20),
        Offset(w - 4, gTop - 20),
        capHlPaint,
      );

      // Pipe Gap Rim Glow (Item 5: bright edge stroke + subtle glow into safe gap)
      final topGlowRect = Rect.fromLTWH(0, gTop, w, 14);
      final topGlowShader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF00E5FF).withValues(alpha: 0.45),
          Colors.transparent,
        ],
      ).createShader(topGlowRect);
      canvas.drawRect(topGlowRect, Paint()..shader = topGlowShader);

      final rimHighlightPaint = Paint()
        ..color = const Color(0xFF80DEEA)
        ..strokeWidth = 2.0;
      canvas.drawLine(Offset(0, gTop), Offset(w, gTop), rimHighlightPaint);

      canvas.restore();
    }

    // --- 2. BOTTOM PIPE (Rising up from ground y=h to gBottom) ---
    if (gBottom < h - 15) {
      canvas.save();
      if (isEntrance) {
        // Clip at ground line (size.y = h) so pipe and shadow rise together (Condition 3)
        canvas.clipRect(Rect.fromLTRB(-30, -50, w + 30, h));
        canvas.translate(0, bottomOffsetY);
      }

      // Bottom pipe top rim cap
      final bottomCapRect = Rect.fromLTWH(0, gBottom, w, 22);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bottomCapRect, const Radius.circular(4)),
        Paint()..shader = capGradient.createShader(bottomCapRect),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bottomCapRect, const Radius.circular(4)),
        capBorderPaint,
      );
      canvas.drawLine(
        Offset(4, gBottom + 2),
        Offset(w - 4, gBottom + 2),
        capHlPaint,
      );

      final bottomShaftRect = Rect.fromLTWH(
        shaftLeft,
        gBottom + 22,
        shaftWidth,
        math.max(0.0, h - (gBottom + 22)),
      );
      canvas.drawRect(
        bottomShaftRect,
        Paint()..shader = shaftGradient.createShader(bottomShaftRect),
      );
      canvas.drawLine(
        Offset(shaftLeft + 6, gBottom + 22),
        Offset(shaftLeft + 6, h),
        shinePaint,
      );

      // Pipe Gap Rim Glow (Item 5: bright edge stroke + subtle glow into safe gap)
      final bottomGlowRect = Rect.fromLTWH(0, gBottom - 14, w, 14);
      final bottomGlowShader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          const Color(0xFF00E5FF).withValues(alpha: 0.45),
          Colors.transparent,
        ],
      ).createShader(bottomGlowRect);
      canvas.drawRect(bottomGlowRect, Paint()..shader = bottomGlowShader);

      final rimHighlightPaint = Paint()
        ..color = const Color(0xFF80DEEA)
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(0, gBottom),
        Offset(w, gBottom),
        rimHighlightPaint,
      );

      // Soft Ground Shadow with +4px offset and shadowMult (Condition 3)
      _renderGroundShadow(canvas, w, h, isEntrance ? curvedProgress : 1.0);

      canvas.restore();
    }
  }

  /// 🌋 Renders fluid, bubbling molten lava with organic splashing magma and basalt rim
  void _renderLavaPit(Canvas canvas) {
    _renderGroundObstacle(canvas, (shadowMult) {
      final w = size.x;
      final h = size.y;

      // 1. Ambient Pulsing Thermal Magma Glow
      final glowPulse = 0.85 + math.sin(age * 4.0) * 0.15;
      final glowRect = Rect.fromCenter(
        center: Offset(w * 0.5, h - 6),
        width: w * 1.6,
        height: 32,
      );
      final glowShader = RadialGradient(
        colors: [
          Color(0x66FF3D00).withValues(alpha: 0.55 * glowPulse),
          Color(0x33FF9100).withValues(alpha: 0.30 * glowPulse),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(glowRect);
      canvas.drawOval(glowRect, Paint()..shader = glowShader);

      // 2. Basalt Crust Pit Reservoir (Dark cooled magma rock rim with rounded organic edges)
      final basaltPath = Path()
        ..moveTo(2, h)
        ..quadraticBezierTo(w * 0.15, h - 12, w * 0.35, h - 9)
        ..quadraticBezierTo(w * 0.5, h - 13, w * 0.65, h - 9)
        ..quadraticBezierTo(w * 0.85, h - 12, w - 2, h)
        ..close();

      final basaltShader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          Color(0xFF2E1C14), // Charred volcanic rock
          Color(0xFF1B0E09),
          Color(0xFF0F0805),
        ],
      ).createShader(Rect.fromLTWH(0, h - 16, w, 16));
      canvas.drawPath(basaltPath, Paint()..shader = basaltShader);

      // Basalt jagged glowing crack lines
      final crackPaint = Paint()
        ..color = const Color(0xFFFF5722).withValues(alpha: 0.80)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(w * 0.16, h - 3),
        Offset(w * 0.28, h - 8),
        crackPaint,
      );
      canvas.drawLine(
        Offset(w * 0.72, h - 4),
        Offset(w * 0.84, h - 8),
        crackPaint,
      );

      // 3. Fluid Liquid Magma Pool Surface (Viscous undulating molten wave)
      final magmaPoolPath = Path()..moveTo(w * 0.10, h);
      for (double x = w * 0.10; x <= w * 0.90; x += 4.0) {
        final normX = (x - w * 0.10) / (w * 0.80);
        final wave = math.sin(age * 5.5 + normX * math.pi * 3) * 1.8;
        final y = h - 5 - math.sin(normX * math.pi) * 3.5 + wave;
        magmaPoolPath.lineTo(x, y);
      }
      magmaPoolPath.lineTo(w * 0.90, h);
      magmaPoolPath.close();

      final magmaShader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          Color(0xFFFFF176), // White-hot molten surface
          Color(0xFFFF9100), // Blazing liquid orange
          Color(0xFFD50000), // Viscous crimson magma
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromLTWH(w * 0.10, h - 14, w * 0.80, 14));
      canvas.drawPath(magmaPoolPath, Paint()..shader = magmaShader);

      // 4. Fluid Magma Bubbles (Organic popping liquid domes)
      for (int b = 0; b < 3; b++) {
        final bubbleProgress = (age * (1.8 + b * 0.6) + b * 0.35) % 1.0;
        final bx = w * (0.26 + b * 0.24);
        final by = h - 6 - (bubbleProgress * 7.0);
        final br = (2.5 + b * 0.8) * math.sin(bubbleProgress * math.pi);
        if (br > 0.5) {
          canvas.drawCircle(
            Offset(bx, by),
            br,
            Paint()..color = const Color(0xFFFF9100),
          );
          canvas.drawCircle(
            Offset(bx, by - br * 0.2),
            br * 0.55,
            Paint()..color = const Color(0xFFFFFDE7),
          );
        }
      }

      // 5. Dynamic Liquid Magma Geyser Splash (Organic fluid splash tendrils)
      final splashHeight = (h * 0.65) + math.sin(age * 6.0) * 5.0;
      final spoutApexX = w * 0.5 + math.sin(age * 3.5) * 3.0;
      final spoutApexY = h - splashHeight;

      final fluidSpoutPath = Path()
        ..moveTo(w * 0.30, h - 5)
        ..cubicTo(
          w * 0.36 + math.sin(age * 7.0) * 3.5,
          h - splashHeight * 0.45,
          spoutApexX - 5 + math.cos(age * 8.0) * 2.5,
          spoutApexY + splashHeight * 0.25,
          spoutApexX,
          spoutApexY,
        )
        ..cubicTo(
          spoutApexX + 5 - math.cos(age * 8.0) * 2.5,
          spoutApexY + splashHeight * 0.25,
          w * 0.64 - math.sin(age * 7.0) * 3.5,
          h - splashHeight * 0.45,
          w * 0.70,
          h - 5,
        )
        ..close();

      final fluidSpoutShader =
          LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Color(0xFFFFF9C4), // White-hot liquid tip
              Color(0xFFFFAB00), // Vibrant amber molten liquid
              Color(0xFFFF3D00), // Blazing red-orange magma
              Color(0xFFB71C1C), // Deep crimson base
            ],
            stops: const [0.0, 0.35, 0.75, 1.0],
          ).createShader(
            Rect.fromLTWH(w * 0.25, spoutApexY, w * 0.5, splashHeight),
          );
      canvas.drawPath(fluidSpoutPath, Paint()..shader = fluidSpoutShader);

      // Inner bright hot fluid stream
      final innerFluidPath = Path()
        ..moveTo(w * 0.40, h - 5)
        ..quadraticBezierTo(
          spoutApexX + math.sin(age * 6.0) * 1.5,
          h - splashHeight * 0.5,
          spoutApexX,
          spoutApexY + 3,
        )
        ..quadraticBezierTo(
          spoutApexX - math.sin(age * 6.0) * 1.5,
          h - splashHeight * 0.5,
          w * 0.60,
          h - 5,
        )
        ..close();
      canvas.drawPath(
        innerFluidPath,
        Paint()
          ..shader =
              LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [
                  Color(0xFFFFFFFF),
                  Color(0xFFFFF59D),
                  Color(0xFFFF9100),
                ],
              ).createShader(
                Rect.fromLTWH(
                  w * 0.38,
                  spoutApexY + 3,
                  w * 0.24,
                  splashHeight - 3,
                ),
              ),
      );

      // 6. Flying Liquid Magma Droplets & Embers (Arching in gravity)
      final sparkYellow = Paint()..color = const Color(0xFFFFF59D);
      final sparkOrange = Paint()..color = const Color(0xFFFF9100);
      final sparkRed = Paint()..color = const Color(0xFFFF3D00);

      for (int p = 0; p < 7; p++) {
        final pProg = ((age * 2.5 + p * 0.16) % 1.0);
        final side = (p % 2 == 0) ? 1.0 : -1.0;
        final px = spoutApexX + side * (p * 3.5 + 7.0) * pProg;
        final py =
            spoutApexY -
            (16.0 * math.sin(pProg * math.pi)) +
            (pProg * pProg * 24.0);
        final pr = (2.2 * (1.0 - pProg)).clamp(0.6, 2.2);
        final pPaint = (p % 3 == 0)
            ? sparkYellow
            : (p % 2 == 0)
            ? sparkOrange
            : sparkRed;
        canvas.drawCircle(Offset(px, py), pr, pPaint);
      }

      // 7. Billowing Ash & Smoke Wisps
      for (int s = 0; s < 3; s++) {
        final sProg = (age * 1.4 + s * 0.35) % 1.0;
        final sx = spoutApexX + math.sin(age * 2.5 + s) * (5.0 + sProg * 12.0);
        final sy = spoutApexY - 6.0 - sProg * 26.0;
        final sr = 4.0 + sProg * 7.0;
        final sAlpha = (1.0 - sProg) * 0.28;
        canvas.drawCircle(
          Offset(sx, sy),
          sr,
          Paint()..color = const Color(0xFF455A64).withValues(alpha: sAlpha),
        );
      }
    });
  }
}
