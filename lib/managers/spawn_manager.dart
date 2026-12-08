import '../game/desert_journey.dart';
import 'dart:math' as math;
import 'package:flame/components.dart';
import '../game/dino_game.dart';
import '../game/game_state.dart';
// SpacePhase is exported from dino_game.dart
import '../components/obstacle.dart';
import '../components/collectible.dart';
import '../components/meteor.dart';
import '../components/falling_stone.dart';
import '../components/rolling_ball.dart';
import '../components/platform_block.dart';

class SpawnManager extends Component with HasGameReference<DinoGame> {
  static const maxSpacePickups = 48;
  bool cartLane = false;
  void startCartLane() {
    cartLane = true;
    final floor = game.ground.groundY;
    final pickup = Collectible(
      collectType: CollectibleType.cart,
      position: Vector2(200, floor - 50),
    );
    game.world.add(pickup);
    _coins.add(pickup);
    for (final x in [430.0, 700.0, 970.0, 1280.0]) {
      final rock = Obstacle(type: ObstacleType.rock, speed: 200)
        ..size = Vector2(58, 48)
        ..position = Vector2(x, floor - 48)
        ..entranceTimer = 1;
      registerGroundHazard(rock);
    }
    game.ground.addGap(1750, 135);
  }

  double obstacleTimer = 0;
  double coinTimer = 0;
  double platformTimer = 2.0;
  double meteorTimer = 0;
  int _spacePatternIndex = 0;
  int _chunkPatternIndex = 0;
  final math.Random _rng;
  SpawnManager({int? seed}) : _rng = math.Random(seed);

  final List<Obstacle> _obstacles = [];
  final List<Collectible> _coins = [];
  final List<Meteor> _meteors = [];
  final List<FallingStone> _fallingStones = [];
  final List<PositionComponent> _groundHazards = [];
  final List<PlatformBlock> _platforms = [];
  final List<QuestionBlock> _questionBlocks = [];
  List<PositionComponent> get groundHazards =>
      List.unmodifiable(_groundHazards);
  List<PlatformBlock> get platforms => List.unmodifiable(_platforms);
  List<QuestionBlock> get questionBlocks => List.unmodifiable(_questionBlocks);

  void registerGroundHazard(PositionComponent hazard) {
    _groundHazards.add(hazard);
    game.world.add(hazard);
  }

  void registerPlatform(PlatformBlock platform) {
    _platforms.add(platform);
    game.world.add(platform);
  }

  void registerQuestionBlock(QuestionBlock block) {
    _questionBlocks.add(block);
    game.world.add(block);
  }

  CollectibleType? _lastPowerupType;

  @override
  void update(double dt) {
    // dt comes from the authoritative simulation clock.
    super.update(dt);
    if (game.state == GameState.playing) {
      _updateGroundSpawning(dt);
    } else if (game.state == GameState.spaceMode) {
      _updateMeteorSpawning(dt);
    }

    // Clean up removed entities
    _obstacles.removeWhere(
      (o) => o.isRemoved || o.isRemoving || o.parent == null,
    );
    _coins.removeWhere((c) => c.isRemoved);
    _meteors.removeWhere((m) => m.isRemoved);
    _fallingStones.removeWhere(
      (f) => f.isRemoved || f.isRemoving || f.parent == null,
    );
    _groundHazards.removeWhere(
      (h) => h.isRemoved || h.isRemoving || h.parent == null,
    );
    _platforms.removeWhere(
      (p) => p.isRemoved || p.isRemoving || p.parent == null,
    );
    _questionBlocks.removeWhere(
      (q) => q.isRemoved || q.isRemoving || q.parent == null,
    );
  }

