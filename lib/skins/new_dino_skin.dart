import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:flame/flame.dart';
import 'cosmetics.dart';
import 'dino_coats.dart';
import 'dino_motion.dart';
import 'dino_shoe.dart';
import 'skin.dart';

/// Painted cutout rig with continuous gait, two-bone legs and bone attachments.
class NewDinoSkin extends CharacterSkin {
  DinoMotion motion = DinoMotion();
  double _blinkMix = 0;
  @override
  String get id => 'new_dino';
  @override
  String get displayName => 'Dino';
  @override
  String get description =>
      'A sunny little explorer. Make every epoch your own.';
  @override
  int get price => 0;
  @override
  Color get primaryColor => _coat.primaryColor;
  @override
  bool get hasArticulatedMotion => true;
  @override
  CosmeticFit get cosmeticFit => const CosmeticFit(
    head: Offset(.60, .16),
    neck: Offset(.60, .53),
    back: Offset(.37, .64),
    scale: .88,
  );

  static final Map<String, Image> _coatRigImages = {};
  static final Map<String, Image> _coatDressedTorsoImages = {};
  static final Map<String, Image> _coatMouthCoverImages = {};
  static final Map<String, _CoatLegPalette> _coatLegPalettes = {};
  static final Map<String, Future<void>> _coatBakePending = {};
  static const Rect _mouthPatchRect = Rect.fromLTWH(64.5, 45.2, 22.0, 12.2);
  static final Picture _starterBandanaPic = _recordStarterBandana();
  static final Picture _headCastShadowPic = _recordHeadCastShadow();
  static final Picture _armCastShadowPic = _recordArmCastShadow();
  static final Paint _expressionPaint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.high;
  static final Path _expressionPath = Path();
  static final Path _eyelidClipPath = Path()
    ..addOval(const Rect.fromLTWH(55.2, 25.0, 17.8, 18.0));

  DinoCoat get _coat =>
      DinoCoatCatalog.find(coatId) ?? DinoCoatCatalog.fallback;

  /// Only switches vector legs/tints to a coat once its rig sheet is baked so
  /// legs never turn frost/nebula colored before the head and torso finish.
  DinoCoat get _renderCoat {
    final target = _coat;
    if (target.isDefault || isCoatBaked(target.id)) return target;
    if (!_coatBakePending.containsKey(target.id) && hasCachedRig) {
      unawaited(ensureCoatBaked(target.id));
    }
    return DinoCoatCatalog.fallback;
  }

  Image? _activeRigImage() {
    final coat = _renderCoat;
    final baked = _coatRigImages[coat.id];
    if (baked != null) return baked;
    final defaultImg = _coatRigImages['sunny_gold'];
    if (defaultImg != null) return defaultImg;
    try {
      return Flame.images.fromCache('new_dino_rig.png');
    } catch (_) {
      return null;
    }
  }

  static Future<void> preload({String coatId = 'sunny_gold'}) async {
    await Flame.images.load('new_dino_rig.png');
    await ensureCoatBaked('sunny_gold');
    if (coatId != 'sunny_gold') {
      await ensureCoatBaked(coatId);
    }
  }

  static Future<void> ensureCoatBaked(String coatId) {
    final coat = DinoCoatCatalog.find(coatId) ?? DinoCoatCatalog.fallback;
    if (isCoatBaked(coat.id)) {
      return Future.value();
    }
    return _coatBakePending[coat.id] ??= _bakeCoat(coat);
  }

  static bool isCoatBaked(String coatId) =>
      _coatDressedTorsoImages.containsKey(coatId) &&
      _coatMouthCoverImages.containsKey(coatId) &&
      _coatRigImages.containsKey(coatId);

