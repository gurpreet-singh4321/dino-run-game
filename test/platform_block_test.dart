// ignore_for_file: invalid_use_of_internal_member

import 'package:material_ui/material_ui.dart';
import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dino_run_epochs/components/ground.dart';
import 'package:dino_run_epochs/components/obstacle.dart';
import 'package:dino_run_epochs/components/particle.dart';
import 'package:dino_run_epochs/components/platform_block.dart';
import 'package:dino_run_epochs/components/player.dart';
import 'package:dino_run_epochs/components/ui/combo_display.dart';
import 'package:dino_run_epochs/components/ui/hud.dart';
import 'package:dino_run_epochs/components/ui/milestone_overlay.dart';
import 'package:dino_run_epochs/game/biome_manager.dart';
import 'package:dino_run_epochs/game/dino_game.dart';
import 'package:dino_run_epochs/game/game_state.dart';
import 'package:dino_run_epochs/managers/audio_manager.dart';
import 'package:dino_run_epochs/managers/coin_manager.dart';
import 'package:dino_run_epochs/managers/settings_manager.dart';
import 'package:dino_run_epochs/managers/spawn_manager.dart';
import 'package:dino_run_epochs/managers/speed_manager.dart';
import 'package:dino_run_epochs/skins/new_dino_skin.dart';

class _Ground extends Ground {
  @override
  Future<void> onLoad() async {}
}