  void _updateGroundSpawning(double dt) {
    if (game.desertJourney.active) {
      _updateDesertJourney();
      return;
    }
    if (cartLane) return;
    obstacleTimer -= dt;
    if (obstacleTimer <= 0) {
      if (_isTooCloseToExistingObstacle()) {
        obstacleTimer = 0.2; // delay until existing obstacle moves further left
        return;
      }

      final currentBiomeName = game.biomeManager.current.name;
      final r = _rng.nextDouble();

      if (currentBiomeName == 'DESERT' && r < 0.25) {
        _spawnRollingBall(isIce: false);
        obstacleTimer = 2.0 + _rng.nextDouble() * 1.0;
      } else if (currentBiomeName == 'ICE' && r < 0.25) {
        _spawnRollingBall(isIce: true);
        obstacleTimer = 2.0 + _rng.nextDouble() * 1.0;
      } else if (game.difficultyProgress > 300 && r < 0.18) {
        _spawnGap();
        obstacleTimer = 2.0 + _rng.nextDouble() * 1.1;
      } else if (game.difficultyProgress > 800 && r < 0.30) {
        _spawnFallingStone();
        obstacleTimer = 2.0 + _rng.nextDouble() * 1.1;
      } else {
        _spawnObstacle();
        obstacleTimer = 1.6 + _rng.nextDouble() * 1.0;
      }
    }

    coinTimer -= dt;
    if (coinTimer <= 0) {
      _spawnCollectible();
      coinTimer = 1.6 + _rng.nextDouble() * 1.6;
    }

    platformTimer -= dt;
    if (platformTimer <= 0) {
      if (_isTooCloseToExistingObstacle()) {
        platformTimer = 0.4;
      } else {
        _spawnElevatedRoute();
        platformTimer = 3.8 + _rng.nextDouble() * 2.0;
      }
    }
  }

  void _updateDesertJourney() {
    final journey = game.desertJourney;
    final ahead = game.size.x + 40 - game.player.position.x;
    while (journey.nextBeat < DesertJourney.beats.length &&
        DesertJourney.beats[journey.nextBeat].distance <=
            game.runDistance + ahead) {
      final beat = DesertJourney.beats[journey.nextBeat++];
      final x = beat.distance - game.runDistance + game.player.position.x;
      final floor = game.ground.groundY;
      switch (beat.kind) {
        case DesertBeatKind.pickup:
          final item = Collectible(
            collectType: beat.pickup!,
            position: Vector2(x, floor - beat.height),
          );
          game.world.add(item);
          _coins.add(item);
        case DesertBeatKind.obstacle:
          final rock =
              Obstacle(type: beat.obstacle!, speed: DesertJourney.speed)
                ..size = Vector2(beat.width, beat.height)
                ..enableFrogAi = false
                ..enableFurballAi = false
                ..position = Vector2(x, floor - beat.height)
                ..entranceTimer = 1;
          if (beat.obstacle == ObstacleType.pillar) {
            rock.isFallingFromSky = true;
            rock.targetGroundY = floor - beat.height;
            rock.position.y = -beat.height - 120;
          } else if (beat.obstacle == ObstacleType.ceilingPipe) {
            rock.position.y = 0;
          }
          registerGroundHazard(rock);
        case DesertBeatKind.gap:
          game.ground.addGap(x, beat.width, erupts: false);
      }
    }
  }

  bool _isTooCloseToExistingObstacle() {
    final screenRight = game.size.x;
    const minDistance =
        255.0; // Increased obstacle distance by ~6% for better spacing

    for (final obs in _groundHazards) {
      if (obs.position.x + obs.size.x > screenRight - minDistance) {
        return true;
      }
    }
    for (final stone in _fallingStones) {
      if (stone.position.x + stone.size.x > screenRight - minDistance) {
        return true;
      }
    }
    for (final gap in game.ground.gaps) {
      if (gap.x + gap.width > screenRight - minDistance) {
        return true;
      }
    }
    for (final plat in _platforms) {
      if (plat.position.x + plat.size.x > screenRight - minDistance) {
        return true;
      }
    }
    return false;
  }