  static bool get hasCachedRig {
    try {
      Flame.images.fromCache('new_dino_rig.png');
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _bakeCoat(DinoCoat coat) async {
    try {
      Image? baseRig;
      try {
        baseRig = Flame.images.fromCache('new_dino_rig.png');
      } catch (_) {
        baseRig = await Flame.images.load('new_dino_rig.png');
      }
      final bakedRig = coat.isDefault
          ? baseRig
          : await coat.bakeRigImage(baseRig);
      _coatRigImages[coat.id] = bakedRig;

      if (!_coatDressedTorsoImages.containsKey(coat.id)) {
        // Bake at 8x (360x352) to preserve the full 379x380 atlas detail and
        // keep vector vest/belt edges crisp on high-DPI & main-menu hero sizes.
        const scale = 8.0;
        final recorder = PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.save();
        canvas.scale(scale, scale);
        canvas.translate(-35, -53);
        canvas.drawImageRect(
          bakedRig,
          _regions[1],
          const Rect.fromLTWH(35, 53, 45, 44),
          Paint()
            ..filterQuality = FilterQuality.high
            ..isAntiAlias = true,
        );
        _drawDefaultCostume(canvas, 0, 0);
        canvas.restore();
        final picture = recorder.endRecording();
        try {
          _coatDressedTorsoImages[coat.id] = await picture.toImage(
            (45 * scale).round(),
            (44 * scale).round(),
          );
        } finally {
          picture.dispose();
        }
      }
      if (!_coatMouthCoverImages.containsKey(coat.id)) {
        // Pre-bake feathered skin patch matching cheek/chin shading around
        // the smile & tooth (x=66..85, y=46..56) so yawns/grimaces match every coat.
        const scale = 8.0;
        final recorder = PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.save();
        canvas.scale(scale, scale);
        canvas.translate(-_mouthPatchRect.left, -_mouthPatchRect.top);
        final skinShader = Gradient.linear(
          const Offset(74, 45.8),
          const Offset(76, 57.2),
          [
            coat.remapColor(const Color(0xFFFFE917)),
            coat.remapColor(const Color(0xFFFFDE11)),
            coat.remapColor(const Color(0xFFFFCB0D)),
            coat.remapColor(const Color(0xFFFBB309)),
          ],
          const [0.0, 0.34, 0.70, 1.0],
        );
        final coverPaint = Paint()
          ..shader = skinShader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.85);
        canvas.drawPath(
          Path()
            ..moveTo(66.0, 47.0)
            ..quadraticBezierTo(75.5, 53.9, 84.4, 49.5),
          Paint()
            ..shader = skinShader
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 5.0
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.85),
        );
        canvas.drawOval(
          const Rect.fromLTWH(71.4, 49.0, 8.2, 7.8),
          coverPaint,
        );
        canvas.restore();
        final picture = recorder.endRecording();
        try {
          _coatMouthCoverImages[coat.id] = await picture.toImage(
            (_mouthPatchRect.width * scale).round(),
            (_mouthPatchRect.height * scale).round(),
          );
        } finally {
          picture.dispose();
        }
      }
    } finally {
      _coatBakePending.remove(coat.id);
    }
  }

  /// Forces the blink eyelid amount for offline/boot preview frame baking.
  void setBlinkPose(double value) => _blinkMix = value.clamp(0.0, 1.0);

  @override
  void resetMotion() => motion = DinoMotion();
  @override
  void onJump({bool doubleJump = false}) => motion.jump(doubleJump: doubleJump);
  @override
  void onDamage() => motion.hit();
  @override
  void setPowerState({
    bool shield = false,
    bool magnet = false,
    bool giant = false,
  }) {
    motion.power = giant
        ? DinoPowerState.giant
        : magnet
        ? DinoPowerState.magnet
        : shield
        ? DinoPowerState.shield
        : DinoPowerState.none;
  }

  @override
  void advanceMotion(
    double dt, {
    required double speed,
    required double velocityY,
    required bool grounded,
    bool idle = false,
    bool space = false,
    double characterWidth = 80,
  }) {
    super.update(dt);
    _blinkMix = DinoMotion.follow(_blinkMix, isBlinking ? 1 : 0, 55, dt);
    motion.update(
      dt,
      speed: speed,
      velocityY: velocityY,
      grounded: grounded,
      idle: idle,
      space: space,
      characterWidth: characterWidth,
    );
  }

  // Atlas regions measured from the generated transparent art, not equal cells:
  // the head extends across the nominal grid boundary.
  static const _regions = [
    Rect.fromLTWH(0, 48, 490, 386),
    Rect.fromLTWH(508, 55, 379, 380),
    Rect.fromLTWH(921, 111, 409, 318),
    Rect.fromLTWH(1445, 75, 236, 331),
    Rect.fromLTWH(117, 447, 273, 405),
    Rect.fromLTWH(582, 488, 229, 345),
    Rect.fromLTWH(908, 541, 383, 272),
    Rect.fromLTWH(1303, 471, 471, 384),
  ];
  final Paint _paint = Paint()
    ..filterQuality = FilterQuality.high
    ..isAntiAlias = true;

  void _part(
    Canvas canvas,
    int part,
    Rect destination, {
    bool far = false,
    Color? farTint,
  }) {
    final rig = _activeRigImage();
    if (rig == null) return;
    _paint.colorFilter = far
        ? ColorFilter.mode(farTint ?? _renderCoat.farTint, BlendMode.modulate)
        : null;
    canvas.drawImageRect(
      rig,
      _regions[part],
      destination,
      _paint,
    );
  }

