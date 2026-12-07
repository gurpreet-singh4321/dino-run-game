import 'dart:math' as math;
import 'dart:ui';

import 'cloth_physics.dart';
import 'dino_motion.dart';

enum CosmeticSlot { head, neck, back }

class CosmeticItem {
  final String id;
  final String name;
  final CosmeticSlot slot;
  final int price;
  const CosmeticItem(this.id, this.name, this.slot, this.price);
}

/// Ownership belongs to the wardrobe, never to a particular character.
class CosmeticCatalog {
  static const items = [
    CosmeticItem('explorer_hat', 'Explorer hat', CosmeticSlot.head, 250),
    CosmeticItem('winter_hat', 'Winter beanie', CosmeticSlot.head, 200),
    CosmeticItem('red_scarf', 'Red scarf', CosmeticSlot.neck, 0),
    CosmeticItem('explorer_pack', 'Trail backpack', CosmeticSlot.back, 300),
    CosmeticItem('leaf_crown', 'Fern crown', CosmeticSlot.head, 150),
    CosmeticItem('aviator_hat', 'Aviator cap', CosmeticSlot.head, 350),
    CosmeticItem('space_helmet', 'Moon explorer', CosmeticSlot.head, 450),
    CosmeticItem('mint_scarf', 'Lagoon scarf', CosmeticSlot.neck, 180),
    CosmeticItem('leaf_cape', 'Forest cape', CosmeticSlot.back, 280),
    CosmeticItem('star_pack', 'Starlight pack', CosmeticSlot.back, 400),
    CosmeticItem('obsidian_crown', 'Ember crown', CosmeticSlot.head, 520),
    CosmeticItem('aurora_scarf', 'Aurora scarf', CosmeticSlot.neck, 320),
    CosmeticItem('crimson_cloak', 'Hero cape', CosmeticSlot.back, 380),
    CosmeticItem('cosmic_cloak', 'Nebula cape', CosmeticSlot.back, 500),
  ];

  static CosmeticItem? find(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }
}

/// Normalized attachment coordinates in the character's drawing bounds.
/// New characters override this fit, while item artwork stays shared.
class CosmeticFit {
  final Offset head;
  final Offset neck;
  final Offset back;
  final double scale;
  const CosmeticFit({
    this.head = const Offset(.56, .17),
    this.neck = const Offset(.53, .51),
    this.back = const Offset(.26, .57),
    this.scale = 1,
  });

  Offset anchor(CosmeticSlot slot) => switch (slot) {
    CosmeticSlot.head => head,
    CosmeticSlot.neck => neck,
    CosmeticSlot.back => back,
  };
}

final DinoMotion _restingMotion = DinoMotion();
final Map<String, Picture> _rigidPics = {};
final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
final Paint _strokePaint = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Picture _recordRigid(String key, void Function(Canvas c) draw) {
  return _rigidPics.putIfAbsent(key, () {
    final recorder = PictureRecorder();
    draw(Canvas(recorder));
    return recorder.endRecording();
  });
}

Shader _linear3d(Rect r, Color top, Color mid, Color bottom) =>
    Gradient.linear(r.topLeft, r.bottomRight, [top, mid, bottom], const [0, .5, 1]);

void _oval(Canvas c, Rect r, Color color) =>
    c.drawOval(r, _fillPaint..shader = null..color = color);

void _oval3d(Canvas c, Rect r, Color hi, Color mid, Color lo) => c.drawOval(
  r,
  _fillPaint
    ..color = const Color(0xFFFFFFFF)
    ..shader = _linear3d(r, hi, mid, lo),
);

void _box3d(Canvas c, Rect r, double radius, Color hi, Color mid, Color lo) =>
    c.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(radius)),
      _fillPaint
        ..color = const Color(0xFFFFFFFF)
        ..shader = _linear3d(r, hi, mid, lo),
    );

Paint _shaderFill(Shader shader) => _fillPaint
  ..color = const Color(0xFFFFFFFF)
  ..shader = shader;