  void _spawnElevatedRoute() {
    final startX = game.size.x + 36;
    final groundY = game.ground.groundY;
    const platH = 30.0;
    final layer1Y = groundY - 72.0;
    final layer2Y = groundY - 134.0;
    final layer3Y = groundY - 196.0;

    final coinType = (game.difficultyProgress >= 10000)
        ? CollectibleType.doubleCoin
        : CollectibleType.coin;

    void addCoinArc(double x, double width, double baseTopY, {int count = 4}) {
      const coinSize = 42.0;
      final margin = width < 140 ? 12.0 : 16.0;
      final usable = math.max(0.0, width - coinSize - margin * 2);
      for (int i = 0; i < count; i++) {
        final t = count <= 1 ? 0.5 : i / (count - 1);
        final cx = x + margin + t * usable;
        final cy = baseTopY - 38.0 - math.sin(t * math.pi) * 20.0;
        final coin = Collectible(
          collectType: coinType,
          position: Vector2(cx, cy),
        );
        game.world.add(coin);
        _coins.add(coin);
      }
    }

    void addPlatform(double x, double width, double topY) {
      final platform = PlatformBlock(
        position: Vector2(x, topY),
        size: Vector2(width, platH),
      );
      registerPlatform(platform);
    }

    void addCrate(double x, double y) {
      final crate = RelicCrate(position: Vector2(x, y));
      registerQuestionBlock(crate);
    }

    final pattern = _chunkPatternIndex;
    _chunkPatternIndex = (_chunkPatternIndex + 1 + _rng.nextInt(2)) % 4;

    switch (pattern) {
      case 0:
        // 3-Layer Staircase Ascent: Layer 1 -> Layer 2 -> Layer 3 with Sky Relic Crate
        addPlatform(startX, 130, layer1Y);
        addCoinArc(startX, 130, layer1Y, count: 3);

        addPlatform(startX + 152, 135, layer2Y);
        addCoinArc(startX + 152, 135, layer2Y, count: 3);

        addPlatform(startX + 308, 145, layer3Y);
        addCoinArc(startX + 308, 145, layer3Y, count: 4);
        addCrate(startX + 308 + 54, layer3Y - 62);
        break;

      case 1:
        // Twin Sky Bridges (Layer 1 & Layer 2) + Ground Creature Threat Below
        addPlatform(startX, 165, layer1Y);
        addCoinArc(startX, 165, layer1Y, count: 4);

        addPlatform(startX + 135, 170, layer2Y);
        addCoinArc(startX + 135, 170, layer2Y, count: 4);
        addCrate(startX + 205, layer2Y - 64);

        final critter = Obstacle(
          type: _rng.nextBool() ? ObstacleType.rock : ObstacleType.bush,
          speed: game.speedManager.currentSpeed,
        )..size = Vector2(56, 46);
        critter.position = Vector2(startX + 190, groundY - critter.size.y);
        registerGroundHazard(critter);
        break;

      case 2:
        // Tier 1 Step -> Tier 3 Sky Terrace + Scattered Mid-Air Crate
        addPlatform(startX, 115, layer1Y);
        addCoinArc(startX, 115, layer1Y, count: 3);

        addCrate(startX + 165, layer2Y - 40);

        addPlatform(startX + 230, 165, layer3Y);
        addCoinArc(startX + 230, 165, layer3Y, count: 4);
        break;

      default:
        // Multi-Layer Canyon/Abyss Crossing (Layer 1 -> Layer 2 -> Layer 1)
        if (game.difficultyProgress > 220) {
          game.ground.addGap(startX + 55, 225);
        }
        addPlatform(startX, 115, layer1Y);
        addCoinArc(startX, 115, layer1Y, count: 3);

        addPlatform(startX + 135, 125, layer2Y);
        addCoinArc(startX + 135, 125, layer2Y, count: 3);
        addCrate(startX + 178, layer2Y - 66);

        addPlatform(startX + 280, 120, layer1Y);
        addCoinArc(startX + 280, 120, layer1Y, count: 3);
        break;
    }

    // Keep independent obstacles & coin arcs cleanly clear of this chunk
    obstacleTimer = math.max(obstacleTimer, 2.2);
    coinTimer = math.max(coinTimer, 2.0);
  }

  void _updateMeteorSpawning(double dt) {
    // Only spawn coins during the coin rain phase, and stop spawning 2.5s before timer ends!
    if (game.spacePhase != SpacePhase.coinRain) return;
    if (game.spaceTimer <= 2.5) {
      return; // Coins stop spawning 2.5s before timer finishes
    }

    coinTimer -= dt;
    if (coinTimer <= 0) {
      // Keep complete coin trails separated in world distance. The old 0.4s
      // timer overlaid long patterns, multiplying colliders and hiding routes.
      final spawnX = game.size.x + 30;
      for (final coin in _coins) {
        if (!coin.isRemoving &&
            !coin.isRemoved &&
            coin.position.x + coin.size.x > spawnX - 72) {
          coinTimer = .12;
          return;
        }
      }
      if (_coins.length + 12 > maxSpacePickups) {
        coinTimer = .12;
        return;
      }
      _spawnSpaceCoinsFilled();
      coinTimer = .12;
    }
  }

