import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dino_run_epochs/game/biome_manager.dart';
import 'package:dino_run_epochs/game/dino_game.dart';
import 'package:dino_run_epochs/components/ui/adventure_panels.dart';
import 'package:dino_run_epochs/managers/coin_manager.dart';
import 'package:dino_run_epochs/skins/cart_skins.dart';
import 'package:dino_run_epochs/skins/cosmetics.dart';
import 'package:dino_run_epochs/skins/dino_coats.dart';
import 'package:dino_run_epochs/skins/dino_motion.dart';
import 'package:dino_run_epochs/skins/new_dino_skin.dart';
import 'package:dino_run_epochs/utils/cart_art.dart';
import 'package:flame/flame.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ui.Image> _makeSyntheticImage(
  int w,
  int h,
  List<int> rgba,
) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    Uint8List.fromList(rgba),
    w,
    h,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Verlet cloth ribbons preserve segments under sprint, jump, and idle wind', () {
    final motion = DinoMotion();
    for (int i = 0; i < 60; i++) {
      motion.update(
        1 / 60,
        speed: 420,
        velocityY: i < 20 ? -360 : 280,
        grounded: false,
        idle: false,
      );
    }

    for (final ribbon in [
      motion.scarfCloth,
      motion.capeUpperCloth,
      motion.capeLowerCloth,
    ]) {
      for (int i = 1; i < ribbon.nodes.length; i++) {
        final dist = (ribbon.nodes[i] - ribbon.nodes[i - 1]).distance;
        expect(dist.isFinite, isTrue);
        expect(dist, closeTo(ribbon.segmentLength, 0.8));
      }
      // Fast right-running speed blows ribbon trailing nodes cleanly to the left (-X).
      expect(ribbon.nodes.last.dx, lessThan(ribbon.nodes.first.dx));
    }

    // Check spring kicks on jump and damage settle cleanly without divergence.
    motion.jump(doubleJump: true);
    expect(motion.hatSpring.velocity, lessThan(-2.0));
    motion.hit();
    expect(motion.hatSpring.velocity, greaterThan(0.0));
    for (int i = 0; i < 90; i++) {
      motion.update(1 / 60, speed: 0, velocityY: 0, grounded: true, idle: true);
    }
    expect(motion.hatSpring.value.abs(), lessThan(0.5));
    expect(motion.packSpring.value.abs(), lessThan(0.5));
  });

  test('Cosmetics catalog & Verlet meshes draw cleanly in both static & live states', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final motion = DinoMotion();
    motion.update(0.12, speed: 350, velocityY: -120, grounded: false);

    for (final item in CosmeticCatalog.items) {
      drawCosmetic(canvas, const Size(100, 120), const CosmeticFit(), item);
      drawCosmetic(
        canvas,
        const Size(100, 120),
        const CosmeticFit(),
        item,
        motion: motion,
      );
    }
    final pic = recorder.endRecording();
    final img = await pic.toImage(100, 120);
    expect(img.width, 100);
    pic.dispose();
    img.dispose();
  });

  test('DinoCoat palette remapper transforms yellow scales cleanly & keeps whites/ink pure', () async {
    const sunnyYellow = Color(0xFFFFE917);
    const fangWhite = Color(0xFFFFFFFF);
    const inkOutline = Color(0xFF3B2414);
    const blush = Color(0xFFF09888);

    final frost = DinoCoatCatalog.find('frost_blue')!;
    final frostSkin = frost.remapColor(sunnyYellow);
    // Blue channel clearly leads red on frost scales.
    expect(frostSkin.b, greaterThan(frostSkin.r * 1.4));
    expect(frost.remapColor(fangWhite), fangWhite);
    expect(frost.remapColor(inkOutline), inkOutline);
    expect(frost.remapColor(blush), blush);

    // 2x1 premultiplied RGBA synthetic check: yellow pixel + transparent pixel.
    final src = await _makeSyntheticImage(2, 1, [
      255, 233, 23, 255, // sunny yellow scale
      0, 0, 0, 0, // transparent void
    ]);
    final baked = await frost.bakeRigImage(src);
    final out = (await baked.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    expect(out.getUint8(3), 255);
    expect(out.getUint8(2), greaterThan(out.getUint8(0))); // blue > red
    expect(out.getUint8(7), 0); // alpha 0 preserved
    src.dispose();
    baked.dispose();
  });

  test('CoinManager purchases, persists, and equips coats safely', () async {
    SharedPreferences.setMockInitialValues({'dino_coins': 500});
    final wallet = CoinManager();
    await wallet.load();
    expect(wallet.equippedCoat, 'sunny_gold');
    expect(wallet.ownsCoat('sunny_gold'), isTrue);
    expect(wallet.ownsCoat('frost_blue'), isFalse);

    expect(await wallet.equipCoat('frost_blue'), isFalse);
    expect(await wallet.purchaseCoat('frost_blue'), isTrue);
    expect(wallet.ownsCoat('frost_blue'), isTrue);
    expect(await wallet.equipCoat('frost_blue'), isTrue);

    final reloaded = CoinManager();
    await reloaded.load();
    expect(reloaded.ownsCoat('frost_blue'), isTrue);
    expect(reloaded.equippedCoat, 'frost_blue');
  });

  test('NewDinoSkin renders curved tail & baked frost coat pixels cleanly', () async {
    await Flame.images.load('new_dino_rig.png');
    await NewDinoSkin.preload(coatId: 'frost_blue');
    final dino = NewDinoSkin()..coatId = 'frost_blue';
    dino.motion.update(0.25, speed: 380, velocityY: 0, grounded: true);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    dino.renderCharacter(canvas, const Size(120, 144), 0);
    final pic = recorder.endRecording();
    final img = await pic.toImage(120, 144);
    final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    int coolScalePixels = 0;
    for (int i = 0; i < bytes.lengthInBytes; i += 4) {
      final a = bytes.getUint8(i + 3);
      if (a > 200) {
        final r = bytes.getUint8(i);
        final b = bytes.getUint8(i + 2);
        if (b > r + 40) coolScalePixels++;
      }
    }
    expect(coolScalePixels, greaterThan(150));
    pic.dispose();
    img.dispose();
  });

  testWidgets('Wardrobe Coats tab lets players unlock and equip coats smoothly', (tester) async {
    tester.view.physicalSize = const Size(800, 500);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({'dino_coins': 600});
    await tester.runAsync(() => NewDinoSkin.preload(coatId: 'frost_blue'));
    final wallet = CoinManager();
    await wallet.load();
    final game = DinoGame(coinManager: wallet)..biomeManager = BiomeManager();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdventureWardrobe(game: game)),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Coats'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Glacial Frost'), findsOneWidget);
    await tester.tap(find.text('Glacial Frost'));
    await tester.pump();
    await tester.tap(find.textContaining('Unlock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(game.coinManager.ownsCoat('frost_blue'), isTrue);
    expect(game.coinManager.equippedCoat, 'frost_blue');
    expect(find.text('Equipped'), findsOneWidget);
  });

  test('Distinct vehicle types render cleanly and hovercraft/loco catalog resolves', () async {
    expect(CartSkinCatalog.items.length, greaterThanOrEqualTo(5));
    expect(CartSkinCatalog.find('dino_hovercraft'), isNotNull);
    expect(CartSkinCatalog.find('steam_loco'), isNotNull);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final cart in CartSkinCatalog.items) {
      CartArt.rear(canvas, skinId: cart.id);
      CartArt.front(canvas, charges: 3, distance: 42, skinId: cart.id);
    }
    final pic = recorder.endRecording();
    final img = await pic.toImage(120, 60);
    expect(img.width, 120);
    pic.dispose();
    img.dispose();
  });

  test('Space mode enters horizontal Superman flight & updates DinoMotion pose', () async {
    final motion = DinoMotion();
    for (int i = 0; i < 40; i++) {
      motion.update(
        1 / 60,
        speed: 360,
        velocityY: -140,
        grounded: false,
        space: true,
      );
    }
    expect(motion.spaceMix, greaterThan(0.85));
    expect(motion.supermanBodyAngle, greaterThan(0.9));
    expect(motion.headAngle, lessThan(-0.5));

    await Flame.images.load('new_dino_rig.png');
    await NewDinoSkin.preload();
    final dino = NewDinoSkin()..motion = motion;
    final recorder = ui.PictureRecorder();
    dino.renderCharacter(Canvas(recorder), const Size(120, 144), 0);
    final pic = recorder.endRecording();
    final img = await pic.toImage(120, 144);
    expect(img.width, 120);
    pic.dispose();
    img.dispose();
  });
}
