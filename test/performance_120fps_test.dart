// ignore_for_file: invalid_use_of_internal_member

import 'dart:ui' as ui;

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dino_run_epochs/components/falling_stone.dart';
import 'package:dino_run_epochs/components/ground.dart';
import 'package:dino_run_epochs/components/obstacle.dart';
import 'package:dino_run_epochs/components/particle.dart';
import 'package:dino_run_epochs/components/player.dart';
import 'package:dino_run_epochs/components/ui/combo_display.dart';
import 'package:dino_run_epochs/components/ui/hud.dart';
import 'package:dino_run_epochs/components/ui/milestone_overlay.dart';
import 'package:dino_run_epochs/game/biome_manager.dart';
import 'package:dino_run_epochs/game/dino_game.dart';
import 'package:dino_run_epochs/game/game_state.dart';
import 'package:dino_run_epochs/game/run_simulation.dart';
import 'package:dino_run_epochs/managers/audio_manager.dart';
import 'package:dino_run_epochs/managers/coin_manager.dart';
import 'package:dino_run_epochs/managers/settings_manager.dart';
import 'package:dino_run_epochs/managers/spawn_manager.dart';
import 'package:dino_run_epochs/managers/speed_manager.dart';
import 'package:dino_run_epochs/skins/new_dino_skin.dart';

class _TestGame extends DinoGame {
  _TestGame(CoinManager coins) : super(coinManager: coins);

  @override
  Future<void> onLoad() async {
    ground = Ground();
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

  group('120Hz RunSimulation pacing', () {
    test('locks 1:1 per frame under typical 120Hz VSync jitter', () {
      final sim = RunSimulation();
      // Alternating 8.05ms / 8.60ms ticks around 8.333ms (1/120).
      const jitterSequence = [0.00805, 0.00860, 0.00810, 0.00858];

      for (int frame = 0; frame < 120; frame++) {
        final dt = jitterSequence[frame % jitterSequence.length];
        var stepsThisFrame = 0;
        sim.advance(dt, (_) => stepsThisFrame++);
        expect(
          stepsThisFrame,
          equals(1),
          reason: 'Frame $frame (dt=$dt) should execute exactly 1 fixed step',
        );
      }

      expect(sim.elapsed, closeTo(120 * RunSimulation.step, 1e-9));
    });

    test('still accumulates smaller sub-steps cleanly without double firing', () {
      final sim = RunSimulation();
      var totalSteps = 0;

      // 240Hz ticks (4.166ms) must wait for 2 sub-steps per simulation tick.
      for (int i = 0; i < 4; i++) {
        var stepsThisTick = 0;
        sim.advance(1 / 240, (_) => stepsThisTick++);
        totalSteps += stepsThisTick;
        expect(stepsThisTick, equals(i.isOdd ? 1 : 0));
      }
      expect(totalSteps, equals(2));

      // Guard invalid dt inputs.
      sim.advance(0, (_) => totalSteps++);
      sim.advance(-0.01, (_) => totalSteps++);
      sim.advance(double.nan, (_) => totalSteps++);
      expect(totalSteps, equals(2));
    });
  });

  group('Passive collision broadphase & optimized renderers', () {
    late _TestGame game;

    setUp(() async {
      AudioManager.setVolume(0);
      SharedPreferences.setMockInitialValues({});
      await SettingsManager.setVibrationEnabled(false);
      final coins = CoinManager();
      await coins.load();
      game = _TestGame(coins)..onGameResize(Vector2(640, 360));
      await game.load();
      game.mount();
      await game.ready();
    });

    tearDown(() => game.onRemove());

    test('obstacles and falling rocks stay passive (only Player is active)', () async {
      game.startGame(authoredDesert: false);
      game.state = GameState.playing;
      game.spawnManager.obstacleTimer = 999;
      game.spawnManager.platformTimer = 999;

      final types = [
        ObstacleType.cactusSmall,
        ObstacleType.cactusTall,
        ObstacleType.rock,
        ObstacleType.bird,
        ObstacleType.bush,
        ObstacleType.lavaPit,
      ];

      final spawned = <Obstacle>[];
      for (final type in types) {
        final obs = Obstacle(type: type, speed: 300);
        obs.position = Vector2(700, 260);
        await game.world.add(obs);
        spawned.add(obs);
      }

      final rock = FallingRock(
        diameter: 54,
        offsetX: 0,
        warningDuration: 0.25,
      );
      await game.world.add(rock);
      await game.ready();

      for (final obs in spawned) {
        for (final child in obs.children.whereType<ShapeHitbox>()) {
          expect(child.collisionType, equals(CollisionType.inactive));
        }
      }
      expect(rock.hurtbox.collisionType, equals(CollisionType.inactive));

      // Advance past entrance & warning duration.
      for (int i = 0; i < 40; i++) {
        game.update(1 / 120);
      }

      for (final obs in spawned) {
        for (final child in obs.children.whereType<ShapeHitbox>()) {
          expect(
            child.collisionType,
            equals(CollisionType.passive),
            reason: '${obs.type} must stay passive to skip O(N^2) pairs',
          );
        }
      }
      expect(rock.phase, isNot(equals(RockPhase.warning)));
      expect(rock.hurtbox.collisionType, equals(CollisionType.passive));
    });

    test('ground gaps and player powerup auras render cleanly across all 6 biomes', () async {
      game.startGame(authoredDesert: false);
      game.state = GameState.playing;

      game.ground.gaps.add(
        GroundGap(180, 140, erupts: true)..eruptionTimer = 0.65,
      );
      game.player.shieldTimer = 4.0;
      game.player.magnetTimer = 4.0;
      game.player.giantTimer = 4.0;
      game.player.invincibleTimer = 4.0;

      for (int stage = 0; stage < BiomeManager.biomes.length; stage++) {
        game.biomeManager.reset(startingStage: stage);
        game.update(1 / 120);

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        game.ground.render(canvas);
        game.player.render(canvas);
        game.hud.render(canvas);
        final pic = recorder.endRecording();
        pic.dispose();
      }
    });
  });
}