  void _leg(Canvas c, bool far) {
    final hip = Offset(far ? 63 : 55, 89 + motion.bodyY);
    final ankle = motion.foot(far) - const Offset(0, 8);
    // Keep resting knees gently upright so legs enter the sneaker cuffs cleanly,
    // while scaling smoothly for full athletic knee bend during running strides.
    final segLen = math.max(9.5, (ankle - hip).distance * 0.56);
    final knee = DinoMotion.knee(hip, ankle, segLen, segLen);
    final upper = knee - hip;
    final lower = ankle - knee;
    Offset normal(Offset direction) =>
        Offset(-direction.dy, direction.dx) / direction.distance;
    final n1 = normal(upper), n2 = normal(lower);
    final middle = (n1 + n2) / (n1 + n2).distance;
    final rootRadius = far ? 5.8 : 6.6;
    final kneeRadius = far ? 4.4 : 5.0;
    final a = hip + n1 * rootRadius, b = knee + middle * kneeRadius;
    final f = knee - middle * kneeRadius, g = hip - n1 * rootRadius;
    final angle = motion.footAngle(far);
    final ankleRadius = far ? 3.5 : 3.8;
    final d = ankle + n2 * ankleRadius, e = ankle - n2 * ankleRadius;
    final cap = ankle + lower / lower.distance * ankleRadius * 1.5;
    final legOutline = Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(b.dx, b.dy, d.dx, d.dy)
      ..quadraticBezierTo(cap.dx, cap.dy, e.dx, e.dy)
      ..quadraticBezierTo(f.dx, f.dy, g.dx, g.dy)
      ..quadraticBezierTo(hip.dx, hip.dy - 6, a.dx, a.dy)
      ..close();

    // Sample where the curved back calf and front shin meet the shoe collar
    // height (-3.1 in foot-local space) so the shoe back & rounded top hug the leg.
    final backLocalAtAnkle = DinoShoeMount.toFootLocal(d, ankle, angle);
    final backLocalAtKnee = DinoShoeMount.toFootLocal(b, ankle, angle);
    final frontLocalAtAnkle = DinoShoeMount.toFootLocal(e, ankle, angle);
    final frontLocalAtKnee = DinoShoeMount.toFootLocal(f, ankle, angle);
    double xAtCollar(Offset low, Offset high) {
      final span = high.dy - low.dy;
      if (span.abs() < 0.001) return low.dx;
      final t = ((-3.1 - low.dy) / span).clamp(0.0, 1.0);
      return low.dx + (high.dx - low.dx) * t;
    }

    final mount = DinoShoeMount(
      ankle: ankle,
      footAngle: angle,
      far: far,
      backX: xAtCollar(backLocalAtAnkle, backLocalAtKnee),
      frontX: xAtCollar(frontLocalAtAnkle, frontLocalAtKnee),
    );
    const shoeStyle = DinoShoeStyle.explorer;

    // Back collar pocket behind ankle so the leg enters inside the shoe.
    DinoShoeRenderer.paintBackCollar(c, mount, shoeStyle);

    // Paint leg entering inside the collar pocket.
    final renderCoat = _renderCoat;
    final legPalette = _coatLegPalettes.putIfAbsent(
      renderCoat.id,
      () => _CoatLegPalette.from(renderCoat),
    );
    c.save();
    c.clipPath(legOutline);
    c.drawPath(
      legOutline,
      Paint()
        ..isAntiAlias = true
        ..shader = Gradient.linear(
          Offset(hip.dx + 6, hip.dy - 2),
          Offset(ankle.dx - 5, ankle.dy + 6),
          far ? legPalette.farColors : legPalette.nearColors,
          far ? const [0.0, 0.55, 1.0] : const [0.0, 0.40, 0.78, 1.0],
        ),
    );
    // Soft belly overhang shadow on upper thigh.
    c.drawCircle(
      hip + const Offset(0, -1),
      9.8,
      Paint()
        ..shader = Gradient.radial(
          hip + const Offset(0, -1),
          9.8,
          [
            far ? const Color(0x555E2A04) : const Color(0x456E3204),
            const Color(0x006E3204),
          ],
        ),
    );
    // Soft sunlit highlight along front shin.
    c.drawPath(
      Path()
        ..moveTo(hip.dx + 2.4, hip.dy + 2)
        ..quadraticBezierTo(knee.dx + 2.0, knee.dy, ankle.dx + 1.8, ankle.dy - 1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = far ? 1.5 : 2.1
        ..color = far ? legPalette.farShin : legPalette.nearShin,
    );
    c.restore();

    DinoShoeRenderer.paintShoeBody(c, mount, shoeStyle);
  }

  double get _chestLift =>
      ((0.5 + 0.5 * math.sin(motion.time * 3.2)) * 1.6 +
          motion.stretch * 1.8 +
          motion.yawn * 1.0) *
      (1 - motion.run);

  void _arm(Canvas c, bool far) {
    final swing = math.sin(motion.phase * math.pi * 2 + (far ? math.pi : 0));
    final idleSway =
        (1 - motion.run) *
        (1 - motion.drivingMix) *
        math.sin(motion.time * 3.2 - (far ? 0.6 : 0.0)) *
        .24;
    if (far) {
      // Anchor the true shoulder joint inside the right chest contour so the
      // arm never detaches when swinging forward during jumps, and extend only
      // the lower forearm & paw clear past the vest.
      c.save();
      c.translate(71.2, 65.8 + motion.bodyY - _chestLift * .55);
      final baseFar =
          swing * .42 * motion.run +
          idleSway -
          .24 * (1 - motion.drivingMix) -
          motion.air * .28 -
          motion.damage * .25 -
          motion.drivingMix * .28 -
          motion.yawn * .38 -
          motion.stretch * .75 -
          motion.bounce * .45;
      final flyFar = 0.25 + motion.spacePitch * 0.25;
      c.rotate(baseFar * (1 - motion.spaceMix) + flyFar * motion.spaceMix);
      _part(
        c,
        3,
        const Rect.fromLTWH(-9.7, -5.2, 16.8, 25.8),
        far: true,
        farTint: _renderCoat.farTint,
      );
      c.restore();
      return;
    }
    c.save();
    c.translate(48, 66 + motion.bodyY - _chestLift * .55);
    final baseNear =
        swing * .42 * motion.run +
        idleSway -
        motion.air * .55 -
        motion.damage * .7 -
        motion.drivingMix * 1.3 -
        motion.yawn * 2.1 -
        motion.stretch * 1.45 -
        motion.bounce * .75 -
        (motion.wave * (2.45 + .25 * math.sin(motion.idleTime * 13)) +
            motion.wag * math.sin(motion.idleTime * 12) * .35);
    final supermanArm =
        -2.85 + motion.spacePitch * 0.35 + math.sin(motion.time * 6.5) * 0.04;
    c.rotate(baseNear * (1 - motion.spaceMix) + supermanArm * motion.spaceMix);
    _part(
      c,
      3,
      const Rect.fromLTWH(-7, -3, 18, 28),
    );
    c.restore();
  }

  @override
  void renderCharacter(
    Canvas canvas,
    Size size,
    int frame, {
    CharacterPose pose = CharacterPose.running,
    void Function(Canvas, Size)? backEquipment,
    void Function(Canvas, Size)? frontEquipment,
  }) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 120);
    // Lower the body over compact legs; ankle targets remain on the floor.
    canvas.translate(0, 8 - motion.drivingMix * 6);
    if (motion.spaceMix > 0.005) {
      canvas.translate(55, 68 + motion.spaceMix * 2);
      canvas.rotate(motion.supermanBodyAngle);
      canvas.translate(-55, -68);
    }
    // Rear-to-front layering keeps joints hidden behind the torso.
    if (!motion.driving && motion.drivingMix < .01) {
      canvas.save();
      canvas.translate(45, 82 + motion.bodyY);
      canvas.rotate(motion.tailAngle + motion.drivingMix * .18);
      canvas.scale(1 - motion.drivingMix * .28, 1 - motion.drivingMix * .12);
      _drawCurvedTail(canvas);
      canvas.restore();
    }
    if (backEquipment != null) {
      canvas.save();
      canvas.translate(0, motion.bodyY);
      backEquipment(canvas, const Size(100, 120));
      canvas.restore();
    }
    _leg(canvas, true);
    _arm(canvas, true);
    canvas.save();
    canvas.translate(0, motion.bodyY);
    for (final item in cosmetics.where((i) => i.slot == CosmeticSlot.back)) {
      drawCosmetic(
        canvas,
        const Size(100, 120),
        cosmeticFit,
        item,
        motion: motion,
      );
    }
    canvas.restore();
    _leg(canvas, false);
    final chestLift = _chestLift;
    final torsoRect = Rect.fromLTWH(
      35,
      53 + motion.bodyY - chestLift,
      45,
      44 + chestLift - motion.landing + motion.launch,
    );
    final dressed =
        _coatDressedTorsoImages[_renderCoat.id] ??
        _coatDressedTorsoImages['sunny_gold'];
    if (dressed != null) {
      _paint.colorFilter = null;
      canvas.drawImageRect(
        dressed,
        const Rect.fromLTWH(0, 0, 360, 352),
        torsoRect,
        _paint,
      );
    } else {
      canvas.saveLayer(torsoRect.inflate(2), _workPaint);
      _part(canvas, 1, torsoRect);
      _drawDefaultCostume(
        canvas,
        motion.bodyY - chestLift,
        chestLift - motion.landing + motion.launch,
      );
      canvas.restore();
    }
    _drawStarterBandana(canvas);
    _drawHeadCastShadow(canvas);
    canvas.save();
    canvas.translate(58, 54 + motion.headY);
    canvas.rotate(motion.headAngle);
    canvas.translate(-58, -54);
    _part(canvas, 0, const Rect.fromLTWH(18, 1, 80, 64));