/// Draws a curved fabric ribbon driven by [ribbon] nodes relative to node 0.
void drawVerletRibbon({
  required Canvas canvas,
  required ClothRibbon ribbon,
  required Offset pinAt,
  required List<double> halfWidths,
  required Color hi,
  required Color mid,
  required Color lo,
  double fitScale = 1.0,
  bool swallowTail = false,
  Color? trimColor,
  double ySpread = 0.0,
  double lengthScale = 1.0,
  bool drawCrease = true,
}) {
  final nodes = ribbon.nodes;
  final n = math.min(nodes.length, halfWidths.length);
  if (n < 2) return;
  final invScale = (1.0 / fitScale.clamp(0.1, 4.0)) * lengthScale;
  final origin = nodes[0];

  final spine = List<Offset>.generate(n, (i) {
    final rel = (nodes[i] - origin) * invScale;
    final frac = i / (n - 1);
    return pinAt + Offset(rel.dx, rel.dy + ySpread * frac);
  });

  final top = List<Offset>.filled(n, Offset.zero);
  final bot = List<Offset>.filled(n, Offset.zero);
  for (int i = 0; i < n; i++) {
    final prev = spine[math.max(0, i - 1)];
    final next = spine[math.min(n - 1, i + 1)];
    var tangent = next - prev;
    final len = tangent.distance;
    tangent = len > 0.001 ? tangent / len : const Offset(-1, 0);
    // Perpendicular upward normal for left-streaming cloth.
    final normal = Offset(-tangent.dy, tangent.dx);
    top[i] = spine[i] + normal * halfWidths[i];
    bot[i] = spine[i] - normal * halfWidths[i];
  }

  final tailDir = spine[n - 1] - spine[n - 2];
  final tailLen = tailDir.distance;
  final unitTail = tailLen > 0.001 ? tailDir / tailLen : const Offset(-1, 0);

  final body = Path()..moveTo(top[0].dx, top[0].dy);
  for (int i = 1; i < n - 1; i++) {
    final midPt = (top[i] + top[i + 1]) * 0.5;
    body.quadraticBezierTo(top[i].dx, top[i].dy, midPt.dx, midPt.dy);
  }
  body.lineTo(top[n - 1].dx, top[n - 1].dy);
  if (swallowTail) {
    final notch = spine[n - 1] - unitTail * (halfWidths[n - 1] * 0.85);
    body.lineTo(notch.dx, notch.dy);
  } else {
    final tip = spine[n - 1] + unitTail * (halfWidths[n - 1] * 0.35);
    body.quadraticBezierTo(
      tip.dx,
      tip.dy,
      bot[n - 1].dx,
      bot[n - 1].dy,
    );
  }
  if (swallowTail) {
    body.lineTo(bot[n - 1].dx, bot[n - 1].dy);
  }
  for (int i = n - 2; i >= 1; i--) {
    final midPt = (bot[i] + bot[i - 1]) * 0.5;
    body.quadraticBezierTo(bot[i].dx, bot[i].dy, midPt.dx, midPt.dy);
  }
  body
    ..lineTo(bot[0].dx, bot[0].dy)
    ..close();

  canvas.drawPath(
    body.shift(const Offset(0, 1.4)),
    _fillPaint..shader = null..color = const Color(0x331B0E08),
  );
  canvas.drawPath(
    body,
    _shaderFill(
      Gradient.linear(
        top[0],
        bot[n - 1],
        [hi, mid, lo],
        const [0, .48, 1],
      ),
    ),
  );

  if (drawCrease) {
    final crease = Path()..moveTo(spine[0].dx, spine[0].dy);
    for (int i = 1; i < n - 1; i++) {
      final m = (spine[i] + spine[i + 1]) * 0.5;
      crease.quadraticBezierTo(spine[i].dx, spine[i].dy, m.dx, m.dy);
    }
    crease.lineTo(spine[n - 1].dx, spine[n - 1].dy);
    canvas.drawPath(
      crease,
      _strokePaint
        ..strokeWidth = 1.2
        ..color = lo.withValues(alpha: 0.45),
    );
  }

  if (trimColor != null) {
    final edge = Path()..moveTo(top[0].dx, top[0].dy);
    for (int i = 1; i < n - 1; i++) {
      final m = (top[i] + top[i + 1]) * 0.5;
      edge.quadraticBezierTo(top[i].dx, top[i].dy, m.dx, m.dy);
    }
    edge.lineTo(top[n - 1].dx, top[n - 1].dy);
    canvas.drawPath(
      edge,
      _strokePaint
        ..strokeWidth = 1.5
        ..color = trimColor,
    );
  }
}

