// Ignore internal Flame mount helpers in headless resize tests.
// ignore_for_file: invalid_use_of_internal_member
import 'package:dino_run_epochs/components/collectible.dart';
import 'package:dino_run_epochs/components/ground.dart';
import 'package:dino_run_epochs/components/obstacle.dart';
import 'package:dino_run_epochs/components/particle.dart';
import 'package:dino_run_epochs/components/platform_block.dart';
import 'package:dino_run_epochs/components/player.dart';
import 'package:dino_run_epochs/components/ui/adventure_panels.dart';
import 'package:dino_run_epochs/components/ui/adventure_theme.dart';
import 'package:dino_run_epochs/components/ui/combo_display.dart';
import 'package:dino_run_epochs/components/ui/hud.dart';
import 'package:dino_run_epochs/components/ui/main_menu_overlay.dart';
import 'package:dino_run_epochs/components/ui/milestone_overlay.dart';
import 'package:dino_run_epochs/components/ui/pause_menu.dart';
import 'package:dino_run_epochs/components/ui/run_results.dart';
import 'package:dino_run_epochs/components/ui/settings_dialog.dart';
import 'package:dino_run_epochs/components/ui/splash_screen.dart';
import 'package:dino_run_epochs/game/biome_manager.dart';
import 'package:dino_run_epochs/game/dino_game.dart';
import 'package:dino_run_epochs/game/game_state.dart';
import 'package:dino_run_epochs/managers/audio_manager.dart';
import 'package:dino_run_epochs/managers/coin_manager.dart';
import 'package:dino_run_epochs/managers/settings_manager.dart';
import 'package:dino_run_epochs/managers/spawn_manager.dart';
import 'package:dino_run_epochs/managers/speed_manager.dart';
import 'package:dino_run_epochs/skins/new_dino_skin.dart';
import 'package:flame/game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Ground extends Ground {
  @override
  Future<void> onLoad() async {}
}

class _ResizeTestGame extends DinoGame {
  _ResizeTestGame(CoinManager coins) : super(coinManager: coins);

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

  for (final size in [
    const Size(360, 780), // Portrait phone
    const Size(480, 500), // Split-screen / compact foldable
    const Size(673, 841), // Unfolded foldable tablet
    const Size(1024, 1366), // Large tablet portrait
    const Size(1280, 800), // Large tablet landscape
  ]) {
    testWidgets('Menus, overlays, and Workshop adapt cleanly to $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({'dino_coins': 1200});
      final coins = CoinManager();
      await coins.load();
      await tester.runAsync(NewDinoSkin.preload);

      final game = DinoGame(coinManager: coins);
      game.player = Player()..skin = NewDinoSkin();
      game.biomeManager = BiomeManager();

      Widget app(Widget body) => MaterialApp(
        theme: AdventureTheme.data,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.25),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          ),
          child: child!,
        ),
        home: Scaffold(body: body),
      );

      await tester.pumpWidget(app(const SplashArtwork(progress: 0.65)));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(app(MainMenuOverlay(game: game)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Workshop'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AdventureWardrobe), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Coats'));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Carts'));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Close panel'));
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.text('Upgrades'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AdventureUpgrades), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close panel'));
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.text('Journal'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AdventureJournal), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close panel'));
      await tester.pump(const Duration(milliseconds: 350));

      await tester.pumpWidget(app(SettingsDialog(onClose: () {}, stage: 2)));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(app(PauseMenu(game: game)));
      await tester.pump();
      expect(tester.takeException(), isNull);

      game.score = 420;
      await tester.pumpWidget(app(RunResults(game: game)));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await coins.forceSave();
    });
  }

  test('DinoGame keeps ground entities and space player aligned on resize', () async {
    AudioManager.setVolume(0);
    SharedPreferences.setMockInitialValues({});
    await SettingsManager.setVibrationEnabled(false);
    final coins = CoinManager();
    await coins.load();
    await NewDinoSkin.preload();

    final game = _ResizeTestGame(coins)..onGameResize(Vector2(640, 360));
    await game.load();
    game.mount();
    await game.ready();
    game.state = GameState.playing;
    game.spawnManager.obstacleTimer = 999;
    game.spawnManager.coinTimer = 999;
    game.player.position.y =
        game.ground.groundY - game.player.size.y * game.player.scale.y;

    final baseGroundY = game.ground.groundY;
    final rock = Obstacle(type: ObstacleType.rock, speed: 200)
      ..size = Vector2(58, 48)
      ..position = Vector2(300, baseGroundY - 48);
    game.spawnManager.registerGroundHazard(rock);

    final platform = PlatformBlock(
      position: Vector2(420, baseGroundY - 125),
      size: Vector2(140, 24),
    );
    game.spawnManager.registerPlatform(platform);

    final crate = RelicCrate(position: Vector2(460, baseGroundY - 175), seed: 1);
    game.spawnManager.registerQuestionBlock(crate);

    game.spawnManager.startCartLane();
    await game.ready();
    game.update(0.016);

    final cartPickup = game.world.children.whereType<Collectible>().first;
    final cartOffsetFromGround = cartPickup.position.y - game.ground.groundY;

    for (final nextSize in [
      Vector2(390, 844), // Portrait phone
      Vector2(500, 520), // Compact foldable
      Vector2(1024, 1366), // Portrait tablet
      Vector2(844, 390), // Back to landscape
    ]) {
      game.onGameResize(nextSize);
      final expectedGround = game.ground.groundY;
      expect(
        game.player.position.y + game.player.size.y * game.player.scale.y,
        closeTo(expectedGround, 0.05),
      );
      expect(rock.position.y, closeTo(expectedGround - 48, 0.05));
      expect(platform.position.y, closeTo(expectedGround - 125, 0.05));
      expect(crate.position.y, closeTo(expectedGround - 175, 0.05));
      expect(
        cartPickup.position.y,
        closeTo(expectedGround + cartOffsetFromGround, 0.05),
      );
    }

    // Space mode clamping when rotating from tall portrait to wide short landscape
    game.enterSpaceMode();
    game.onGameResize(Vector2(390, 844));
    game.player.position.y = game.size.y - 140;
    game.onGameResize(Vector2(844, 390));
    expect(game.player.position.y, inInclusiveRange(20.0, game.size.y - 25.0));

    await coins.forceSave();
    game.onRemove();
  });
}