    // Keep the head silhouette and cheek blush fixed while only the eyelid closes.
    final eyelid = math.max(_blinkMix, motion.yawn);
    if (eyelid > .001) {
      canvas.save();
      canvas.clipPath(_eyelidClipPath);
      _paint.color = Color.fromRGBO(255, 255, 255, (eyelid * 2.5).clamp(0.0, 1.0));
      _part(canvas, 7, const Rect.fromLTWH(18, 1, 80, 64));
      _paint.color = const Color(0xFFFFFFFF);
      canvas.restore();
    }
    _expression(canvas);
    for (final item in cosmetics.where((i) => i.slot == CosmeticSlot.head)) {
      canvas.save();
      canvas.translate(60, 19.2);
      canvas.rotate(motion.accessoryLag * .25);
      canvas.translate(-60, -19.2);
      drawCosmetic(
        canvas,
        const Size(100, 120),
        cosmeticFit,
        item,
        motion: motion,
      );
      canvas.restore();
    }
    canvas.restore();
    canvas.save();
    canvas.translate(0, motion.bodyY - chestLift * .75);
    for (final item in cosmetics.where((i) => i.slot == CosmeticSlot.neck)) {
      canvas.save();
      canvas.translate(60, 63.6);
      canvas.rotate(motion.accessoryLag * .4);
      canvas.translate(-60, -63.6);
      drawCosmetic(
        canvas,
        const Size(100, 120),
        cosmeticFit,
        item,
        motion: motion,
      );
      canvas.restore();
    }
    canvas.restore();
    if (frontEquipment != null) {
      canvas.save();
      canvas.translate(0, motion.bodyY - chestLift * .35);
      frontEquipment(canvas, const Size(100, 120));
      canvas.restore();
    }
    _drawArmCastShadow(canvas);
    // The front arm and hand always sit above neckwear, including when raised
    // across the scarf during a yawn or greeting.
    _arm(canvas, false);
    canvas.restore();
  }

  static final Paint _workPaint = Paint();

  /// Renders Dino's built-in 3D explorer vest, stitched utility belt, and
  /// gold compass buckle masked via `srcATop` onto the torso silhouette so
  /// the costume wraps 100% flush around every curve with zero edge gap.
  static void _drawDefaultCostume(Canvas canvas, double dy, double squash) {
    final p = Paint()..blendMode = BlendMode.srcATop;

    // Subtle tail-junction ambient occlusion on the lower left hip.
    canvas.drawOval(
      Rect.fromLTWH(31, 70 + dy, 16, 22),
      p
        ..shader = Gradient.radial(
          Offset(36, 81 + dy),
          12,
          [const Color(0x445E2B04), const Color(0x005E2B04)],
        ),
    );
    p.shader = null;

    // 3D open-front forest-teal Explorer Vest hugging both shoulders and flanks
    // all the way past the outer contour (`32..83`), clipped cleanly by srcATop.
    final leftPanel = Path()
      ..moveTo(32, 52 + dy)
      ..lineTo(57.2, 52 + dy)
      ..quadraticBezierTo(51.5, 68 + dy, 51, 86 + dy + squash * .6)
      ..lineTo(32, 86 + dy + squash * .6)
      ..close();
    final rightPanel = Path()
      ..moveTo(67.2, 52 + dy)
      ..lineTo(83, 52 + dy)
      ..lineTo(83, 86 + dy + squash * .6)
      ..lineTo(72, 86 + dy + squash * .6)
      ..quadraticBezierTo(72.5, 68 + dy, 67.2, 52 + dy)
      ..close();

    // Soft cast shadow from vest lapels onto Dino's cream belly.
    canvas.save();
    canvas.translate(1.2, 1.4);
    final lapelShadow = Paint()
      ..blendMode = BlendMode.srcATop
      ..color = const Color(0x385A2B08)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4);
    canvas.drawPath(leftPanel, lapelShadow);
    canvas.drawPath(rightPanel, lapelShadow);
    canvas.restore();

    // Horizontal cylindrical 3D wrap shading darkens the far outer flanks so
    // the vest visibly curves around Dino's body.
    canvas.drawPath(
      leftPanel,
      p
        ..color = const Color(0xFFFFFFFF)
        ..shader = Gradient.linear(
          Offset(35, 68 + dy),
          Offset(56, 68 + dy),
          const [Color(0xFF07312E), Color(0xFF157F74), Color(0xFF2FA897)],
          const [0, .45, 1],
        ),
    );
    canvas.drawPath(
      rightPanel,
      p
        ..color = const Color(0xFFFFFFFF)
        ..shader = Gradient.linear(
          Offset(68, 68 + dy),
          Offset(80, 68 + dy),
          const [Color(0xFF289F8F), Color(0xFF13796E), Color(0xFF07312E)],
          const [0, .55, 1],
        ),
    );
    p.shader = null;

    // Gold braided trim & 3D brass lapel buttons.
    final trim = Paint()
      ..blendMode = BlendMode.srcATop
      ..color = const Color(0xFFF6CB65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(57, 54.5 + dy)
        ..quadraticBezierTo(51.5, 68.5 + dy, 51, 84.5 + dy + squash * .6),
      trim,
    );
    canvas.drawPath(
      Path()
        ..moveTo(67.6, 54.5 + dy)
        ..quadraticBezierTo(72.5, 68 + dy, 72.2, 84.5 + dy + squash * .6),
      trim,
    );
    for (final pos in [Offset(46.5, 69 + dy), Offset(46.5, 77 + dy)]) {
      canvas.drawCircle(
        pos + const Offset(.4, .7),
        1.7,
        Paint()
          ..blendMode = BlendMode.srcATop
          ..color = const Color(0x55082622),
      );
      canvas.drawCircle(
        pos,
        1.6,
        Paint()
          ..blendMode = BlendMode.srcATop
          ..shader = Gradient.radial(
            pos - const Offset(.5, .5),
            2.1,
            const [Color(0xFFFFF3BA), Color(0xFFF2B642), Color(0xFF8C5A14)],
            const [0, .55, 1],
          ),
      );
    }

    // 3D curved leather utility belt wrapping completely around both flanks.
    final beltY = 82.0 + dy + squash * .72;
    final beltPath = Path()
      ..moveTo(32, beltY - 1.2)
      ..quadraticBezierTo(59, beltY + 4.8, 83, beltY - 1.5)
      ..lineTo(83, beltY + 5.6)
      ..quadraticBezierTo(59, beltY + 11.4, 32, beltY + 5.8)
      ..close();
    canvas.drawPath(
      beltPath.shift(const Offset(0, 1.5)),
      Paint()
        ..blendMode = BlendMode.srcATop
        ..color = const Color(0x3D471F04)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
    );
    canvas.drawPath(
      beltPath,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = Gradient.linear(
          Offset(35, beltY + 4),
          Offset(80, beltY + 4),
          const [
            Color(0xFF3E1D0A),
            Color(0xFF8E562C),
            Color(0xFFA86A3A),
            Color(0xFF724120),
            Color(0xFF3A1A08),
          ],
          const [0, .25, .55, .8, 1],
        ),
    );
    canvas.drawPath(
      Path()
        ..moveTo(32, beltY)
        ..quadraticBezierTo(59, beltY + 5.8, 83, beltY - .3),
      Paint()
        ..blendMode = BlendMode.srcATop
        ..color = const Color(0x66FFCE8A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9,
    );

    // 3D beveled Gold Compass/Paw belt buckle at front-center.
    final bx = 61.5, by = beltY + 5.2;
    final buckle = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(bx, by), width: 10.5, height: 8.4),
      const Radius.circular(2.6),
    );
    canvas.drawRRect(
      buckle.shift(const Offset(.5, 1.1)),
      Paint()
        ..blendMode = BlendMode.srcATop
        ..color = const Color(0x552B1304)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8),
    );
    canvas.drawRRect(
      buckle,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = Gradient.linear(
          Offset(bx - 5, by - 4),
          Offset(bx + 5, by + 4),
          const [Color(0xFFFFF2AD), Color(0xFFF5BC45), Color(0xFF965E15)],
          const [0, .5, 1],
        ),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(bx, by), width: 5.5, height: 4.0),
        const Radius.circular(1.3),
      ),
      Paint()
        ..blendMode = BlendMode.srcATop
        ..color = const Color(0xFF157A70),
    );
  }

  static const int _tailCols = 6;
  static const int _tailVertCount = (_tailCols + 1) * 2;
  static final Float32List _tailPositions = Float32List(_tailVertCount * 2);
  static final Float32List _tailTexCoords = _buildTailTexCoords();
  static final Uint16List _tailIndices = _buildTailIndices();
  static final Float64List _identityMatrix4 = Float64List.fromList([
    1, 0, 0, 0,
    0, 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ]);
  static Image? _cachedTailRig;
  static ImageShader? _cachedTailShader;
  static final Paint _tailPaint = Paint()
    ..filterQuality = FilterQuality.high
    ..isAntiAlias = true;

  static Float32List _buildTailTexCoords() {
    final out = Float32List(_tailVertCount * 2);
    for (int c = 0; c <= _tailCols; c++) {
      final u = c / _tailCols;
      // _regions[2] is Rect.fromLTWH(921, 111, 409, 318): right edge (1330) is hip root.
      final tx = 1329.5 - u * 408.0;
      final idx = c * 4;
      out[idx] = tx;
      out[idx + 1] = 111.5;
      out[idx + 2] = tx;
      out[idx + 3] = 428.5;
    }
    return out;
  }

  static Uint16List _buildTailIndices() {
    final out = Uint16List(_tailCols * 6);
    for (int c = 0; c < _tailCols; c++) {
      final i = c * 2;
      final base = c * 6;
      out[base] = i;
      out[base + 1] = i + 1;
      out[base + 2] = i + 2;
      out[base + 3] = i + 2;
      out[base + 4] = i + 1;
      out[base + 5] = i + 3;
    }
    return out;
  }

  void _drawCurvedTail(Canvas canvas) {
    final rig = _activeRigImage();
    if (rig == null) {
      _part(canvas, 2, const Rect.fromLTWH(-43, -15, 48, 31));
      return;
    }
    if (!identical(_cachedTailRig, rig)) {
      _cachedTailRig = rig;
      _cachedTailShader = ImageShader(
        rig,
        TileMode.clamp,
        TileMode.clamp,
        _identityMatrix4,
        filterQuality: FilterQuality.high,
      );
    }
    for (int c = 0; c <= _tailCols; c++) {
      final u = c / _tailCols;
      final u2 = u * u;
      final wave = math.sin(motion.time * 4.2 - u * 2.4) *
          (0.95 + motion.wag * 3.4);
      final stride = math.sin(motion.phase * math.pi * 4 - u * 2.7) *
          3.2 *
          motion.run;
      final airBend = -motion.accessoryLag * 14.0;
      final bendY = (wave + stride + airBend) * u2;
      final tiltSin = math.sin((bendY / 42.0).clamp(-0.32, 0.32));
      final cx = 5.0 - u * 48.0 + u2 * (bendY.abs() * 0.14);
      final cy = 0.5 + bendY;
      final idx = c * 4;
      _tailPositions[idx] = cx + 15.5 * tiltSin;
      _tailPositions[idx + 1] = cy - 15.5;
      _tailPositions[idx + 2] = cx - 15.5 * tiltSin;
      _tailPositions[idx + 3] = cy + 15.5;
    }
    final vertices = Vertices.raw(
      VertexMode.triangles,
      _tailPositions,
      textureCoordinates: _tailTexCoords,
      indices: _tailIndices,
    );
    _tailPaint
      ..shader = _cachedTailShader
      ..color = _paint.color
      ..colorFilter = _paint.colorFilter;
    canvas.drawVertices(vertices, BlendMode.srcOver, _tailPaint);
  }

  /// Starter Crimson Trail Bandana at the collar unless a Neck cosmetic overrides it.
  void _drawStarterBandana(Canvas canvas) {
    if (cosmetics.any((c) => c.slot == CosmeticSlot.neck)) return;
    canvas.save();
    canvas.translate(0, motion.bodyY - _chestLift * .75);
    drawVerletRibbon(
      canvas: canvas,
      ribbon: motion.scarfCloth,
      pinAt: const Offset(47.5, 60.5),
      halfWidths: const [2.8, 3.6, 4.4, 3.9, 2.7],
      hi: const Color(0xFFFF7A68),
      mid: const Color(0xFFDD3F34),
      lo: const Color(0xFF9F2323),
      swallowTail: true,
      trimColor: const Color(0x66FFB8AE),
    );
    canvas.drawPicture(_starterBandanaPic);
    canvas.restore();
  }

  static Picture _recordStarterBandana() {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    const ny = 58.0;
    final collar = Path()
      ..moveTo(46, ny - .5)
      ..quadraticBezierTo(60, ny + 4.8, 72.5, ny - .5)
      ..quadraticBezierTo(73.5, ny + 4.8, 62, ny + 7.6)
      ..quadraticBezierTo(47.5, ny + 6.2, 45.5, ny + 3.2)
      ..close();
    canvas.drawPath(
      collar.shift(const Offset(0, 1.4)),
      Paint()..color = const Color(0x2E451208),
    );
    canvas.drawPath(
      collar,
      Paint()
        ..shader = Gradient.linear(
          const Offset(46, ny),
          const Offset(72, ny + 7),
          const [Color(0xFFFF725E), Color(0xFFDD3F34), Color(0xFF9F2323)],
          const [0, .55, 1],
        ),
    );
    final bib = Path()
      ..moveTo(56, ny + 4.6)
      ..lineTo(68.2, ny + 4.2)
      ..lineTo(62.8, ny + 14.0)
      ..close();
    canvas.drawPath(
      bib,
      Paint()
        ..shader = Gradient.linear(
          const Offset(56, ny + 4),
          const Offset(67, ny + 14),
          const [Color(0xFFF35B4C), Color(0xFFB32C2C)],
        ),
    );
    canvas.drawPath(
      Path()
        ..moveTo(49, ny + 1)
        ..quadraticBezierTo(60, ny + 5.2, 70, ny + .8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x88FFB8AE),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(62.2, ny + 5.2), width: 6.2, height: 4.8),
      Paint()
        ..shader = Gradient.radial(
          const Offset(61.0, ny + 4.2),
          3.8,
          const [Color(0xFFFF8876), Color(0xFFD13430), Color(0xFF8C1C1C)],
          const [0, .55, 1],
        ),
    );
    return recorder.endRecording();
  }

  /// Dynamic 3D ambient shadow cast by the head onto Dino's chest and collar.
  void _drawHeadCastShadow(Canvas canvas) {
    final cy = 62.5 + motion.headY * .65 + motion.bodyY * .35;
    canvas.save();
    canvas.translate(60, cy);
    canvas.drawPicture(_headCastShadowPic);
    canvas.restore();
  }

  static Picture _recordHeadCastShadow() {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 32, height: 11),
      Paint()
        ..shader = Gradient.radial(
          const Offset(0, -1),
          17,
          const [Color(0x524A1E04), Color(0x224A1E04), Color(0x004A1E04)],
          const [0, .55, 1],
        ),
    );
    return recorder.endRecording();
  }

  /// Soft 3D cast shadow beneath the near arm onto Dino's torso/vest.
  void _drawArmCastShadow(Canvas canvas) {
    if (motion.yawn > .15 || motion.wave > .15) return;
    final swing = math.sin(motion.phase * math.pi * 2);
    canvas.save();
    canvas.translate(50, 74 + motion.bodyY);
    canvas.rotate(swing * .42 * motion.run);
    canvas.drawPicture(_armCastShadowPic);
    canvas.restore();
  }

  static Picture _recordArmCastShadow() {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawOval(
      const Rect.fromLTWH(-4, -1, 13, 21),
      Paint()
        ..shader = Gradient.radial(
          const Offset(2.5, 9),
          11,
          const [Color(0x38502306), Color(0x00502306)],
        ),
    );
    return recorder.endRecording();
  }

  void _drawMouthSkinCover(Canvas canvas, double mix) {
    final coat = _renderCoat;
    final coverImg =
        _coatMouthCoverImages[coat.id] ?? _coatMouthCoverImages['sunny_gold'];
    if (coverImg != null) {
      _expressionPaint
        ..style = PaintingStyle.fill
        ..shader = null
        ..color = Color.fromRGBO(255, 255, 255, mix);
      canvas.drawImageRect(
        coverImg,
        Rect.fromLTWH(0, 0, coverImg.width.toDouble(), coverImg.height.toDouble()),
        _mouthPatchRect,
        _expressionPaint,
      );
      _expressionPaint.color = const Color(0xFFFFFFFF);
      return;
    }
    _expressionPaint
      ..style = PaintingStyle.fill
      ..shader = Gradient.linear(
        const Offset(74, 46),
        const Offset(76, 56),
        [
          coat.remapColor(const Color(0xFFFFE917)).withValues(alpha: mix),
          coat.remapColor(const Color(0xFFFFDA0F)).withValues(alpha: mix),
          coat.remapColor(const Color(0xFFFBB70A)).withValues(alpha: mix),
        ],
        const [0.0, 0.5, 1.0],
      );
    canvas.drawOval(const Rect.fromLTWH(66.5, 46.5, 18.0, 9.2), _expressionPaint);
    _expressionPaint.shader = null;
  }

  void _expression(Canvas canvas) {
    if (motion.yawn > .01) {
      // Replace the painted smile at its exact atlas pixels with matched skin shading.
      final mix = (motion.yawn * 5).clamp(0.0, 1.0);
      _drawMouthSkinCover(canvas, mix);
      final mouth = Rect.fromCenter(
        center: const Offset(76.2, 51.4),
        width: 8.2 * motion.yawn,
        height: 11.2 * motion.yawn,
      );
      _expressionPaint
        ..shader = null
        ..style = PaintingStyle.fill
        ..color = const Color(0xFF75391C);
      canvas.drawOval(mouth, _expressionPaint);
      _expressionPaint.color = const Color(0xFFEA8B71);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(76.2, mouth.bottom - 1.6),
          width: mouth.width * .62,
          height: mouth.height * .26,
        ),
        _expressionPaint,
      );
      _expressionPaint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = const Color(0xFF9C4E16);
      canvas.drawOval(mouth, _expressionPaint);
      _expressionPaint.style = PaintingStyle.fill;
      return;
    }
    if (motion.damage > .02) {
      final mix = (motion.damage * 4).clamp(0.0, 1.0);
      _drawMouthSkinCover(canvas, mix);
      _expressionPath
        ..reset()
        ..moveTo(70.5, 52.2)
        ..quadraticBezierTo(76.0, 48.6, 82.0, 52.4);
      _expressionPaint
        ..shader = null
        ..color = Color.fromRGBO(114, 65, 33, mix)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(_expressionPath, _expressionPaint);
      _expressionPaint.style = PaintingStyle.fill;
    }
    final eyelid = math.max(_blinkMix, motion.yawn);
    if (eyelid < 0.25) {
      // Subtle lower-iris glint that harmonizes with the painted eye catchlight
      _expressionPaint
        ..shader = null
        ..style = PaintingStyle.fill
        ..color = const Color(0xCCFFFDF2);
      canvas.drawCircle(
        const Offset(67.6, 34.8),
        1.25,
        _expressionPaint,
      );
    }

    final state = motion.state;
    if ((state == DinoAnimationState.idle || state == DinoAnimationState.run) &&
        motion.power == DinoPowerState.none) {
      return;
    }
    _expressionPaint
      ..shader = null
      ..color = const Color(0xFF724121)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final delighted =
        state == DinoAnimationState.doubleJump ||
        state == DinoAnimationState.rocket ||
        motion.power == DinoPowerState.magnet ||
        motion.wag > .25 ||
        motion.bounce > .25;
    _expressionPath
      ..reset()
      ..moveTo(
        57,
        state == DinoAnimationState.damage
            ? 20
            : delighted
            ? 22
            : 24,
      )
      ..quadraticBezierTo(64, delighted ? 17 : 21, 71, 22);
    canvas.drawPath(_expressionPath, _expressionPaint);
    _expressionPaint.style = PaintingStyle.fill;
  }

  @override
  void renderRunning(Canvas canvas, Size size, int animFrame) =>
      renderCharacter(canvas, size, animFrame);
  @override
  void renderJumping(Canvas canvas, Size size, bool isFalling) =>
      renderCharacter(canvas, size, 0);
  @override
  void renderSpace(Canvas canvas, Size size, int animFrame) =>
      renderCharacter(canvas, size, animFrame);
}

class _CoatLegPalette {
  final List<Color> farColors;
  final List<Color> nearColors;
  final Color farShin;
  final Color nearShin;

  const _CoatLegPalette({
    required this.farColors,
    required this.nearColors,
    required this.farShin,
    required this.nearShin,
  });

  factory _CoatLegPalette.from(DinoCoat coat) => _CoatLegPalette(
    farColors: [
      coat.remapColor(const Color(0xFFEBC348)),
      coat.remapColor(const Color(0xFFD59D28)),
      coat.remapColor(const Color(0xFFAF7314)),
    ],
    nearColors: [
      coat.remapColor(const Color(0xFFFFEE46)),
      coat.remapColor(const Color(0xFFFFD818)),
      coat.remapColor(const Color(0xFFF6A713)),
      coat.remapColor(const Color(0xFFD97D0C)),
    ],
    farShin: coat.highlightColor.withValues(alpha: 0.16),
    nearShin: coat.highlightColor.withValues(alpha: 0.27),
  );
}