void drawCosmetic(
  Canvas canvas,
  Size size,
  CosmeticFit fit,
  CosmeticItem item, {
  DinoMotion? motion,
}) {
  final active = motion ?? _restingMotion;
  final anchor = fit.anchor(item.slot);
  canvas.save();
  canvas.translate(size.width * anchor.dx, size.height * anchor.dy);
  canvas.scale(size.width / 100 * fit.scale);

  final hatBounce = active.hatSpring.value;
  final packBounce = active.packSpring.value;

  switch (item.id) {
    case 'explorer_hat':
      canvas.save();
      canvas.rotate(hatBounce * 0.055);
      canvas.drawPicture(_explorerHatRigid());
      // Dynamic side-tucked crimson-gold expedition feather.
      canvas.save();
      canvas.translate(-15, -7.5);
      canvas.rotate(
        hatBounce * 0.28 - 0.045 * math.sin(active.time * 4.2),
      );
      final feather = Path()
        ..moveTo(-1, 0.5)
        ..quadraticBezierTo(-11, -11.5, -16, -16.5)
        ..quadraticBezierTo(-7, -11.5, 2, -0.5)
        ..close();
      canvas.drawPath(
        feather,
        _shaderFill(
          Gradient.linear(
            const Offset(-16, -16.5),
            const Offset(2, -0.5),
            const [Color(0xFFFFD86B), Color(0xFFE95B42)],
          ),
        ),
      );
      canvas.restore();
      canvas.restore();

    case 'winter_hat':
      canvas.save();
      canvas.rotate(hatBounce * 0.045);
      canvas.drawPicture(_winterHatRigid());
      // Springy multi-puff pom-pom on crown peak.
      canvas.save();
      canvas.translate(hatBounce * 1.8, hatBounce * 3.8);
      final sx = (1 - hatBounce * 0.14).clamp(0.85, 1.18);
      final sy = (1 + hatBounce * 0.14).clamp(0.85, 1.18);
      canvas.translate(0, -32.5);
      canvas.scale(sx, sy);
      canvas.drawPicture(_winterPomPomPic());
      canvas.restore();
      canvas.restore();

    case 'red_scarf':
    case 'mint_scarf':
      final mint = item.id == 'mint_scarf';
      final hi = mint ? const Color(0xFF87F6EA) : const Color(0xFFFF8372);
      final mid = mint ? const Color(0xFF34C4B6) : const Color(0xFFE34D41);
      final lo = mint ? const Color(0xFF0A7D7D) : const Color(0xFF9A1F23);
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.scarfCloth,
        pinAt: const Offset(-13, 3.0),
        halfWidths: const [3.8, 4.9, 6.0, 5.4, 3.9],
        hi: hi,
        mid: mid,
        lo: lo,
        fitScale: fit.scale,
        swallowTail: true,
        trimColor: hi.withValues(alpha: 0.45),
      );
      canvas.drawPicture(
        mint ? _scarfCollarPic('mint', hi, mid, lo) : _scarfCollarPic('red', hi, mid, lo),
      );

    case 'aurora_scarf':
      const hi = Color(0xFFA7FFF5);
      const mid = Color(0xFF6A5CE7);
      const lo = Color(0xFF2B1B66);
      // Secondary silken under-streamer lags gracefully behind upper ribbon.
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.scarfCloth,
        pinAt: const Offset(-14, 5.5),
        halfWidths: const [3.0, 4.0, 4.8, 4.2, 2.8],
        hi: const Color(0xFFF6A5FF),
        mid: const Color(0xFF8446C6),
        lo: lo,
        fitScale: fit.scale,
        lengthScale: 1.12,
        ySpread: 4.5,
      );
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.scarfCloth,
        pinAt: const Offset(-13, 2.5),
        halfWidths: const [4.0, 5.2, 6.4, 5.6, 4.0],
        hi: hi,
        mid: mid,
        lo: lo,
        fitScale: fit.scale,
        swallowTail: true,
        trimColor: const Color(0xAAFFE68A),
      );
      canvas.drawPicture(
        _scarfCollarPic(
          'aurora',
          hi,
          mid,
          lo,
          knotHighlight: const Color(0xFFFFE68A),
        ),
      );

    case 'leaf_crown':
      canvas.save();
      canvas.rotate(hatBounce * 0.04);
      canvas.drawPicture(_leafCrownVinePic());
      for (var i = -2; i <= 2; i++) {
        final x = i * 10.5;
        final lean = i * 3.0;
        final yBase = -1.5 + (i == 0 ? 1.5 : 0.0);
        final flutter =
            hatBounce * 0.20 + math.sin(active.time * 3.2 + i * 0.9) * 0.045;
        canvas.save();
        canvas.translate(x, yBase);
        canvas.rotate(flutter);
        final leaf = Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(
            -13 + lean,
            -12,
            -4 + lean,
            -24 + i.abs() * 2.0,
          )
          ..quadraticBezierTo(11 + lean, -16, 0, 0)
          ..close();
        canvas.drawPath(
          leaf,
          _shaderFill(
            Gradient.linear(
              const Offset(-8, -23),
              const Offset(6, 0),
              i.isEven
                  ? const [Color(0xFFA8F19F), Color(0xFF3E9C57), Color(0xFF1D6237)]
                  : const [Color(0xFFD9F9A2), Color(0xFF6DBE59), Color(0xFF2D763E)],
              const [0, .55, 1],
            ),
          ),
        );
        canvas.drawLine(
          const Offset(0, -2),
          Offset(-3 + lean * .9, -19 + i.abs() * 1.5),
          _strokePaint
            ..color = const Color(0x99E8FFD4)
            ..strokeWidth = 1.2,
        );
        canvas.restore();
      }
      canvas.drawPicture(_leafCrownFlowerPic());
      canvas.restore();

    case 'aviator_hat':
      canvas.save();
      canvas.rotate(hatBounce * 0.055);
      // Dynamic shearling earflaps swinging under jump & landing bounce.
      for (final side in [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(side * 20, -4);
        canvas.rotate(
          -side * hatBounce * 0.24 + math.sin(active.time * 3.8 + side) * 0.035,
        );
        final flap = Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(side * 10, 5, side * 8, 18)
          ..quadraticBezierTo(side * 2, 22, -side * 4, 15)
          ..close();
        canvas.drawPath(
          flap,
          _shaderFill(
            _linear3d(
              Rect.fromLTWH(side < 0 ? -10 : -4, 0, 15, 22),
              const Color(0xFFA86F4B),
              const Color(0xFF7B4A2E),
              const Color(0xFF452414),
            ),
          ),
        );
        _oval(
          canvas,
          Rect.fromCircle(center: Offset(side * 3, 12), radius: 2.3),
          const Color(0xFFF3C86F),
        );
        canvas.restore();
      }
      canvas.drawPicture(_aviatorHatRigid());
      canvas.restore();

    case 'space_helmet':
      canvas.drawPicture(_spaceHelmetRigid());
      // Dynamic springing comms antenna & pulsing telemetry beacon.
      canvas.save();
      canvas.translate(-34, 19);
      canvas.rotate(
        hatBounce * 0.34 + math.sin(active.time * 5.0) * 0.045,
      );
      canvas.drawLine(
        Offset.zero,
        const Offset(-2, -15),
        _strokePaint
          ..color = const Color(0xFF9AC5D6)
          ..strokeWidth = 2.4,
      );
      final beaconGlow = 0.65 + 0.35 * math.sin(active.time * 5.2);
      _oval(
        canvas,
        const Rect.fromLTWH(-7.5, -21, 11, 11),
        const Color(0xFF5CF6FF).withValues(alpha: 0.25 * beaconGlow),
      );
      _oval3d(
        canvas,
        const Rect.fromLTWH(-5.5, -19, 7, 7),
        const Color(0xFFFFFFFF),
        const Color(0xFF5CF6FF),
        const Color(0xFF1589A3),
      );
      canvas.restore();
      canvas.drawPicture(_spaceHelmetEarPic());

    case 'obsidian_crown':
      canvas.save();
      canvas.rotate(hatBounce * 0.045);
      // Dynamic ember flame prongs along the forged crown rim.
      for (int i = -2; i <= 2; i++) {
        final px = i * 9.5;
        final h = 15.0 + (2 - i.abs()) * 4.5;
        final lean = i * 2.2;
        canvas.save();
        canvas.translate(px, -3.5);
        canvas.rotate(
          hatBounce * 0.16 + math.sin(active.time * 4.6 + i * 0.8) * 0.035,
        );
        final prong = Path()
          ..moveTo(-4.5, 0)
          ..quadraticBezierTo(-1.5 + lean * 0.3, -h * 0.55, lean, -h)
          ..quadraticBezierTo(2.5 + lean * 0.4, -h * 0.45, 4.5, 0)
          ..close();
        canvas.drawPath(
          prong,
          _shaderFill(
            Gradient.linear(
              Offset(lean, -h),
              const Offset(0, 0),
              const [Color(0xFFFFD86B), Color(0xFFFF6D3A), Color(0xFF2D2129)],
              const [0, .38, 1],
            ),
          ),
        );
        canvas.restore();
      }
      canvas.drawPicture(_obsidianCrownRigid());
      final pulse = 0.6 + 0.4 * math.sin(active.time * 4.4);
      _oval(
        canvas,
        const Rect.fromLTWH(-4.5, -6.5, 9, 9),
        const Color(0xFFFF7A3B).withValues(alpha: 0.32 * pulse),
      );
      _oval3d(
        canvas,
        const Rect.fromLTWH(-3, -5, 6, 6),
        const Color(0xFFFFF2B2),
        const Color(0xFFFF7438),
        const Color(0xFF8C1D18),
      );
      canvas.restore();

    case 'leaf_cape':
      _drawCapeNeckMantle(
        canvas,
        const Color(0xFF399E64),
        const Color(0xFF1A5B3A),
      );
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.capeLowerCloth,
        pinAt: const Offset(9, -15),
        halfWidths: const [5.2, 10.2, 13.8, 15.2, 12.0],
        hi: const Color(0xFF47A670),
        mid: const Color(0xFF26784E),
        lo: const Color(0xFF13482D),
        fitScale: fit.scale,
        swallowTail: true,
        ySpread: 3.0,
      );
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.capeUpperCloth,
        pinAt: const Offset(11, -17),
        halfWidths: const [4.8, 9.6, 13.0, 14.2, 11.0],
        hi: const Color(0xFF7BE092),
        mid: const Color(0xFF399E64),
        lo: const Color(0xFF1A5B3A),
        fitScale: fit.scale,
        swallowTail: true,
        trimColor: const Color(0x88BFF7AC),
      );
      canvas.drawPicture(
        _capeClaspPic(
          'leaf',
          const Color(0xFFFFF4B8),
          const Color(0xFFE6AD45),
          const Color(0xFF8C5A16),
        ),
      );

    case 'crimson_cloak':
      _drawCapeNeckMantle(
        canvas,
        const Color(0xFFD62D2A),
        const Color(0xFF7A1419),
      );
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.capeLowerCloth,
        pinAt: const Offset(9, -15),
        halfWidths: const [5.8, 11.2, 15.0, 16.5, 13.0],
        hi: const Color(0xFFB32828),
        mid: const Color(0xFF7E151B),
        lo: const Color(0xFF45090E),
        fitScale: fit.scale,
        ySpread: 3.8,
      );
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.capeUpperCloth,
        pinAt: const Offset(11, -17),
        halfWidths: const [5.4, 10.8, 14.5, 16.0, 12.2],
        hi: const Color(0xFFFF7A62),
        mid: const Color(0xFFD62D2A),
        lo: const Color(0xFF7A1419),
        fitScale: fit.scale,
        trimColor: const Color(0xCCFFE07D),
      );
      canvas.drawPicture(
        _capeClaspPic(
          'crimson',
          const Color(0xFFFFF6BF),
          const Color(0xFFF3BF49),
          const Color(0xFF9C6616),
        ),
      );

    case 'cosmic_cloak':
      _drawCapeNeckMantle(
        canvas,
        const Color(0xFF5328A8),
        const Color(0xFF210F57),
      );
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.capeLowerCloth,
        pinAt: const Offset(9, -15),
        halfWidths: const [5.8, 11.2, 15.2, 16.8, 13.4],
        hi: const Color(0xFF5D34B0),
        mid: const Color(0xFF321B73),
        lo: const Color(0xFF14093A),
        fitScale: fit.scale,
        ySpread: 4.0,
      );
      drawVerletRibbon(
        canvas: canvas,
        ribbon: active.capeUpperCloth,
        pinAt: const Offset(11, -17),
        halfWidths: const [5.4, 10.6, 14.6, 16.2, 12.5],
        hi: const Color(0xFFA875FF),
        mid: const Color(0xFF5328A8),
        lo: const Color(0xFF210F57),
        fitScale: fit.scale,
        swallowTail: true,
        trimColor: const Color(0xCC95F9FF),
      );
      // Twinkling starlight flecks moving with upper cape cloth nodes.
      final nodes = active.capeUpperCloth.nodes;
      final inv = 1.0 / fit.scale.clamp(0.1, 4.0);
      for (int s = 1; s <= 3; s++) {
        final pt = const Offset(11, -17) + (nodes[s] - nodes[0]) * inv;
        final alpha = 0.55 + 0.45 * math.sin(active.time * 4.8 + s * 1.9);
        _oval(
          canvas,
          Rect.fromCenter(center: pt + Offset(0, s.isEven ? 3.5 : -3.5), width: 3.4, height: 3.4),
          const Color(0xFFFFF6B3).withValues(alpha: alpha),
        );
      }
      canvas.drawPicture(
        _capeClaspPic(
          'cosmic',
          const Color(0xFFE5FEFF),
          const Color(0xFF72E7F5),
          const Color(0xFF1D7694),
        ),
      );

    case 'star_pack':
      canvas.save();
      canvas.translate(0, packBounce * 2.8);
      canvas.rotate(packBounce * 0.065);
      canvas.drawPicture(_starPackRigid());
      // Animated twin thruster exhaust flames + pulsing core glow.
      final jetLen = 4.5 +
          active.run * (2.5 + 1.8 * math.sin(active.time * 22)) +
          active.air * 6.0;
      for (final nx in [-12.0, -1.0]) {
        _oval(
          canvas,
          Rect.fromLTWH(nx + 1.1, 24.5, 4.8, jetLen),
          const Color(0xCC78F5FF),
        );
        _oval(
          canvas,
          Rect.fromLTWH(nx + 2.1, 24.5, 2.8, jetLen * 0.65),
          const Color(0xEEFFFFFF),
        );
      }
      final coreAlpha = 0.72 + 0.28 * math.sin(active.time * 5.0);
      _oval(
        canvas,
        Rect.fromCenter(center: const Offset(-3, -2), width: 5.5, height: 5.5),
        const Color(0xFF75F6FF).withValues(alpha: coreAlpha),
      );
      canvas.restore();

    case 'explorer_pack':
      canvas.save();
      canvas.translate(0, packBounce * 3.0);
      canvas.rotate(packBounce * 0.075);
      canvas.drawPicture(_explorerPackRigid());
      canvas.restore();
  }
  canvas.restore();
}