  void _spawnSpaceCoinsFilled() {
    double startX = game.size.x + 30;
    _spacePatternIndex = (_spacePatternIndex + 1) % 4;

    switch (_spacePatternIndex) {
      case 0:
        // 2 parallel lines of 6 coins
        double y1 = 80 + _rng.nextDouble() * 100;
        double y2 = y1 + 100;
        for (int i = 0; i < 6; i++) {
          final coin1 = Collectible(
            collectType: CollectibleType.coin,
            position: Vector2(startX + i * 40, y1),
          );
          final coin2 = Collectible(
            collectType: CollectibleType.coin,
            position: Vector2(startX + i * 40, y2),
          );
          game.world.add(coin1);
          _coins.add(coin1);
          game.world.add(coin2);
          _coins.add(coin2);
        }
        break;

      case 1:
        // Wave trail of 8 coins
        double baseY = 150 + _rng.nextDouble() * (game.size.y - 300);
        for (int i = 0; i < 8; i++) {
          double wy = baseY + math.sin(i * 0.6) * 60;
          final coin = Collectible(
            collectType: CollectibleType.coin,
            position: Vector2(startX + i * 38, wy),
          );
          game.world.add(coin);
          _coins.add(coin);
        }
        break;

      case 2:
        // 3x3 grid of coins with a powerup in the middle
        double gridY = 100 + _rng.nextDouble() * (game.size.y - 250);
        for (int row = 0; row < 3; row++) {
          for (int col = 0; col < 3; col++) {
            final type = (row == 1 && col == 1)
                ? CollectibleType.magnet
                : CollectibleType.coin;
            final coin = Collectible(
              collectType: type,
              position: Vector2(startX + col * 42, gridY + row * 42),
            );
            game.world.add(coin);
            _coins.add(coin);
          }
        }
        break;

      case 3:
        // Arch of 7 coins
        double archCenterY = 120 + _rng.nextDouble() * (game.size.y - 240);
        for (int i = 0; i < 7; i++) {
          double dy = math.sin((i / 6.0) * math.pi) * -70;
          final coin = Collectible(
            collectType: CollectibleType.coin,
            position: Vector2(startX + i * 40, archCenterY + dy),
          );
          game.world.add(coin);
          _coins.add(coin);
        }
        break;
    }
  }

