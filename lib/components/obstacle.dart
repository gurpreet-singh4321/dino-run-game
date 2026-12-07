import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flame/components.dart';
import 'package:flame/collisions.dart';
import '../game/dino_game.dart';
import '../game/game_state.dart';
import '../game/hazard_contact.dart';
import '../managers/audio_manager.dart';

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

enum FrogPhase { approach, firstJump, waitAmbush, ambushReturn, fallingOff }

class Obstacle extends PositionComponent
    with CollisionCallbacks, HasGameReference<DinoGame>, HazardContact {
  @override
  HazardMaterial impactMaterial = HazardMaterial.stone;
  @override
  bool get impactReady => isEntranceComplete;
  ui.Picture? _themedArt;
  String _themedArtEpoch = '';
  ui.Picture? _lavaBaseArt;
  Shader? _frogBodyShader;
  String _frogShaderKey = '';
  Shader? _lavaPoolShader;
  String _lavaPoolShaderKey = '';
  static final Paint _shadowPaint = Paint();
  static final Paint _workFillPaint = Paint();
  static final Paint _workStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;
  static final Path _workPath = Path();
  static final Path _workPath2 = Path();
  String _epoch = 'DESERT';
  final ObstacleType type;
  final double speed; // kept for reference but we use live speed
  bool passed = false;
  bool nearMissTriggered = false;
  bool smashed = false;

  // Frog enemy AI state (used for compact rock hazards in endless gameplay)
  bool enableFrogAi = true;
  FrogPhase _frogPhase = FrogPhase.approach;
  double _frogVy = 0.0;
  double _frogExtraVx = 0.0;
  double _frogAmbushTime = 0.0;
  double _frogRotation = 0.0;
  bool _frogFacingRight = false;
  bool _frogPassedPlayer = false;

  bool get isFrog => type == ObstacleType.rock && size.y <= 78;
  FrogPhase get frogPhase => _frogPhase;
  bool get frogFacingRight => _frogFacingRight;

  // Rolling & jumping fluffy furball AI state (used for ObstacleType.bush)
  bool enableFurballAi = true;
  double _furballRollAngle = 0.0;
  double _furballVy = 0.0;
  double _furballExtraVx = 0.0;
  double _furballHopTimer = 0.16;
  double _furballBounceSquash = 0.0;
  double _lavaParticleTimer = 0.0;

  bool get isFurball => type == ObstacleType.bush;
  double get furballRollAngle => _furballRollAngle;
  double get furballVy => _furballVy;

  bool get isDestructibleBySpin =>
      type == ObstacleType.cactusSmall ||
      type == ObstacleType.cactusTall ||
      type == ObstacleType.rock ||
      type == ObstacleType.bush;

  double age = 0;

  // Per-instance randomization seed
  late final int _seed;
  late final double _wobblePhase;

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
        // Compact circular rolling fluffy hairy furball (54 - 68px diameter)
        final d = 54.0 + rng.nextDouble() * 14.0;
        size = Vector2(d, d);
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
    final isTallBoulder = type == ObstacleType.rock && size.y > 78;
    if (type == ObstacleType.pillar || isTallBoulder) {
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
          // Only Player is active; obstacles stay passive so pairwise obstacle-vs-obstacle
          // and obstacle-vs-coin broadphase checks are skipped completely.
          child.collisionType = CollisionType.passive;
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

      if (isFrog && enableFrogAi && game.state == GameState.playing) {
        _updateFrogAi(dt, liveSpeed);
      }

      if (isFurball && enableFurballAi && game.state == GameState.playing) {
        _updateFurballAi(dt, liveSpeed);
      }

      if (type == ObstacleType.lavaPit &&
          game.state == GameState.playing &&
          position.x > -size.x &&
          position.x < game.size.x + 20) {
        _lavaParticleTimer += dt;
        if (_lavaParticleTimer >= 0.16) {
          _lavaParticleTimer = 0.0;
          game.particlePool.emitGapSplashBurst(
            Vector2(position.x + size.x * 0.5, position.y + size.y - 10),
            'VOLCANO',
            spreadWidth: size.x * 0.45,
            count: 3,
          );
        }
      }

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

    final allowLeftWait = isFrog && enableFrogAi && _frogPassedPlayer &&
        _frogPhase != FrogPhase.fallingOff;
    if (position.y > game.size.y + 85 ||
        (!allowLeftWait && position.x + size.x < -20) ||
        position.x + size.x < -125) {
      removeFromParent();
    }

    _checkNearMiss();
  }

  void _updateFrogAi(double dt, double liveSpeed) {
    final floorTop = game.ground.groundY - size.y;
    final player = game.player;

    // Detect when player leaps above/past this frog
    if (player.position.x + player.size.x * 0.25 >
        position.x + size.x * 0.45) {
      _frogPassedPlayer = true;
    }

    switch (_frogPhase) {
      case FrogPhase.approach:
        position.y = floorTop;
        final distToPlayer = position.x - player.position.x;
        if (isEntranceComplete && distToPlayer <= 210 && distToPlayer > 15) {
          _frogPhase = FrogPhase.firstJump;
          _frogVy = -380.0;
          _frogExtraVx = -95.0;
          AudioManager.playFrogHop();
          game.particlePool.emitJumpDust(
            Vector2(position.x + size.x * 0.5, game.ground.groundY),
          );
        }
        break;

      case FrogPhase.firstJump:
      case FrogPhase.waitAmbush:
        _frogVy += 1250.0 * dt;
        position.x += _frogExtraVx * dt;
        position.y += _frogVy * dt;
        if (position.y >= floorTop) {
          position.y = floorTop;
          _frogVy = 0.0;
          _frogExtraVx = 0.0;
          _frogPhase = FrogPhase.waitAmbush;
        }
        if (_frogPassedPlayer &&
            position.y >= floorTop - 2.0 &&
            position.x > -105) {
          _frogPhase = FrogPhase.ambushReturn;
          _frogFacingRight = true;
          _frogAmbushTime = 0.0;
          _frogVy = -470.0;
          _frogExtraVx = liveSpeed + 260.0;
          AudioManager.playFrogHop();
          game.particlePool.emitJumpDust(
            Vector2(position.x + size.x * 0.5, game.ground.groundY),
          );
        }
        break;

      case FrogPhase.ambushReturn:
        _frogAmbushTime += dt;
        _frogVy += 1250.0 * dt;
        position.x += _frogExtraVx * dt;
        position.y += _frogVy * dt;
        if (_frogAmbushTime > 0.46 ||
            (_frogVy > 85 && position.x > player.position.x + 20)) {
          _frogPhase = FrogPhase.fallingOff;
        }
        break;

      case FrogPhase.fallingOff:
        _frogVy += 1350.0 * dt;
        position.x += _frogExtraVx * 0.55 * dt;
        position.y += _frogVy * dt;
        _frogRotation += 6.2 * dt;
        break;
    }
  }

  void _updateFurballAi(double dt, double liveSpeed) {
    final floorTop = game.ground.groundY - size.y;
    // Continuous counter-clockwise forward roll toward the player
    _furballRollAngle -= (5.6 + liveSpeed * 0.012) * dt;
    _furballExtraVx = -38.0;
    position.x += _furballExtraVx * dt;
    _furballBounceSquash = math.max(0.0, _furballBounceSquash - dt * 5.2);

    if (position.y >= floorTop - 0.5 && _furballVy >= 0) {
      position.y = floorTop;
      _furballVy = 0.0;
      _furballHopTimer -= dt;
      if (_furballHopTimer <= 0 && isEntranceComplete) {
        _furballVy = -275.0 - (_seed % 3) * 24.0;
        _furballHopTimer = 0.34 + (_seed % 4) * 0.08;
        game.particlePool.emitJumpDust(
          Vector2(position.x + size.x * 0.5, game.ground.groundY),
        );
      }
    } else {
      _furballVy += 1080.0 * dt;
      position.y += _furballVy * dt;
      if (position.y >= floorTop) {
        position.y = floorTop;
        _furballVy = 0.0;
        _furballBounceSquash = 1.0;
        game.particlePool.emitJumpDust(
          Vector2(position.x + size.x * 0.5, game.ground.groundY),
        );
      }
    }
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
        AudioManager.playNearMiss();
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
    if (type == ObstacleType.cactusSmall || type == ObstacleType.cactusTall) {
      _renderCactus(
        canvas,
        size.x.toDouble(),
        size.y.toDouble(),
        type == ObstacleType.cactusTall,
      );
      return;
    }
    if (_themedArt != null && type != ObstacleType.bush) {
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
        _renderFrogCreature(canvas);
        break;
      case ObstacleType.bush:
        _renderHornedBeast(canvas);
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
    _lavaBaseArt?.dispose();
    _lavaBaseArt = null;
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
    final cx = w * 0.5 + 4.0;
    final cy = h - 2.0;
    // Zero-shader concentric soft ovals eliminate per-frame RadialGradient allocs.
    _shadowPaint.color = Color.fromRGBO(0, 0, 0, alpha * 0.45);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: w * 0.90, height: 7.0),
      _shadowPaint,
    );
    _shadowPaint.color = Color.fromRGBO(0, 0, 0, alpha * 0.58);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: w * 0.58, height: 4.2),
      _shadowPaint,
    );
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
    final groundYLocal = game.ground.groundY - position.y;
    if (groundYLocal > h) {
      final altitude = (groundYLocal - h).clamp(20.0, 300.0);
      final shadowScale = (1.0 + altitude * 0.002).clamp(1.0, 1.6);
      final shadowAlpha = (0.22 * (1.0 - (altitude / 450.0)) * easeProgress)
          .clamp(0.05, 0.22);
      final cx = w * 0.5 + 4.0;
      final cy = groundYLocal - 2.0;
      final sw = w * 0.85 * shadowScale;
      final sh = 6.0 * shadowScale;
      _shadowPaint.color = Color.fromRGBO(0, 0, 0, shadowAlpha * 0.45);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, cy), width: sw, height: sh),
        _shadowPaint,
      );
      _shadowPaint.color = Color.fromRGBO(0, 0, 0, shadowAlpha * 0.60);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, cy),
          width: sw * 0.62,
          height: sh * 0.62,
        ),
        _shadowPaint,
      );
    }
  }

  void _renderCactus(Canvas canvas, double w, double h, bool tall) {
    if (age >= 2.0 && _themedArt == null) {
      final recorder = ui.PictureRecorder();
      _paintCactusBody(Canvas(recorder), w, h, tall, 1.0);
      _themedArt = recorder.endRecording();
    }
    _renderGroundObstacle(canvas, (shadowMult) {
      if (_themedArt != null && type != ObstacleType.bush) {
        canvas.drawPicture(_themedArt!);
      } else {
        _paintCactusBody(canvas, w, h, tall, shadowMult);
      }
      _renderCactusFace(canvas, w, h);
    });
  }

  /// Dynamic evil-but-cute cactus expression with large live eyes tracking Dino's jump arc.
  void _renderCactusFace(Canvas canvas, double w, double h) {
    final trunkWidth = w * 0.44;
    final eyeY = math.min(h * 0.34, 24.0);
    final eyeDx = math.max(4.6, trunkWidth * 0.22);

    // Track Dino's live center so pupils swivel up when Dino jumps overhead.
    final playerCenter = game.player.position + game.player.size * 0.5;
    final dxWorld = playerCenter.x - (position.x + w * 0.5);
    final dyWorld = playerCenter.y - (position.y + eyeY);
    final dist = math.sqrt(dxWorld * dxWorld + dyWorld * dyWorld);
    final lookX = (dist > 1.0 ? dxWorld / dist : -1.0) * 2.1;
    final lookY = (dist > 1.0 ? dyWorld / dist : 0.0) * 2.8;

    for (final side in [-1.0, 1.0]) {
      final ex = w * 0.5 + side * eyeDx;
      final eyeRect = Rect.fromCenter(
        center: Offset(ex, eyeY),
        width: 8.6,
        height: 10.4,
      );
      _workFillPaint.color = const Color(0xFFFFFFFF);
      canvas.drawOval(eyeRect, _workFillPaint);
      _workStrokePaint
        ..color = const Color(0xFF0A2B0E)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      canvas.drawOval(eyeRect, _workStrokePaint);

      // Glossy pupil tracking Dino + bright catchlight sparkle
      final pupilPos = Offset(ex + lookX, eyeY + lookY);
      _workFillPaint.color = const Color(0xFF141E24);
      canvas.drawCircle(pupilPos, 2.75, _workFillPaint);
      _workFillPaint.color = const Color(0xFFFFFFFF);
      canvas.drawCircle(pupilPos.translate(-0.9, -1.0), 1.05, _workFillPaint);

      // Slanted cute-evil furrowed V-eyebrow
      _workStrokePaint
        ..color = const Color(0xFF0A2B0E)
        ..strokeWidth = 2.1;
      canvas.drawLine(
        Offset(ex + side * 4.8, eyeY - 6.6),
        Offset(ex - side * 4.2, eyeY - 3.6),
        _workStrokePaint,
      );
    }

    // Cheeky evil-cute smirk with one little tooth peeking out
    final mouthY = eyeY + 8.6;
    _workStrokePaint
      ..color = const Color(0xFF0A2B0E)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    _workPath
      ..reset()
      ..moveTo(w * 0.5 - 5.2, mouthY - 0.8)
      ..quadraticBezierTo(w * 0.5, mouthY + 3.2, w * 0.5 + 5.2, mouthY - 1.2);
    canvas.drawPath(_workPath, _workStrokePaint);
    _workFillPaint.color = const Color(0xFFFFFBF0);
    _workPath2
      ..reset()
      ..moveTo(w * 0.5 + 1.8, mouthY + 0.3)
      ..lineTo(w * 0.5 + 3.0, mouthY + 3.0)
      ..lineTo(w * 0.5 + 4.3, mouthY - 0.2)
      ..close();
    canvas.drawPath(_workPath2, _workFillPaint);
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

    // Crisp toy-box comic outline + sunlit cylindrical highlight
    canvas.drawRRect(
      RRect.fromRectAndRadius(trunkRect, Radius.circular(trunkWidth * 0.48)),
      Paint()
        ..color = const Color(0xFF0E3313)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          trunkRect.left + 3.0,
          h * 0.08,
          math.max(3.0, trunkWidth * 0.22),
          h * 0.80,
        ),
        const Radius.circular(3.0),
      ),
      Paint()..color = const Color(0x55E9FFD6),
    );

    drawBloom(Offset(w / 2, 1.5), 5.6);
  }

  /// Multi-species leaping Ambusher Frog (4 distinct species palettes + tucked/mid-air pose).
  void _renderFrogCreature(Canvas canvas) {
    _renderGroundObstacle(canvas, (shadowMult) {
      final w = size.x;
      final h = size.y;
      final floorLocal = game.ground.groundY - position.y;
      if (_frogPhase != FrogPhase.fallingOff && floorLocal >= h - 4) {
        final dist = (floorLocal - h).clamp(0.0, 220.0);
        final shadowScale = (1.0 - dist / 260.0).clamp(0.35, 1.0);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(w * 0.5, floorLocal - 2.0),
            width: w * 0.84 * shadowScale,
            height: 7.0 * shadowScale,
          ),
          Paint()..color = Color.fromRGBO(6, 9, 14, 0.34 * shadowScale),
        );
      }

      final species = _seed % 4;
      final (topC, midC, botC, spotC, bellyC, eyeRingC, rimC) = switch (species) {
        // 0: Electric Poison Dart Frog (Cobalt Sapphire & Gold Spots)
        0 => (
          const Color(0xFF42A5FF),
          const Color(0xFF1760D8),
          const Color(0xFF0A2E7A),
          const Color(0xFFFFE14D),
          const Color(0xFFB3F4FF),
          const Color(0xFFFF6E40),
          const Color(0xFF071E4D),
        ),
        // 1: Vibrant Emerald Leaf Tree-Frog (Bright Lime & Tangerine Toes)
        1 => (
          const Color(0xFF8CFF52),
          const Color(0xFF2DC036),
          const Color(0xFF116B23),
          const Color(0xFFE6FF8C),
          const Color(0xFFFFF5CE),
          const Color(0xFFFF9E22),
          const Color(0xFF0C4217),
        ),
        // 2: Golden Sand / Desert Horned Toad (Warm Amber & Terracotta Warts)
        2 => (
          const Color(0xFFFFCF66),
          const Color(0xFFE07D28),
          const Color(0xFF8C3914),
          const Color(0xFF7D2E0F),
          const Color(0xFFFFF1C9),
          const Color(0xFFFFEB80),
          const Color(0xFF451908),
        ),
        // 3: Crimson Magma / Arctic Frost Species depending on biome
        _ => _epoch == 'ICE' || _epoch == 'COSMOS'
            ? (
                const Color(0xFFAEFAFF),
                const Color(0xFF28B5D9),
                const Color(0xFF105A7A),
                const Color(0xFFFFFFFF),
                const Color(0xFFE5FEFF),
                const Color(0xFFFFD866),
                const Color(0xFF0A3247),
              )
            : (
                const Color(0xFFFF7A59),
                const Color(0xFFD92E2E),
                const Color(0xFF701018),
                const Color(0xFF2A1418),
                const Color(0xFFFFD27D),
                const Color(0xFFFFDF4D),
                const Color(0xFF3B080C),
              ),
      };

      final isAir = _frogVy.abs() > 15.0 ||
          _frogPhase == FrogPhase.firstJump ||
          _frogPhase == FrogPhase.ambushReturn ||
          _frogPhase == FrogPhase.fallingOff;
      final throatPulse = isAir
          ? 0.0
          : (0.5 + 0.5 * math.sin(age * 9.0 + _wobblePhase)) * 3.5;

      canvas.save();
      canvas.translate(w * 0.5, h * 0.55);
      if (_frogFacingRight) canvas.scale(-1.0, 1.0);
      if (_frogRotation != 0) canvas.rotate(_frogRotation);
      canvas.translate(-w * 0.5, -h * 0.55);

      if (isAir) {
        // Bent muscular amphibian thigh + kicking webbed foot trailing behind
        _workPath
          ..reset()
          ..moveTo(w * 0.58, h * 0.62)
          ..quadraticBezierTo(w * 0.84, h * 0.48, w * 0.90, h * 0.64)
          ..quadraticBezierTo(w * 0.96, h * 0.78, w * 1.04, h * 0.94)
          ..lineTo(w * 0.94, h * 1.00)
          ..quadraticBezierTo(w * 0.80, h * 0.84, w * 0.74, h * 0.72)
          ..quadraticBezierTo(w * 0.64, h * 0.78, w * 0.54, h * 0.74)
          ..close();
        canvas.drawPath(_workPath, _workFillPaint..color = botC);
        _workStrokePaint
          ..color = rimC
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.butt;
        canvas.drawPath(_workPath, _workStrokePaint);
        // Splayed webbed toes
        final toeC = species == 1 ? const Color(0xFFFF8822) : spotC;
        _workFillPaint.color = toeC;
        for (final dy in [-4.0, 0.0, 4.0]) {
          canvas.drawCircle(Offset(w * 1.03, h * 0.95 + dy), 2.8, _workFillPaint);
        }
      } else {
        // Folded tucked thigh ready to spring
        final thigh = Rect.fromCenter(
          center: Offset(w * 0.68, h * 0.68),
          width: w * 0.34,
          height: h * 0.34,
        );
        canvas.drawOval(thigh, _workFillPaint..color = botC);
        _workStrokePaint
          ..color = rimC
          ..strokeWidth = 1.6;
        canvas.drawOval(thigh, _workStrokePaint);
        _workFillPaint.color = species == 1 ? const Color(0xFFFF8822) : spotC;
        canvas.drawOval(
          Rect.fromLTWH(w * 0.62, h - 7, 16, 7),
          _workFillPaint,
        );
      }

      // 2. Main Chubby Frog Torso & Puffed Throat Sac
      _workPath2
        ..reset()
        ..moveTo(w * 0.14, h * 0.74)
        ..quadraticBezierTo(w * 0.08, h * 0.42, w * 0.36, h * 0.30)
        ..quadraticBezierTo(w * 0.74, h * 0.24, w * 0.88, h * 0.56)
        ..quadraticBezierTo(w * 0.90, h * 0.88, w * 0.50, h * 0.88)
        ..quadraticBezierTo(w * 0.20, h * 0.88 + throatPulse, w * 0.14, h * 0.74)
        ..close();

      final shaderKey = '$species|$_epoch|${w.toInt()}|${h.toInt()}';
      if (_frogShaderKey != shaderKey) {
        _frogShaderKey = shaderKey;
        _frogBodyShader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topC, midC, botC],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, h));
      }
      _workFillPaint.shader = _frogBodyShader;
      canvas.drawPath(_workPath2, _workFillPaint);
      _workFillPaint.shader = null;

      // Species spots/warts & glossy amphibian skin sheen clipped to body
      canvas.save();
      canvas.clipPath(_workPath2);
      _workFillPaint.color = bellyC.withValues(alpha: 0.90);
      canvas.drawOval(
        Rect.fromLTWH(w * 0.12, h * 0.64, w * 0.58, h * 0.32 + throatPulse),
        _workFillPaint,
      );
      _workFillPaint.color = spotC.withValues(alpha: 0.88);
      canvas.drawCircle(Offset(w * 0.58, h * 0.42), w * 0.09, _workFillPaint);
      _workFillPaint.color = spotC.withValues(alpha: 0.82);
      canvas.drawCircle(Offset(w * 0.74, h * 0.54), w * 0.07, _workFillPaint);
      _workFillPaint.color = spotC.withValues(alpha: 0.75);
      canvas.drawCircle(Offset(w * 0.46, h * 0.54), w * 0.055, _workFillPaint);
      _workFillPaint.color = const Color(0x66FFFFFF);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.48, h * 0.36),
          width: w * 0.28,
          height: h * 0.10,
        ),
        _workFillPaint,
      );
      canvas.restore();

      _workStrokePaint
        ..color = rimC
        ..strokeWidth = 2.0;
      canvas.drawPath(_workPath2, _workStrokePaint);

      // 3. Cute front webbed arms touching ground
      _workFillPaint.color = species == 1 ? const Color(0xFFFF8822) : spotC;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.24, isAir ? h * 0.78 : h - 5.5),
          width: 11,
          height: 7,
        ),
        _workFillPaint,
      );

      // 4. Prominent Top-Mounted Bulging Frog Eyes + Wide Cheeky Grin
      _workStrokePaint
        ..color = rimC
        ..strokeWidth = 1.6;
      for (final ex in [w * 0.25, w * 0.44]) {
        final ey = h * 0.26;
        _workFillPaint.color = topC;
        canvas.drawCircle(Offset(ex, ey), 8.5, _workFillPaint);
        canvas.drawCircle(Offset(ex, ey), 8.5, _workStrokePaint);
        _workFillPaint.color = eyeRingC;
        canvas.drawCircle(Offset(ex, ey), 6.2, _workFillPaint);
        _workFillPaint.color = Colors.white;
        canvas.drawCircle(Offset(ex, ey), 4.6, _workFillPaint);
        _workFillPaint.color = const Color(0xFF14181F);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(ex - 0.8, ey), width: 4.5, height: 3.0),
          _workFillPaint,
        );
        _workFillPaint.color = Colors.white;
        canvas.drawCircle(Offset(ex - 1.6, ey - 1.6), 1.4, _workFillPaint);
      }

      _workPath
        ..reset()
        ..moveTo(w * 0.14, h * 0.58)
        ..quadraticBezierTo(w * 0.26, h * 0.65, w * 0.38, h * 0.58);
      _workStrokePaint
        ..color = rimC
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(_workPath, _workStrokePaint);

      canvas.restore();
    });
  }

  /// Cute Rolling & Bouncing Fluffy Hairy Ball (Picture-baked furball tumbling toward player).
  void _renderHornedBeast(Canvas canvas) {
    _renderGroundObstacle(canvas, (shadowMult) {
      final w = size.x;
      final h = size.y;
      final floorLocal = game.ground.groundY - position.y;
      final distAboveFloor = (floorLocal - h).clamp(0.0, 180.0);
      final dynamicShadow = (1.0 - distAboveFloor / 220.0).clamp(0.32, 1.0);
      if (floorLocal >= h - 4) {
        _shadowPaint.color = Color.fromRGBO(6, 9, 14, 0.32 * dynamicShadow * shadowMult);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(w * 0.5, floorLocal - 2.0),
            width: w * 0.86 * dynamicShadow * shadowMult,
            height: 7.5 * dynamicShadow * shadowMult,
          ),
          _shadowPaint,
        );
      }

      if (_themedArt == null || _themedArtEpoch != _epoch) {
        _themedArt?.dispose();
        _themedArtEpoch = _epoch;
        _themedArt = _recordFurballPicture(w, h, _epoch);
      }

      final cx = w * 0.50;
      final cy = h * 0.50;
      canvas.save();
      // Floor bounce squash BEFORE rolling spin so landing compresses vertically against the ground
      canvas.translate(cx, h);
      canvas.scale(
        1.0 + _furballBounceSquash * 0.14,
        1.0 - _furballBounceSquash * 0.13,
      );
      canvas.translate(0.0, -(h - cy));
      canvas.rotate(_furballRollAngle);
      canvas.drawPicture(_themedArt!);
      canvas.restore();
    });
  }

  static ui.Picture _recordFurballPicture(double w, double h, String epoch) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final (furLight, furMid, furDark, chestFur, rimC) = switch (epoch) {
      'FOREST' || 'RAIN' => (
        const Color(0xFF9BE65E),
        const Color(0xFF429E31),
        const Color(0xFF1D5417),
        const Color(0xFFE7FAB9),
        const Color(0xFF0F2D0B),
      ),
      'ICE' => (
        const Color(0xFFD8FAFF),
        const Color(0xFF5DC4E8),
        const Color(0xFF21698F),
        const Color(0xFFFFFFFF),
        const Color(0xFF0E354A),
      ),
      'VOLCANO' => (
        const Color(0xFFFF9654),
        const Color(0xFFD63B1A),
        const Color(0xFF6B1408),
        const Color(0xFFFFDFAA),
        const Color(0xFF2B0804),
      ),
      'COSMOS' => (
        const Color(0xFFD69EFF),
        const Color(0xFF8147C4),
        const Color(0xFF391966),
        const Color(0xFFF5DEFF),
        const Color(0xFF1B0A33),
      ),
      _ => (
        const Color(0xFFFFA85C),
        const Color(0xFFD95826),
        const Color(0xFF70220D),
        const Color(0xFFFFE5BD),
        const Color(0xFF330F06),
      ),
    };

    final r = math.min(w, h) * 0.43;
    const tufts = 26;
    final furPath = Path();
    for (int i = 0; i < tufts; i++) {
      final a0 = (i / tufts) * math.pi * 2;
      final aMid = ((i + 0.5) / tufts) * math.pi * 2;
      final aNext = ((i + 1) / tufts) * math.pi * 2;
      final lockLen = r * (i.isEven ? 1.22 : 1.16);
      final swirl = (i.isEven ? 0.10 : -0.07);
      final px = math.cos(a0) * r;
      final py = math.sin(a0) * r;
      final tx = math.cos(aMid + swirl) * lockLen;
      final ty = math.sin(aMid + swirl) * lockLen;
      final nx = math.cos(aNext) * r;
      final ny = math.sin(aNext) * r;
      if (i == 0) furPath.moveTo(px, py);
      furPath.quadraticBezierTo(tx, ty, nx, ny);
    }
    furPath.close();

    canvas.drawPath(
      furPath,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.28, -0.32),
          colors: [furLight, furMid, furDark],
          stops: const [0.0, 0.58, 1.0],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 1.22)),
    );

    canvas.save();
    canvas.clipPath(furPath);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(0, r * 0.34), width: r * 1.38, height: r * 0.96),
      Paint()..color = chestFur.withValues(alpha: 0.78),
    );
    final lightHair = Paint()
      ..color = furLight.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final darkHair = Paint()
      ..color = furDark.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    for (int k = 0; k < 14; k++) {
      final angle = k * (math.pi * 2 / 7) + (k ~/ 7) * 0.4;
      final dist = r * (0.28 + (k ~/ 7) * 0.34);
      final sx = math.cos(angle) * dist;
      final sy = math.sin(angle) * dist;
      final ex = sx + math.cos(angle + 0.65) * 6.5;
      final ey = sy + math.sin(angle + 0.65) * 6.5;
      canvas.drawPath(
        Path()
          ..moveTo(sx, sy)
          ..quadraticBezierTo((sx + ex) * 0.5 + 1.8, (sy + ey) * 0.5 - 1.5, ex, ey),
        k.isEven ? lightHair : darkHair,
      );
    }
    canvas.restore();

    canvas.drawPath(
      furPath,
      Paint()
        ..color = rimC
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeJoin = StrokeJoin.round,
    );

    final rimStroke = Paint()
      ..color = rimC
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final ex in [-r * 0.32, r * 0.32]) {
      final ey = -r * 0.14;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(ex, ey), width: 10.2, height: 11.6),
        Paint()..color = Colors.white,
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(ex, ey), width: 10.2, height: 11.6),
        rimStroke,
      );
      canvas.drawCircle(Offset(ex - 1.2, ey + 0.4), 3.1, Paint()..color = const Color(0xFF1A1B22));
      canvas.drawCircle(Offset(ex - 2.2, ey - 1.6), 1.25, Paint()..color = Colors.white);
    }

    final cheekPaint = Paint()..color = const Color(0x66FF5C8A);
    for (final cxOff in [-r * 0.54, r * 0.54]) {
      canvas.drawOval(Rect.fromCenter(center: Offset(cxOff, r * 0.12), width: 6.5, height: 4.0), cheekPaint);
    }

    final mouthRect = Rect.fromCenter(center: Offset(0, r * 0.36), width: r * 0.72, height: r * 0.34);
    canvas.drawOval(mouthRect, Paint()..color = const Color(0xFF2B0A0D));
    final toothPaint = Paint()..color = const Color(0xFFFFFDF0);
    for (final tx in [-r * 0.18, r * 0.18]) {
      canvas.drawPath(
        Path()
          ..moveTo(tx - 2.8, mouthRect.bottom - 1.2)
          ..lineTo(tx, mouthRect.top + 1.8)
          ..lineTo(tx + 2.8, mouthRect.bottom - 1.2)
          ..close(),
        toothPaint,
      );
    }
    return recorder.endRecording();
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
      // Mario warp-pipe cylindrical vertical specular highlight band
      canvas.drawRect(
        Rect.fromLTWH(w * 0.22, 0, math.max(5.0, w * 0.16), h),
        Paint()..color = const Color(0x52FFFFFF),
      );
      canvas.drawPath(
        body,
        Paint()
          ..color = const Color(0xFF141821)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      final lipY = hanging ? h - 18 : 0.0;
      final capRect = Rect.fromLTWH(0, lipY, w, 18);
      canvas.drawRRect(
        RRect.fromRectAndRadius(capRect, const Radius.circular(6)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [colors[1], colors[0], colors[1], colors[2]],
            stops: const [0.0, 0.26, 0.65, 1.0],
          ).createShader(capRect),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(capRect, const Radius.circular(6)),
        Paint()
          ..color = const Color(0xFF141821)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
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

  static ui.Picture _recordLavaBasePicture(double w, double h) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final glowRect = Rect.fromCenter(
      center: Offset(w * 0.5, h - 6),
      width: w * 1.6,
      height: 32,
    );
    canvas.drawOval(
      glowRect,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0x55FF3D00),
            Color(0x28FF9100),
            Colors.transparent,
          ],
          stops: [0.0, 0.5, 1.0],
        ).createShader(glowRect),
    );
    final basaltPath = Path()
      ..moveTo(2, h)
      ..quadraticBezierTo(w * 0.15, h - 12, w * 0.35, h - 9)
      ..quadraticBezierTo(w * 0.5, h - 13, w * 0.65, h - 9)
      ..quadraticBezierTo(w * 0.85, h - 12, w - 2, h)
      ..close();
    canvas.drawPath(
      basaltPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2E1C14), Color(0xFF1B0E09), Color(0xFF0F0805)],
        ).createShader(Rect.fromLTWH(0, h - 16, w, 16)),
    );
    final crackPaint = Paint()
      ..color = const Color(0xCCFF5722)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(w * 0.16, h - 3), Offset(w * 0.28, h - 8), crackPaint);
    canvas.drawLine(Offset(w * 0.72, h - 4), Offset(w * 0.84, h - 8), crackPaint);
    return recorder.endRecording();
  }

  /// 🌋 Renders fluid, bubbling molten lava with organic splashing magma and basalt rim
  void _renderLavaPit(Canvas canvas) {
    _renderGroundObstacle(canvas, (shadowMult) {
      final w = size.x;
      final h = size.y;

      // 1-2. Static Basalt Crust Pit Reservoir & Glow (baked once per LavaPit)
      _lavaBaseArt ??= _recordLavaBasePicture(w, h);
      canvas.drawPicture(_lavaBaseArt!);

      // 3. Fluid Liquid Magma Pool Surface (Viscous undulating molten wave)
      _workPath
        ..reset()
        ..moveTo(w * 0.10, h);
      for (double x = w * 0.10; x <= w * 0.90; x += 4.0) {
        final normX = (x - w * 0.10) / (w * 0.80);
        final wave = math.sin(age * 5.5 + normX * math.pi * 3) * 1.8;
        final y = h - 5 - math.sin(normX * math.pi) * 3.5 + wave;
        _workPath.lineTo(x, y);
      }
      _workPath.lineTo(w * 0.90, h);
      _workPath.close();

      final poolKey = '${w.toInt()}|${h.toInt()}';
      if (_lavaPoolShaderKey != poolKey) {
        _lavaPoolShaderKey = poolKey;
        _lavaPoolShader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFFFF176),
            Color(0xFFFF9100),
            Color(0xFFD50000),
          ],
          stops: [0.0, 0.45, 1.0],
        ).createShader(Rect.fromLTWH(w * 0.10, h - 14, w * 0.80, 14));
      }
      _workFillPaint.shader = _lavaPoolShader;
      canvas.drawPath(_workPath, _workFillPaint);
      _workFillPaint.shader = null;

      // 4. Fluid Magma Bubbles (Organic popping liquid domes)
      for (int b = 0; b < 3; b++) {
        final bubbleProgress = (age * (1.8 + b * 0.6) + b * 0.35) % 1.0;
        final bx = w * (0.26 + b * 0.24);
        final by = h - 6 - (bubbleProgress * 7.0);
        final br = (2.5 + b * 0.8) * math.sin(bubbleProgress * math.pi);
        if (br > 0.5) {
          _workFillPaint.color = const Color(0xFFFF9100);
          canvas.drawCircle(Offset(bx, by), br, _workFillPaint);
          _workFillPaint.color = const Color(0xFFFFFDE7);
          canvas.drawCircle(Offset(bx, by - br * 0.2), br * 0.55, _workFillPaint);
        }
      }

      // 5. Explosive Boiling Lava Splash Blast (swirling molten spray globs + mist halo, NO keyhole candle box)
      final splashHeight = (h * 0.76) + math.sin(age * 6.0) * 6.0;
      final spoutApexX = w * 0.5 + math.sin(age * 3.5) * 4.0;
      final spoutApexY = h - splashHeight;

      // Glowing magma mist wake rising from crater
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(spoutApexX, h - splashHeight * 0.45),
          width: w * 0.58,
          height: splashHeight * 0.92,
        ),
        Paint()
          ..shader = RadialGradient(
            colors: const [
              Color(0x99FFAB00),
              Color(0x55FF3D00),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(w * 0.15, spoutApexY - 6, w * 0.7, splashHeight + 12)),
      );

      // Low molten lava collar lapping from pit rim
      final collarH = math.min(26.0, splashHeight * 0.38);
      final collarPath = Path()
        ..moveTo(w * 0.14, h - 4)
        ..quadraticBezierTo(w * 0.22, h - collarH * 0.85, w * 0.28, h - collarH)
        ..quadraticBezierTo(w * 0.40, h - collarH * 0.55, spoutApexX, h - collarH * 1.25)
        ..quadraticBezierTo(w * 0.60, h - collarH * 0.55, w * 0.72, h - collarH)
        ..quadraticBezierTo(w * 0.78, h - collarH * 0.85, w * 0.86, h - 4)
        ..close();
      canvas.drawPath(
        collarPath,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFF59D), Color(0xFFFF9100), Color(0xFFB71C1C)],
          ).createShader(Rect.fromLTWH(w * 0.14, h - collarH * 1.3, w * 0.72, collarH * 1.3)),
      );

      // Rising molten splash globs & white-hot magma droplets spraying upward & outward
      const magmaGlobCount = 11;
      for (int g = 0; g < magmaGlobCount; g++) {
        final frac = (g + 0.3) / magmaGlobCount;
        final spread = math.sin(age * 9.5 + g * 1.45) * (5.0 + frac * 14.0);
        final gx = ui.lerpDouble(w * 0.5, spoutApexX, frac)! + spread;
        final gy = (h - 8.0) - frac * splashHeight;
        final gr = (9.0 - frac * 4.8) * (0.85 + 0.2 * math.cos(g * 2.0));
        final c = frac > 0.7
            ? const Color(0xFFFFF9C4)
            : (g.isEven ? const Color(0xFFFF9100) : const Color(0xFFFF3D00));
        canvas.drawOval(
          Rect.fromCenter(center: Offset(gx, gy), width: gr * 1.35, height: gr * 1.45),
          Paint()..color = c,
        );
        if (frac > 0.3) {
          canvas.drawCircle(
            Offset(gx - gr * 0.18, gy - gr * 0.18),
            gr * 0.38,
            Paint()..color = const Color(0xCCFFFFFF),
          );
        }
      }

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