Picture _explorerHatRigid() => _recordRigid('explorer_hat', (c) {
  _oval(c, const Rect.fromLTWH(-31, 0, 62, 10), const Color(0x3D2E1404));
  final brim = Path()
    ..moveTo(-36, -3)
    ..quadraticBezierTo(-18, -5, 0, -2)
    ..quadraticBezierTo(18, -5, 36, -3)
    ..quadraticBezierTo(30, 6.5, 0, 7.5)
    ..quadraticBezierTo(-30, 6.5, -36, -3)
    ..close();
  c.drawPath(
    brim.shift(const Offset(0, 1.8)),
    _shaderFill(
      _linear3d(
        const Rect.fromLTWH(-36, -5, 72, 14),
        const Color(0xFF9C663B),
        const Color(0xFF6B4121),
        const Color(0xFF3E220E),
      ),
    ),
  );
  c.drawPath(
    brim,
    _shaderFill(
      Gradient.linear(
        const Offset(-34, -5),
        const Offset(34, 7),
        const [Color(0xFFFFE4A6), Color(0xFFE3B673), Color(0xFFA7753A)],
        const [0, .5, 1],
      ),
    ),
  );
  final crown = Path()
    ..moveTo(-22, -2)
    ..cubicTo(-23, -15, -19, -25, -8.5, -26)
    ..quadraticBezierTo(0, -22, 8.5, -26)
    ..cubicTo(19, -25, 23, -15, 22, -2)
    ..quadraticBezierTo(0, 1.5, -22, -2)
    ..close();
  c.drawPath(
    crown,
    _shaderFill(
      Gradient.radial(
        const Offset(-7, -17),
        26,
        const [Color(0xFFFFE3A8), Color(0xFFD9A660), Color(0xFF94612B)],
        const [0, .55, 1],
      ),
    ),
  );
  _oval(
    c,
    Rect.fromCenter(center: const Offset(0, -23.5), width: 13, height: 4.0),
    const Color(0x455E3411),
  );
  final band = Path()
    ..moveTo(-22.2, -8.2)
    ..quadraticBezierTo(0, -4.5, 22.2, -8.2)
    ..lineTo(22.4, -2.5)
    ..quadraticBezierTo(0, 1.0, -22.4, -2.5)
    ..close();
  c.drawPath(
    band,
    _shaderFill(
      Gradient.linear(
        const Offset(-22, -7),
        const Offset(22, 0),
        const [Color(0xFF4D2A15), Color(0xFF8C5633), Color(0xFF63371D)],
        const [0, .5, 1],
      ),
    ),
  );
  c.drawPath(
    Path()
      ..moveTo(-33, -1.5)
      ..quadraticBezierTo(0, 6.2, 33, -1.5),
    _strokePaint
      ..strokeWidth = 1.2
      ..color = const Color(0x88FFF6D4),
  );
  _oval3d(
    c,
    const Rect.fromLTWH(6, -18, 9.5, 9.5),
    const Color(0xFFFFF6BF),
    const Color(0xFFF3BF49),
    const Color(0xFF9C6616),
  );
  _oval(c, const Rect.fromLTWH(9.0, -15.0, 3.5, 3.5), const Color(0xFF1A7C70));
});