  void _spawnObstacle() {
    final currentBiome = game.biomeManager.effectiveBiome.name;
    final List<ObstacleType> types = [];

    switch (currentBiome) {
      case 'DESERT':
        types.addAll([
          ObstacleType.cactusSmall,
          ObstacleType.cactusTall,
          ObstacleType.rock,
          ObstacleType.bush,
          ObstacleType.pillar,
        ]);
        break;
      case 'VOLCANO':
        types.addAll([
          ObstacleType.lavaPit,
          ObstacleType.rock,
          ObstacleType.pillar,
        ]);
        break;
      case 'ICE':
        types.addAll([ObstacleType.rock, ObstacleType.pillar]);
        break;
      case 'FOREST':
      case 'RAIN':
        types.addAll([
          ObstacleType.bush,
          ObstacleType.rock,
          ObstacleType.pillar,
        ]);
        break;
      case 'SPACE':
      case 'COSMOS':
        types.addAll([ObstacleType.pillar, ObstacleType.rock]);
        break;
      default:
        types.addAll([
          ObstacleType.cactusSmall,
          ObstacleType.cactusTall,
          ObstacleType.rock,
          ObstacleType.bush,
          ObstacleType.pillar,
        ]);
    }

    if (game.difficultyProgress > 150) {
      types.add(ObstacleType.ceilingPipe);
    }
    if (game.difficultyProgress > 550) {
      types.add(ObstacleType.pipePair);
    }
    if (game.difficultyProgress > 1000) {
      types.add(ObstacleType.bird);
    }

    final type = types[_rng.nextInt(types.length)];

    int count = 1;
    if (game.difficultyProgress > 500 &&
        (type == ObstacleType.cactusSmall || type == ObstacleType.cactusTall)) {
      final r = _rng.nextDouble();
      if (r < 0.25) {
        count = 2; // Capped to max 2 cacti so hurdle width is jumpable
      }
    }

    final groundY = game.ground.groundY;

    for (int i = 0; i < count; i++) {
      final obs = Obstacle(type: type, speed: game.speedManager.currentSpeed);
      double offsetX = game.size.x + 20 + i * 26.0;

      switch (type) {
        case ObstacleType.cactusSmall:
        case ObstacleType.cactusTall:
        case ObstacleType.rock:
        case ObstacleType.bush:
        case ObstacleType.lavaPit:
          // SIT EXACTLY ON GROUND LINE flush
          obs.position = Vector2(offsetX, groundY - obs.size.y);
          break;
        case ObstacleType.pillar:
          // Drops down rapidly from high in the sky!
          obs.isFallingFromSky = true;
          obs.targetGroundY = groundY - obs.size.y;
          obs.position = Vector2(offsetX, -obs.size.y - 120.0);
          break;
        case ObstacleType.ceilingPipe:
          // Hanging pipe extending down from top edge of screen (y = 0)
          final clearanceGap =
              105.0 +
              _rng.nextDouble() * 35.0; // 105-140px clearance gap above ground
          obs.size = Vector2(obs.size.x, groundY - clearanceGap);
          obs.position = Vector2(offsetX, 0);
          break;
        case ObstacleType.pipePair:
          final fullHeight = groundY;
          obs.size = Vector2(65, fullHeight);
          obs.position = Vector2(offsetX, 0);

          // Generous 175px vertical opening positioned right at Dino's jump height!
          final gapHeight = 175.0;
          // Target bottom pipe lip at jumpable height (110px - 150px above ground)
          final targetBottomY = fullHeight - (110.0 + _rng.nextDouble() * 40.0);
          obs.gapBottomY = targetBottomY;
          obs.gapTopY = math.max(25.0, obs.gapBottomY - gapHeight);
          break;
        case ObstacleType.bird:
          obs.position = Vector2(
            offsetX,
            groundY - 100 - _rng.nextDouble() * 60,
          );
          break;
      }

      // Remove any existing coin that overlaps this newly spawned obstacle!
      for (final coin in List<Collectible>.from(_coins)) {
        if (coin.position.x >= offsetX - 50 &&
            coin.position.x <= offsetX + obs.size.x + 50) {
          final coinRect = coin.toRect();
          final obsRect = obs.toRect();
          if (coinRect.overlaps(obsRect.inflate(15))) {
            coin.removeFromParent();
            _coins.remove(coin);
          }
        }
      }

      registerGroundHazard(obs);
      _obstacles.add(obs);
    }
  }

  void _spawnFallingStone() {
    const count = 1;
    final stone = FallingStone(
      initialSpeedX: game.speedManager.currentSpeed,
      stoneCount: count,
    );
    registerGroundHazard(stone);
    _fallingStones.add(stone);
  }

  void _spawnRollingBall({required bool isIce}) {
    final ball = RollingBall(
      isIce: isIce,
      rollSpeed: 240.0 + _rng.nextDouble() * 60.0,
    );
    registerGroundHazard(ball);
  }