class _Game extends DinoGame {
  _Game(CoinManager coins) : super(coinManager: coins);
  @override
  Future<void> onLoad() async {
    ground = _Ground();
    player = Player();
    speedManager = SpeedManager();
    biomeManager = BiomeManager();
    spawnManager = SpawnManager();
    particlePool = ParticlePool();
    hud = Hud();
    comboDisplay = ComboDisplay();
    milestoneOverlay = MilestoneOverlay();
    await world.addAll([
      ground,
      player,
      speedManager,
      biomeManager,
      spawnManager,
      particlePool,
    ]);
    await camera.viewport.addAll([hud, comboDisplay, milestoneOverlay]);
    for (final name in ['PauseMenu', 'MainMenuOverlay', 'SettingsDialog']) {
      overlays.addEntry(name, (_, _) => const SizedBox());
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(NewDinoSkin.preload);

  late _Game game;

  setUp(() async {
    AudioManager.setVolume(0);
    SharedPreferences.setMockInitialValues({});
    await SettingsManager.setVibrationEnabled(false);
    final coins = CoinManager();
    await coins.load();
    game = _Game(coins)..onGameResize(Vector2(640, 360));
    await game.load();
    game.mount();
    await game.ready();
  });

  tearDown(() => game.onRemove());

  test('Player lands across Layer 1, 2, and 3 elevated terraces when descending', () {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;
    game.spawnManager.obstacleTimer = 999;
    game.spawnManager.platformTimer = 999;

    for (final offset in [72.0, 134.0, 196.0]) {
      final platTop = game.ground.groundY - offset;
      final platform = PlatformBlock(
        position: Vector2(game.player.position.x - 10, platTop),
        size: Vector2(160, 30),
      );
      game.spawnManager.registerPlatform(platform);

      game.player.position.y = platTop - 4.0 - game.player.size.y;
      game.player.velocityY = 120.0;
      game.player.isOnGround = false;
      game.player.jumpsLeft = 0;

      game.update(1 / 60);
      game.update(1 / 60);

      expect(game.player.isOnGround, isTrue);
      expect(game.player.jumpsLeft, equals(2));
      expect(
        game.player.position.y + game.player.size.y,
        closeTo(platTop, 0.5),
      );
      platform.removeFromParent();
    }
  });

  test('RelicCrate grants random power-up or coins + 60 score once on trigger', () {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;
    final startCoins = game.coinManager.runCoins;
    final startScore = game.score;

    final crate = RelicCrate(
      position: Vector2(game.player.position.x + 20, game.ground.groundY - 120),
      seed: 42,
    );
    game.spawnManager.registerQuestionBlock(crate);

    final reward = crate.trigger(game.player);
    expect(reward, isNotNull);
    expect(crate.used, isTrue);
    expect(game.coinManager.runCoins, greaterThanOrEqualTo(startCoins + 2));
    expect(game.score, closeTo(startScore + 60.0, 0.01));

    // Re-triggering does not double reward
    expect(crate.trigger(game.player), isNull);
  });

  test('Spin Dash smashes destructible ground obstacles without losing a life', () {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;
    game.spawnManager.obstacleTimer = 999;
    final livesBefore = game.player.lives;
    final smashedBefore = game.smashedObjects;

    final obs = Obstacle(type: ObstacleType.rock, speed: 200)
      ..size = Vector2(56, 46)
      ..position = Vector2(game.player.position.x + 12, game.ground.groundY - 46)
      ..entranceTimer = 1.0;
    game.spawnManager.registerGroundHazard(obs);
    game.update(1 / 60);

    game.player.spinDash();
    expect(game.player.isSpinDashing, isTrue);
    expect(game.player.spinDashCooldown, greaterThan(0));

    game.player.onCollision(const {}, obs);
    expect(game.player.lives, equals(livesBefore));
    expect(game.smashedObjects, equals(smashedBefore + 1));
  });

  test('Roll Under shrinks ground hitbox and fast-falls mid-air', () {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;

    // Ground roll
    game.player.isOnGround = true;
    game.player.rollOrSlam();
    expect(game.player.isRolling, isTrue);
    game.update(1 / 60);
    expect(game.player.isRolling, isTrue);

    // Air fast-fall slam
    game.player.isOnGround = false;
    game.player.velocityY = -50.0;
    game.player.rollOrSlam();
    expect(game.player.velocityY, greaterThanOrEqualTo(720.0));
  });

  test('Worlds transition cleanly at 750 score threshold', () {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;
    expect(game.biomeManager.currentStage, equals(0));
    game.biomeManager.updateBiome(800.0, 300.0);
    expect(game.biomeManager.isTransitioning, isTrue);
  });

  test('Frog enemy jumps on approach, ambushes from behind, and falls off', () async {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;
    game.spawnManager.obstacleTimer = 999;

    final frog = Obstacle(type: ObstacleType.rock, speed: 200)
      ..size = Vector2(56, 46)
      ..position = Vector2(game.player.position.x + 180, game.ground.groundY - 46)
      ..entranceTimer = 1.0;
    await game.world.add(frog);
    game.spawnManager.registerGroundHazard(frog);
    game.update(0);
    expect(frog.isFrog, isTrue);
    expect(frog.frogPhase, equals(FrogPhase.approach));

    // Step frames as frog approaches player until it triggers its first jump.
    for (int i = 0; i < 60 && frog.frogPhase == FrogPhase.approach; i++) {
      game.update(1 / 60);
    }
    expect(frog.frogPhase, equals(FrogPhase.firstJump));

    // Player leaps high over the jumping frog and passes ahead of it.
    game.player.isOnGround = false;
    game.player.velocityY = 0;
    for (int i = 0; i < 120 && frog.frogPhase != FrogPhase.ambushReturn; i++) {
      // Keep player safely above during the frog's first pass under them.
      game.player.position.y = game.ground.groundY - 210;
      game.update(1 / 60);
    }
    expect(frog.frogPhase, equals(FrogPhase.ambushReturn));
    expect(frog.frogFacingRight, isTrue);

    // Step while player stays safely above the ambush arc so the frog overshoots and falls off the screen.
    for (int i = 0; i < 180 && frog.parent != null; i++) {
      game.player.position.y = 20;
      game.update(1 / 60);
      if (frog.frogPhase == FrogPhase.fallingOff && frog.position.y > game.size.y) {
        break;
      }
    }
    expect(frog.frogPhase, equals(FrogPhase.fallingOff));
    expect(frog.position.y > game.size.y || frog.parent == null, isTrue);
  });

  test('Fluffy furball rolls counterclockwise and jumps toward player', () async {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;
    game.spawnManager.obstacleTimer = 999;

    final furball = Obstacle(type: ObstacleType.bush, speed: 220);
    expect(furball.isFurball, isTrue);
    expect(furball.size.x, equals(furball.size.y));

    furball
      ..position = Vector2(game.player.position.x + 260, game.ground.groundY - furball.size.y)
      ..entranceTimer = 1.0;
    await game.world.add(furball);
    game.spawnManager.registerGroundHazard(furball);
    game.update(0);

    bool jumped = false;
    final startX = furball.position.x;
    for (int i = 0; i < 60; i++) {
      game.update(1 / 60);
      if (furball.furballVy < -100) {
        jumped = true;
      }
    }
    expect(furball.furballRollAngle, lessThan(-1.0));
    expect(furball.position.x, lessThan(startX - 50));
    expect(jumped, isTrue);
  });

  test('Gap splash burst spawns liquid blast particles across biomes', () {
    game.startGame(authoredDesert: false);
    game.state = GameState.playing;
    game.particlePool.clear();
    expect(game.particlePool.activeParticleCount, equals(0));

    game.particlePool.emitGapSplashBurst(Vector2(240, 300), 'DESERT', count: 14);
    expect(game.particlePool.activeParticleCount, greaterThanOrEqualTo(14));

    game.particlePool.emitGapSplashBurst(Vector2(240, 300), 'RAIN', count: 10);
    expect(game.particlePool.activeParticleCount, greaterThanOrEqualTo(24));
  });
}