Picture _winterHatRigid() => _recordRigid('winter_hat', (c) {
  _oval(c, const Rect.fromLTWH(-28, 1, 56, 8), const Color(0x38132C44));
  final beanie = Path()
    ..moveTo(-25, 0)
    ..cubicTo(-26, -22, -14, -30, 0, -30)
    ..cubicTo(14, -30, 26, -22, 25, 0)
    ..close();
  c.drawPath(
    beanie,
    _shaderFill(
      Gradient.radial(
        const Offset(-8, -18),
        28,
        const [Color(0xFF83C9F4), Color(0xFF4387BA), Color(0xFF1E4C73)],
        const [0, .55, 1],
      ),
    ),
  );
  for (var i = -18.0; i <= 18.0; i += 9.0) {
    c.drawPath(
      Path()
        ..moveTo(i, -24 + i.abs() * .25)
        ..quadraticBezierTo(i * .7, -14, i * .9, -4),
      _strokePaint
        ..strokeWidth = 1.6
        ..color = const Color(0x55224D70),
    );
    if (i.abs() <= 10) {
      c.drawPath(
        Path()
          ..moveTo(i - 3.5, -13)
          ..lineTo(i, -17)
          ..lineTo(i + 3.5, -13),
        _strokePaint
          ..strokeWidth = 1.6
          ..color = const Color(0xAAE2F8FF),
      );
    }
  }
  final cuff = Path()
    ..moveTo(-28, -5)
    ..quadraticBezierTo(0, -1, 28, -5)
    ..quadraticBezierTo(29, 3, 27, 6)
    ..quadraticBezierTo(0, 9.5, -27, 6)
    ..quadraticBezierTo(-29, 3, -28, -5)
    ..close();
  c.drawPath(
    cuff,
    _shaderFill(
      Gradient.linear(
        const Offset(-28, -4),
        const Offset(28, 8),
        const [Color(0xFFDCF6FF), Color(0xFF8FD3EC), Color(0xFF4A92B0)],
        const [0, .5, 1],
      ),
    ),
  );
  for (var i = -20.0; i <= 20.0; i += 6.5) {
    c.drawLine(
      Offset(i, -3),
      Offset(i * .98, 5.5),
      _strokePaint
        ..color = const Color(0x452A627D)
        ..strokeWidth = 1.4,
    );
  }
});