  void _spawnCollectible() {
    final roll = _rng.nextDouble();
    double startX = game.size.x + 40;

    // Check if startX collides with any gaps, obstacles, or stones.
    // Use a wider scan window to cover the full coin-group width (~120px).
    bool positionValid = false;
    int attempts = 0;
    while (!positionValid && attempts < 10) {
      attempts++;
      positionValid = true;

      // Check gaps
      for (final gap in game.ground.gaps) {
        if (startX >= gap.x - 80 && startX <= gap.x + gap.width + 140) {
          startX = gap.x + gap.width + 160;
          positionValid = false;
          break;
        }
      }
      if (!positionValid) continue;

      // Check obstacles — scan range covers startX to startX + 130
      for (final obs in _groundHazards) {
        final obsLeft = obs.position.x - 60;
        final obsRight = obs.position.x + obs.size.x + 60;
        if (startX + 130 > obsLeft && startX < obsRight) {
          startX = obsRight + 70;
          positionValid = false;
          break;
        }
      }
      if (!positionValid) continue;

      // Check falling stones
      for (final stone in _fallingStones) {
        final sLeft = stone.position.x - 40;
        final sRight = stone.position.x + stone.size.x + 40;
        if (startX + 120 > sLeft && startX < sRight) {
          startX = sRight + 60;
          positionValid = false;
          break;
        }
      }
      if (!positionValid) continue;

      // Avoid overlapping elevated platforms
      for (final plat in _platforms) {
        final pLeft = plat.position.x - 48;
        final pRight = plat.position.x + plat.size.x + 48;
        if (startX + 130 > pLeft && startX < pRight) {
          startX = pRight + 60;
          positionValid = false;
          break;
        }
      }
    }

    final groundY = game.ground.groundY;

    final coinType = (game.difficultyProgress >= 10000)
        ? CollectibleType.doubleCoin
        : CollectibleType.coin;

    if (roll < 0.70) {
      // Spawn a group of 3 coins in a gentle arc or flat line, close to ground.
      final isArch = _rng.nextBool();
      for (int i = 0; i < 3; i++) {
        double cx = startX + i * 36;
        double cy;
        if (isArch) {
          // Low jump arc — peak at ~70px above ground, edges at ~35px
          cy = groundY - 35 - math.sin((i / 2.0) * math.pi) * 35;
        } else {
          // Flat line 30-55px above ground — easy to grab while running/jumping
          cy = groundY - 30 - _rng.nextDouble() * 25;
        }
        final coin = Collectible(
          collectType: coinType,
          position: Vector2(cx, cy),
        );
        game.world.add(coin);
        _coins.add(coin);
      }
    } else {
      // Spawn a single powerup or prehistoric dino egg cleanly away from obstacles
      final availablePowerups = [
        CollectibleType.shield,
        CollectibleType.magnet,
        CollectibleType.giant,
        CollectibleType.gravity,
        CollectibleType.dinoEgg,
        if (game.player.cart.charges == 0 && game.player.giantTimer <= 0)
          CollectibleType.cart,
      ];
      if (_lastPowerupType != null && availablePowerups.length > 1) {
        availablePowerups.remove(_lastPowerupType);
      }

      final type = availablePowerups[_rng.nextInt(availablePowerups.length)];
      _lastPowerupType = type;

      // Powerups 40-70px above ground — visible & reachable on a normal jump
      final pos = Vector2(startX, groundY - 40 - _rng.nextDouble() * 30);
      final item = Collectible(collectType: type, position: pos);
      game.world.add(item);
      _coins.add(item);
    }
  }

  void _spawnGap() {
    final width = 180 + _rng.nextDouble() * 70;
    game.ground.addGap(game.size.x + 20, width);
  }

  void clearGroundEntities() {
    for (final o in _groundHazards) {
      o.removeFromParent();
    }
    for (final c in _coins) {
      c.removeFromParent();
    }
    for (final f in _fallingStones) {
      f.removeFromParent();
    }
    for (final p in _platforms) {
      p.removeFromParent();
    }
    for (final q in _questionBlocks) {
      q.removeFromParent();
    }
    _obstacles.clear();
    _coins.clear();
    _fallingStones.clear();
    _groundHazards.clear();
    _platforms.clear();
    _questionBlocks.clear();
    game.ground.clearGaps();
  }

  void resumeGroundSpawning() {
    obstacleTimer = 1.5;
    coinTimer = 0.8;
    platformTimer = 2.8;
  }

  /// Keeps active ground entities, platforms, blocks, and pickups aligned
  /// when the screen rotates or resizes vertically mid-run.
  void shiftVertical(double deltaY, {bool spaceMode = false}) {
    if (spaceMode) {
      final minY = 20.0;
      final maxY = math.max(minY, game.size.y - 36.0);
      for (final c in _coins) {
        c.position.y = c.position.y.clamp(minY, maxY);
      }
      for (final m in _meteors) {
        m.position.y = m.position.y.clamp(minY, maxY);
      }
      return;
    }
    if (deltaY.abs() < 0.01) return;
    for (final h in _groundHazards) {
      h.position.y += deltaY;
    }
    for (final p in _platforms) {
      p.position.y += deltaY;
    }
    for (final q in _questionBlocks) {
      q.position.y += deltaY;
    }
    for (final c in _coins) {
      c.position.y += deltaY;
    }
  }

  void clearMeteors() {
    for (final m in _meteors) {
      m.removeFromParent();
    }
    _meteors.clear();
    meteorTimer = 0;
  }

  void reset() {
    cartLane = false;
    clearGroundEntities();
    clearMeteors();
    obstacleTimer = 1.8;
    coinTimer = 1.0;
    platformTimer = 2.0;
    meteorTimer = 0;
    _spacePatternIndex = 0;
  }
}