Picture _winterPomPomPic() => _recordRigid('winter_pom', (c) {
  for (final puff in [
    (-5.5, 1.0, 5.2, false),
    (5.5, 1.0, 5.2, true),
    (-3.5, -4.0, 5.4, false),
    (3.5, -4.0, 5.4, true),
    (0.0, -1.0, 6.8, false),
  ]) {
    final r = Rect.fromCircle(center: Offset(puff.$1, puff.$2), radius: puff.$3);
    c.drawOval(
      r,
      _shaderFill(
        Gradient.radial(
          Offset(puff.$1 - 1.5, puff.$2 - 1.5),
          puff.$3 * 1.4,
          puff.$4
              ? const [Color(0xFFF5FCFF), Color(0xFFCCE7F2), Color(0xFF91BCD0)]
              : const [Color(0xFFFFFFFF), Color(0xFFE6F6FC), Color(0xFFACCFE0)],
          const [0, .55, 1],
        ),
      ),
    );
  }
});

Picture _scarfCollarPic(
  String variant,
  Color hi,
  Color mid,
  Color lo, {
  Color? knotHighlight,
}) =>
    _recordRigid('collar_$variant', (c) {
      final bib = Path()
        ..moveTo(-2, 5)
        ..quadraticBezierTo(10, 7, 22, 4)
        ..quadraticBezierTo(19, 17, 11, 24)
        ..quadraticBezierTo(2, 16, -2, 5)
        ..close();
      c.drawPath(
        bib.shift(const Offset(0, 1.2)),
        _fillPaint..shader = null..color = const Color(0x3D260A08),
      );
      c.drawPath(
        bib,
        _shaderFill(
          Gradient.linear(
            const Offset(1, 5),
            const Offset(16, 23),
            [hi, mid, lo],
            const [0, .5, 1],
          ),
        ),
      );
      final collar = Path()
        ..moveTo(-24, -3)
        ..quadraticBezierTo(0, 2.5, 24, -3)
        ..cubicTo(25.5, 3, 24, 9, 18, 9.5)
        ..quadraticBezierTo(0, 12.5, -19, 9.5)
        ..cubicTo(-24.5, 8.5, -25.5, 3, -24, -3)
        ..close();
      c.drawPath(
        collar.shift(const Offset(0, 1.5)),
        _fillPaint..shader = null..color = const Color(0x452A0908),
      );
      c.drawPath(
        collar,
        _shaderFill(
          _linear3d(const Rect.fromLTWH(-24, -3, 48, 15), hi, mid, lo),
        ),
      );
      c.drawPath(
        Path()
          ..moveTo(-20, -1)
          ..quadraticBezierTo(0, 4.2, 20, -1),
        _strokePaint
          ..strokeWidth = 1.2
          ..color = (knotHighlight ?? hi).withValues(alpha: .78),
      );
      _oval3d(
        c,
        Rect.fromCenter(center: const Offset(10, 6.5), width: 11, height: 8.5),
        knotHighlight ?? hi,
        mid,
        lo,
      );
    });

Picture _leafCrownVinePic() => _recordRigid('leaf_crown_vine', (c) {
  final vine = Path()
    ..moveTo(-27, -2)
    ..quadraticBezierTo(0, 4.5, 27, -2);
  c.drawPath(
    vine,
    _strokePaint
      ..strokeWidth = 5.5
      ..color = const Color(0xFF1B5737),
  );
  c.drawPath(
    vine,
    _strokePaint
      ..strokeWidth = 3.2
      ..color = const Color(0xFF4CAE6E),
  );
});

Picture _leafCrownFlowerPic() => _recordRigid('leaf_crown_flower', (c) {
  const fc = Offset(15, -5.5);
  for (var k = 0; k < 5; k++) {
    final a = k * (math.pi * 2 / 5) - .3;
    _oval3d(
      c,
      Rect.fromCenter(
        center: fc + Offset(math.cos(a) * 4.5, math.sin(a) * 4.5),
        width: 6.2,
        height: 6.2,
      ),
      const Color(0xFFFFF8C7),
      const Color(0xFFFFCE52),
      const Color(0xFFC5821C),
    );
  }
  _oval3d(
    c,
    Rect.fromCenter(center: fc, width: 5.5, height: 5.5),
    const Color(0xFFFFAD5C),
    const Color(0xFFDC6524),
    const Color(0xFF8C310C),
  );
});

Picture _aviatorHatRigid() => _recordRigid('aviator_hat', (c) {
  _oval(c, const Rect.fromLTWH(-28, 0, 56, 9), const Color(0x38281204));
  final dome = Path()
    ..moveTo(-25, -1)
    ..cubicTo(-26, -20, -14, -27, 0, -27)
    ..cubicTo(14, -27, 26, -20, 25, -1)
    ..close();
  c.drawPath(
    dome,
    _shaderFill(
      Gradient.radial(
        const Offset(-8, -17),
        27,
        const [Color(0xFFC88B61), Color(0xFF8D5736), Color(0xFF4F2B17)],
        const [0, .55, 1],
      ),
    ),
  );
  c.drawPath(
    Path()
      ..moveTo(0, -26.5)
      ..quadraticBezierTo(2, -16, 1, -6),
    _strokePaint
      ..strokeWidth = 1.4
      ..color = const Color(0x88E7B989),
  );
  final fleece = Path()
    ..moveTo(-26, -4)
    ..quadraticBezierTo(0, -1, 26, -4)
    ..quadraticBezierTo(27, 3, 24, 4)
    ..quadraticBezierTo(0, 6.5, -24, 4)
    ..quadraticBezierTo(-27, 3, -26, -4)
    ..close();
  c.drawPath(
    fleece,
    _shaderFill(
      Gradient.linear(
        const Offset(-26, -4),
        const Offset(26, 5),
        const [Color(0xFFFFF4DC), Color(0xFFE7C792), Color(0xFFA77E49)],
        const [0, .5, 1],
      ),
    ),
  );
  c.drawPath(
    Path()
      ..moveTo(-25.5, -9)
      ..quadraticBezierTo(0, -6.5, 25.5, -9),
    _strokePaint
      ..strokeWidth = 3.5
      ..color = const Color(0xFF3E2213),
  );
  for (final gx in [-8.5, 9.5]) {
    final frame = Rect.fromCenter(center: Offset(gx, -9.5), width: 15.5, height: 12.5);
    _oval3d(
      c,
      frame,
      const Color(0xFFFFE096),
      const Color(0xFFD6A756),
      const Color(0xFF875B20),
    );
    final lens = frame.deflate(2.0);
    c.drawOval(
      lens,
      _shaderFill(
        Gradient.radial(
          Offset(gx - 2, -11.5),
          8,
          const [Color(0xFFC8FBFF), Color(0xFF5DC4CF), Color(0xFF236E7A)],
          const [0, .5, 1],
        ),
      ),
    );
    _oval(
      c,
      Rect.fromLTWH(gx - 4.2, -13.2, 4.4, 2.5),
      const Color(0xE6FFFFFF),
    );
  }
});

Picture _spaceHelmetRigid() => _recordRigid('space_helmet_body', (c) {
  const sphere = Rect.fromLTWH(-39, -16, 78, 70);
  c.drawOval(
    sphere,
    _shaderFill(
      Gradient.radial(
        const Offset(-14, 2),
        44,
        const [Color(0x0DFFFFFF), Color(0x1E87EAF2), Color(0x475CC9DC)],
        const [0, .65, 1],
      ),
    ),
  );
  c.drawOval(
    sphere,
    _strokePaint
      ..color = const Color(0xFFE0FAFF)
      ..strokeWidth = 2.6,
  );
  c.drawArc(
    const Rect.fromLTWH(-33, -11, 66, 58),
    3.55,
    0.95,
    false,
    _strokePaint
      ..color = const Color(0xEEFFFFFF)
      ..strokeWidth = 3.8,
  );
  c.drawArc(
    const Rect.fromLTWH(-31, -8, 62, 54),
    4.75,
    0.28,
    false,
    _strokePaint
      ..color = const Color(0xAAFFFFFF)
      ..strokeWidth = 2.4,
  );
  final neckSeal = Path()
    ..moveTo(-34, 43)
    ..quadraticBezierTo(0, 50, 34, 43)
    ..quadraticBezierTo(35, 51, 30, 53)
    ..quadraticBezierTo(0, 58, -30, 53)
    ..quadraticBezierTo(-35, 51, -34, 43)
    ..close();
  c.drawPath(
    neckSeal,
    _shaderFill(
      _linear3d(
        const Rect.fromLTWH(-34, 43, 68, 15),
        const Color(0xFFFFFFFF),
        const Color(0xFFD9ECF0),
        const Color(0xFF83A4B3),
      ),
    ),
  );
  _box3d(
    c,
    const Rect.fromLTWH(14, 46, 11, 5.5),
    2.5,
    const Color(0xFFFFF0A8),
    const Color(0xFFF3B748),
    const Color(0xFF9E6414),
  );
  _oval(c, const Rect.fromLTWH(-20, 47, 5, 4), const Color(0xFF2CE6D0));
});

Picture _spaceHelmetEarPic() => _recordRigid('space_helmet_ear', (c) {
  _oval3d(
    c,
    const Rect.fromLTWH(-41, 18, 16, 20),
    const Color(0xFF8AD4E8),
    const Color(0xFF57A3B8),
    const Color(0xFF2F697D),
  );
  _oval3d(
    c,
    const Rect.fromLTWH(-38, 22, 10, 12),
    const Color(0xFFFFFFFF),
    const Color(0xFFCEEAF2),
    const Color(0xFF81AFC0),
  );
});

Picture _obsidianCrownRigid() => _recordRigid('obsidian_crown', (c) {
  final circlet = Path()
    ..moveTo(-25, -5)
    ..quadraticBezierTo(0, 2, 25, -5)
    ..lineTo(24, 3)
    ..quadraticBezierTo(0, 8.5, -24, 3)
    ..close();
  c.drawPath(
    circlet.shift(const Offset(0, 1.5)),
    _fillPaint..shader = null..color = const Color(0x40120704),
  );
  c.drawPath(
    circlet,
    _shaderFill(
      _linear3d(
        const Rect.fromLTWH(-25, -5, 50, 14),
        const Color(0xFF6B5361),
        const Color(0xFF3E303A),
        const Color(0xFF1F161D),
      ),
    ),
  );
  c.drawPath(
    Path()
      ..moveTo(-22, -1)
      ..quadraticBezierTo(0, 4.5, 22, -1),
    _strokePaint
      ..strokeWidth = 1.4
      ..color = const Color(0xAAFFAF52),
  );
});

void _drawCapeNeckMantle(Canvas c, Color mid, Color lo) {
  final mantle = Path()
    ..moveTo(6, -19)
    ..quadraticBezierTo(16, -21, 24, -17)
    ..lineTo(22, -11)
    ..quadraticBezierTo(13, -12, 7, -13)
    ..close();
  c.drawPath(
    mantle,
    _shaderFill(_linear3d(const Rect.fromLTWH(6, -21, 18, 10), mid, mid, lo)),
  );
}

Picture _capeClaspPic(
  String id,
  Color hi,
  Color mid,
  Color lo,
) =>
    _recordRigid('clasp_neck_$id', (c) {
      _oval3d(c, const Rect.fromLTWH(6.5, -20.5, 8.5, 8.5), hi, mid, lo);
    });

Picture _starPackRigid() => _recordRigid('star_pack', (c) {
  for (final dy in [-4.0, 6.0]) {
    final fin = Path()
      ..moveTo(-13, dy)
      ..lineTo(-26, dy + 6)
      ..lineTo(-20, dy + 11)
      ..lineTo(-12, dy + 7)
      ..close();
    c.drawPath(
      fin,
      _shaderFill(
        _linear3d(
          Rect.fromLTWH(-26, dy, 14, 11),
          const Color(0xFFFFE594),
          const Color(0xFFCF933A),
          const Color(0xFF784A14),
        ),
      ),
    );
  }
  _box3d(
    c,
    const Rect.fromLTWH(-17, -16, 29, 38),
    10,
    const Color(0xFF7B73CF),
    const Color(0xFF4C4596),
    const Color(0xFF25205C),
  );
  _box3d(
    c,
    const Rect.fromLTWH(-14, -14, 23, 20),
    7,
    const Color(0xFFB7B0F7),
    const Color(0xFF8980D4),
    const Color(0xFF52499E),
  );
  for (final nx in [-12.0, -1.0]) {
    _box3d(
      c,
      Rect.fromLTWH(nx, 20, 7, 6),
      2,
      const Color(0xFFE0B46C),
      const Color(0xFF9C6934),
      const Color(0xFF573312),
    );
  }
  final star = Path();
  for (var i = 0; i < 10; i++) {
    final a = i * math.pi / 5 - math.pi / 2;
    final rad = i.isEven ? 9.5 : 4.3;
    final pt = Offset(-3 + math.cos(a) * rad, -2 + math.sin(a) * rad);
    if (i == 0) {
      star.moveTo(pt.dx, pt.dy);
    } else {
      star.lineTo(pt.dx, pt.dy);
    }
  }
  star.close();
  c.drawPath(
    star,
    _shaderFill(
      Gradient.radial(
        const Offset(-5, -4),
        11,
        const [Color(0xFFFFFFFF), Color(0xFFFFDF78), Color(0xFFD08C20)],
        const [0, .5, 1],
      ),
    ),
  );
});

Picture _explorerPackRigid() => _recordRigid('explorer_pack', (c) {
  _oval3d(
    c,
    const Rect.fromLTWH(-17, -21, 30, 10),
    const Color(0xFFE07D5C),
    const Color(0xFFB94D35),
    const Color(0xFF75261A),
  );
  _box3d(
    c,
    const Rect.fromLTWH(-16, -15, 28, 36),
    8,
    const Color(0xFF986649),
    const Color(0xFF6F452E),
    const Color(0xFF422517),
  );
  _box3d(
    c,
    const Rect.fromLTWH(-14, -13, 24, 17),
    6,
    const Color(0xFFF0BE82),
    const Color(0xFFC99156),
    const Color(0xFF8B5D2E),
  );
  for (final sx in [-10.0, 2.0]) {
    _box3d(
      c,
      Rect.fromLTWH(sx, -21, 3.6, 16),
      1.5,
      const Color(0xFF8B5738),
      const Color(0xFF693E25),
      const Color(0xFF3E2212),
    );
  }
  _oval3d(
    c,
    const Rect.fromLTWH(-22, 4, 9, 14),
    const Color(0xFF73B2AE),
    const Color(0xFF3F7D7B),
    const Color(0xFF1F4B4B),
  );
  _box3d(
    c,
    const Rect.fromLTWH(-11, 7, 19, 11),
    3,
    const Color(0xFFC89060),
    const Color(0xFFA06A3E),
    const Color(0xFF683E1E),
  );
  _box3d(
    c,
    const Rect.fromLTWH(-4, 0, 5.5, 8.5),
    1.5,
    const Color(0xFFFFF2AD),
    const Color(0xFFF2C257),
    const Color(0xFFA8701D),
  );
});
