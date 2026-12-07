import 'dart:math' as math;
import 'dart:ui';

import '../skins/cart_skins.dart';
import 'gear_assets.dart';

/// Shared vehicle art & chassis renderer for gameplay and Workshop thumbnails.
class CartArt {
  static final Picture _fallbackBody = _recordFallbackBody();
  static final Paint _fill = Paint()..style = PaintingStyle.fill;
  static final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static Picture _recordFallbackBody() {
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    final rect = const Rect.fromLTWH(3, 17, 93, 23);
    c.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      Paint()
        ..shader = Gradient.linear(const Offset(0, 17), const Offset(90, 40), [
          const Color(0xFFFFD785),
          const Color(0xFFC37A38),
        ]),
    );
    for (var i = 0; i < 3; i++) {
      c.drawLine(
        Offset(10, 22.0 + i * 5),
        Offset(84, 22.0 + i * 5),
        Paint()
          ..color = const Color(0xFF9B5D31)
          ..strokeWidth = 1,
      );
    }
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, 15, 92, 6),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF218D8F),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(89, 19, 14, 19),
        const Radius.circular(6),
      ),
      Paint()..color = const Color(0xFFE45A4C),
    );
    c.drawLine(
      const Offset(94, 22),
      const Offset(98, 22),
      Paint()
        ..color = const Color(0xFFFFB19A)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    for (final x in [9.0, 81.0]) {
      c.drawCircle(Offset(x, 18), 2, Paint()..color = const Color(0xFFFFE7AA));
    }
    return recorder.endRecording();
  }

  static Path _frontShellPath() => Path()
    ..moveTo(-5, 13.5)
    ..lineTo(28, 14.2)
    ..quadraticBezierTo(36, 17.2, 44, 18.0)
    ..quadraticBezierTo(48, 18.4, 52, 18.4)
    ..quadraticBezierTo(57.5, 18.3, 61.5, 17.8)
    ..quadraticBezierTo(63.2, 15.2, 64.5, 13.2)
    ..quadraticBezierTo(66, 11.4, 68, 11.4)
    ..lineTo(108, 11.4)
    ..lineTo(108, 56)
    ..lineTo(-5, 56)
    ..close();

  /// Clips a seated occupant above the curved cockpit door lip and behind the
  /// front dashboard cowl (called in `CartArt` coordinate space).
  static void clipOccupant(Canvas c) {
    final p = Path()
      ..moveTo(-12, -100)
      ..lineTo(115, -100)
      ..lineTo(115, 12.2)
      ..lineTo(68, 12.2)
      ..quadraticBezierTo(65.5, 12.6, 64.2, 14.5)
      ..quadraticBezierTo(63, 16.4, 61.5, 18.6)
      ..quadraticBezierTo(57.5, 19.2, 52, 19.3)
      ..quadraticBezierTo(48, 19.3, 44, 18.9)
      ..quadraticBezierTo(36, 18.1, 28, 15.2)
      ..lineTo(-12, 14.5)
      ..close();
    c.clipPath(p);
  }

  static void rear(Canvas c, {String skinId = 'fossil_rover'}) {
    switch (skinId) {
      case 'lagoon_rover':
        _rearHydroSkiff(c);
        return;
      case 'sunset_rover':
        _rearDuneBuggy(c);
        return;
      case 'dino_hovercraft':
        _rearHovercraft(c);
        return;
      case 'steam_loco':
        _rearSteamLoco(c);
        return;
      default:
        final image = GearAssets.cart;
        if (image != null) {
          c.drawImageRect(
            image,
            Rect.fromLTWH(0, 0, image.width.toDouble(), image.height * .36),
            const Rect.fromLTWH(0, 3.1, 103, 17.68),
            Paint()
              ..filterQuality = FilterQuality.medium
              ..colorFilter = CartSkinCatalog.filter(skinId),
          );
          return;
        }
        c.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(18, 5, 14, 20),
            const Radius.circular(5),
          ),
          _fill..shader = null..color = const Color(0xFF33797A),
        );
        c.drawLine(
          const Offset(68, 20),
          const Offset(76, 5),
          _stroke..color = const Color(0xFF3E4651)..strokeWidth = 3,
        );
        c.drawOval(
          const Rect.fromLTWH(68, 1, 17, 7),
          _fill..color = const Color(0xFFDB9F54),
        );
    }
  }

  static void front(
    Canvas c, {
    required int charges,
    required double distance,
    String skinId = 'fossil_rover',
  }) {
    switch (skinId) {
      case 'lagoon_rover':
        _frontHydroSkiff(c, charges: charges, distance: distance);
        return;
      case 'sunset_rover':
        _frontDuneBuggy(c, charges: charges, distance: distance);
        return;
      case 'dino_hovercraft':
        _frontHovercraft(c, charges: charges, distance: distance);
        return;
      case 'steam_loco':
        _frontSteamLoco(c, charges: charges, distance: distance);
        return;
      default:
        final image = GearAssets.cart;
        if (image != null) {
          final src = Rect.fromLTWH(
            0,
            0,
            image.width.toDouble(),
            image.height * .955,
          );
          const dst = Rect.fromLTWH(0, 3.1, 103, 46.88);
          c.save();
          c.clipPath(_frontShellPath());
          c.drawImageRect(
            image,
            src,
            dst,
            Paint()
              ..filterQuality = FilterQuality.medium
              ..colorFilter = CartSkinCatalog.filter(skinId),
          );
          _drawChargeGems(c, charges, startX: 40.0, y: 28.4, stepX: 8.6);
          for (final hub in const [Offset(16.95, 35.80), Offset(76.84, 36.93)]) {
            c.save();
            c.clipPath(
              Path()..addOval(Rect.fromCircle(center: hub, radius: 13.6)),
            );
            c.translate(hub.dx, hub.dy);
            c.rotate(distance / 13.6);
            c.translate(-hub.dx, -hub.dy);
            c.drawImageRect(
              image,
              src,
              dst,
              Paint()
                ..filterQuality = FilterQuality.medium
                ..colorFilter = CartSkinCatalog.filter(skinId),
            );
            c.restore();
          }
          c.restore();
          return;
        }
        c.drawPicture(_fallbackBody);
        _drawChargeGems(c, charges, startX: 45.0, y: 29.0, stepX: 11.0, radius: 4);
        _drawSpokedWheel(c, const Offset(20, 38), 12, distance / 12,
            tire: const Color(0xFF293C49), rim: const Color(0xFF55717C));
        _drawSpokedWheel(c, const Offset(80, 38), 12, distance / 12,
            tire: const Color(0xFF293C49), rim: const Color(0xFF55717C));
    }
  }

  // --- Shared Primitives ---

  static void _drawChargeGems(
    Canvas c,
    int charges, {
    double startX = 40.0,
    double y = 27.5,
    double stepX = 8.6,
    double radius = 2.4,
    Color activeColor = const Color(0xFFFFCF59),
    Color glowColor = const Color(0xFFFFF2BE),
  }) {
    for (var i = 0; i < 3; i++) {
      final center = Offset(startX + i * stepX, y);
      c.drawCircle(
        center,
        radius,
        _fill
          ..shader = null
          ..color = i < charges ? activeColor : const Color(0xFF36424A),
      );
      if (i < charges) {
        c.drawCircle(
          center - Offset(radius * 0.25, radius * 0.25),
          radius * 0.32,
          _fill..color = glowColor,
        );
      }
    }
  }

  static void _drawSpokedWheel(
    Canvas c,
    Offset center,
    double radius,
    double angle, {
    required Color tire,
    required Color rim,
    Color hub = const Color(0xFFFFC85B),
    bool knobby = false,
  }) {
    c.save();
    c.translate(center.dx, center.dy);
    if (knobby) {
      c.save();
      c.rotate(angle);
      for (int i = 0; i < 8; i++) {
        final a = i * (math.pi / 4);
        c.drawCircle(
          Offset(math.cos(a) * radius, math.sin(a) * radius),
          2.6,
          _fill..shader = null..color = tire,
        );
      }
      c.restore();
    }
    c.drawCircle(Offset.zero, radius, _fill..shader = null..color = tire);
    c.drawCircle(Offset.zero, radius * 0.68, _fill..color = rim);
    c.rotate(angle);
    for (var i = 0; i < 4; i++) {
      final a = i * math.pi / 2;
      c.drawLine(
        Offset.zero,
        Offset(math.cos(a) * radius * 0.58, math.sin(a) * radius * 0.58),
        _stroke..color = const Color(0xFFDEE9EA)..strokeWidth = 2.0,
      );
    }
    c.drawCircle(Offset.zero, radius * 0.34, _fill..color = hub);
    c.restore();
  }

  // --- 1. Aqua Hydro-Skiff (Lagoon Streamlined Speeder Boat) ---

  static void _rearHydroSkiff(Canvas c) {
    // Sleek gullwing tail fin + cushioned aqua seatback & chrome windshield.
    final fin = Path()
      ..moveTo(4, 18)
      ..lineTo(-4, 2)
      ..quadraticBezierTo(10, 4, 20, 15)
      ..close();
    c.drawPath(
      fin,
      _fill
        ..shader = Gradient.linear(const Offset(-4, 2), const Offset(20, 18), [
          const Color(0xFF9DFDF4),
          const Color(0xFF198C8F),
        ]),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(20, 5, 13, 18),
        const Radius.circular(5),
      ),
      _fill..shader = null..color = const Color(0xFF155E70),
    );
    // Curved tinted aero windshield in front of seat.
    final shield = Path()
      ..moveTo(64, 13)
      ..quadraticBezierTo(70, 2, 79, 4)
      ..lineTo(74, 15)
      ..close();
    c.drawPath(shield, _fill..color = const Color(0xBB90F7FF));
    c.drawPath(shield, _stroke..color = const Color(0xFF205E6B)..strokeWidth = 1.6);
  }

  static void _frontHydroSkiff(
    Canvas c, {
    required int charges,
    required double distance,
  }) {
    final hull = Path()
      ..moveTo(2, 22)
      ..quadraticBezierTo(28, 16, 65, 14)
      ..quadraticBezierTo(88, 14, 106, 25)
      ..quadraticBezierTo(92, 38, 16, 38)
      ..quadraticBezierTo(4, 34, 2, 22)
      ..close();
    c.drawPath(
      hull,
      _fill
        ..shader = Gradient.linear(
          const Offset(20, 14),
          const Offset(60, 38),
          const [Color(0xFF7DF7EA), Color(0xFF24A6A6), Color(0xFF0E606E)],
          const [0, .55, 1],
        ),
    );
    // Speed racing stripe along side hull.
    c.drawLine(
      const Offset(8, 28),
      const Offset(96, 25),
      _stroke..color = const Color(0xFFFFE585)..strokeWidth = 3.0,
    );
    // Rear glowing aqua hydro-turbine nozzle.
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4, 21, 9, 11),
        const Radius.circular(3),
      ),
      _fill..shader = null..color = const Color(0xFF2B4354),
    );
    c.drawOval(
      const Rect.fromLTWH(-8, 23, 6, 7),
      _fill..color = const Color(0xAA78FAFF),
    );
    c.drawPath(hull, _stroke..color = const Color(0xFF14424D)..strokeWidth = 1.8);
    _drawChargeGems(c, charges, startX: 41, y: 24, activeColor: const Color(0xFF9DFDF4));
    _drawSpokedWheel(
      c,
      const Offset(19, 37),
      11.0,
      distance / 11.0,
      tire: const Color(0xFF1A3A47),
      rim: const Color(0xFF53CBD0),
      hub: const Color(0xFFFFEB94),
    );
    _drawSpokedWheel(
      c,
      const Offset(80, 37),
      11.0,
      distance / 11.0,
      tire: const Color(0xFF1A3A47),
      rim: const Color(0xFF53CBD0),
      hub: const Color(0xFFFFEB94),
    );
  }

  // --- 2. Dune Buggy 4x4 (Sunset Off-Road Monster Buggy) ---

  static void _rearDuneBuggy(Canvas c) {
    // Tubular safari roll-cage arch behind seat + dual amber whip lights.
    final cage = Path()
      ..moveTo(15, 22)
      ..lineTo(22, 2)
      ..lineTo(44, 2)
      ..lineTo(66, 13);
    c.drawPath(
      cage,
      _stroke..color = const Color(0xFF3E2922)..strokeWidth = 4.2,
    );
    c.drawPath(
      cage,
      _stroke..color = const Color(0xFF94A8B3)..strokeWidth = 2.0,
    );
    // Steering wheel & backrest cushion.
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(20, 7, 11, 16),
        const Radius.circular(4),
      ),
      _fill..shader = null..color = const Color(0xFF7D2E25),
    );
    c.drawLine(
      const Offset(66, 20),
      const Offset(74, 6),
      _stroke..color = const Color(0xFF303842)..strokeWidth = 3,
    );
  }

  static void _frontDuneBuggy(
    Canvas c, {
    required int charges,
    required double distance,
  }) {
    final frame = Path()
      ..moveTo(6, 18)
      ..lineTo(30, 17)
      ..quadraticBezierTo(44, 20, 62, 18)
      ..lineTo(94, 15)
      ..lineTo(101, 28)
      ..lineTo(90, 36)
      ..lineTo(10, 36)
      ..close();
    c.drawPath(
      frame,
      _fill
        ..shader = Gradient.linear(
          const Offset(10, 15),
          const Offset(90, 36),
          const [Color(0xFFFF9B6A), Color(0xFFE6533C), Color(0xFF9E2720)],
          const [0, .55, 1],
        ),
    );
    // Steel front bull-bar & glowing amber off-road headlight.
    c.drawPath(
      Path()
        ..moveTo(95, 16)
        ..lineTo(105, 19)
        ..lineTo(103, 31)
        ..lineTo(92, 31),
      _stroke..color = const Color(0xFF474E59)..strokeWidth = 3.2,
    );
    c.drawCircle(const Offset(101, 21), 4.0, _fill..shader = null..color = const Color(0xFFFFE57F));
    c.drawPath(frame, _stroke..color = const Color(0xFF4A1811)..strokeWidth = 1.8);
    _drawChargeGems(c, charges, startX: 40, y: 27, activeColor: const Color(0xFFFFDF76));
    _drawSpokedWheel(
      c,
      const Offset(19, 36),
      13.0,
      distance / 13.0,
      tire: const Color(0xFF282B30),
      rim: const Color(0xFFE6A148),
      hub: const Color(0xFFFFF0A8),
      knobby: true,
    );
    _drawSpokedWheel(
      c,
      const Offset(79, 36),
      13.0,
      distance / 13.0,
      tire: const Color(0xFF282B30),
      rim: const Color(0xFFE6A148),
      hub: const Color(0xFFFFF0A8),
      knobby: true,
    );
  }

  // --- 3. Holo Hovercraft (Wheelless Floating Anti-Grav Speeder) ---

  static void _rearHovercraft(Canvas c) {
    // Twin angled stabilizer fins + glowing holographic canopy rim.
    final backFin = Path()
      ..moveTo(6, 17)
      ..lineTo(-2, 4)
      ..lineTo(19, 13)
      ..close();
    c.drawPath(backFin, _fill..shader = null..color = const Color(0xFF537BD6));
    c.drawPath(backFin, _stroke..color = const Color(0xFF243B73)..strokeWidth = 1.6);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(20, 6, 12, 16),
        const Radius.circular(5),
      ),
      _fill..color = const Color(0xFF2B3F70),
    );
  }

  static void _frontHovercraft(
    Canvas c, {
    required int charges,
    required double distance,
  }) {
    final bob = math.sin(distance * 0.08) * 2.2;
    c.save();
    c.translate(0, bob - 2.0);
    // Soft glowing anti-gravity cyan plasma shadow + repulsor beams below chassis.
    for (final rx in [23.0, 77.0]) {
      c.drawOval(
        Rect.fromCenter(center: Offset(rx, 44 - bob * 0.6), width: 28, height: 6.5),
        _fill..shader = null..color = const Color(0x555CF6FF),
      );
      c.drawOval(
        Rect.fromCenter(center: Offset(rx, 37), width: 22, height: 8),
        _fill..color = const Color(0xFF34476B),
      );
      c.drawOval(
        Rect.fromCenter(center: Offset(rx, 39), width: 14, height: 4),
        _fill..color = const Color(0xFF92FAFF),
      );
    }
    final saucer = Path()
      ..moveTo(-2, 24)
      ..quadraticBezierTo(16, 15, 58, 16)
      ..quadraticBezierTo(90, 14, 106, 26)
      ..quadraticBezierTo(96, 35, 16, 35)
      ..quadraticBezierTo(0, 33, -2, 24)
      ..close();
    c.drawPath(
      saucer,
      _fill
        ..shader = Gradient.linear(
          const Offset(10, 15),
          const Offset(90, 35),
          const [Color(0xFFF3FBFF), Color(0xFFB5DCF2), Color(0xFF5D87B8)],
          const [0, .5, 1],
        ),
    );
    // Neon plasma strip around hovercraft prow & flank.
    c.drawPath(
      Path()..moveTo(4, 26)..quadraticBezierTo(54, 29, 102, 26),
      _stroke..color = const Color(0xFF3BF0FF)..strokeWidth = 3.2,
    );
    c.drawPath(saucer, _stroke..color = const Color(0xFF28436B)..strokeWidth = 1.8);
    _drawChargeGems(c, charges, startX: 41, y: 21, activeColor: const Color(0xFF6EF8FF));
    c.restore();
  }

  // --- 4. Steam Express (Vintage Brass & Crimson Steam Locomotive) ---

  static void _rearSteamLoco(Canvas c) {
    // Tall cab roofline & rear steam caboose arch.
    final cab = Path()
      ..moveTo(14, 22)
      ..lineTo(14, 0)
      ..quadraticBezierTo(28, -4, 38, 2)
      ..lineTo(38, 22)
      ..close();
    c.drawPath(cab, _fill..shader = null..color = const Color(0xFF8C2122));
    c.drawPath(cab, _stroke..color = const Color(0xFF3E1212)..strokeWidth = 1.8);
    c.drawOval(
      const Rect.fromLTWH(11, -3, 30, 6),
      _fill..color = const Color(0xFFFFD066),
    );
    // Flared brass chimney smokestack up front with soft white steam puff!
    final stack = Path()
      ..moveTo(81, 14)
      ..lineTo(79, -2)
      ..lineTo(91, -2)
      ..lineTo(89, 14)
      ..close();
    c.drawPath(stack, _fill..color = const Color(0xFF3C3C47));
    c.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(77, -5, 16, 4.5), const Radius.circular(2)),
      _fill..color = const Color(0xFFF3B748),
    );
    c.drawCircle(const Offset(81, -10), 4.5, _fill..color = const Color(0xCCFFFFFF));
    c.drawCircle(const Offset(73, -13), 5.5, _fill..color = const Color(0x99FFFFFF));
  }

  static void _frontSteamLoco(
    Canvas c, {
    required int charges,
    required double distance,
  }) {
    // Cowcatcher striped bumper prow on front.
    final cowcatcher = Path()
      ..moveTo(92, 22)
      ..lineTo(107, 36)
      ..lineTo(88, 36)
      ..close();
    c.drawPath(cowcatcher, _fill..shader = null..color = const Color(0xFF454A54));
    c.drawPath(cowcatcher, _stroke..color = const Color(0xFF1F2229)..strokeWidth = 1.6);

    final boiler = Path()
      ..moveTo(6, 15)
      ..lineTo(30, 16)
      ..quadraticBezierTo(45, 19, 63, 17)
      ..lineTo(95, 13)
      ..quadraticBezierTo(101, 23, 94, 34)
      ..lineTo(8, 35)
      ..close();
    c.drawPath(
      boiler,
      _fill
        ..shader = Gradient.linear(
          const Offset(8, 13),
          const Offset(80, 35),
          const [Color(0xFFE04842), Color(0xFFA62226), Color(0xFF5E1418)],
          const [0, .55, 1],
        ),
    );
    // Brass boiler bands + warm locomotive headlamp.
    for (final bx in [72.0, 86.0]) {
      c.drawLine(
        Offset(bx, 15),
        Offset(bx, 33),
        _stroke..color = const Color(0xFFFFD873)..strokeWidth = 2.6,
      );
    }
    c.drawCircle(const Offset(96, 20), 3.8, _fill..shader = null..color = const Color(0xFFFFEE96));
    c.drawPath(boiler, _stroke..color = const Color(0xFF3E1212)..strokeWidth = 1.8);
    _drawChargeGems(c, charges, startX: 39, y: 26, activeColor: const Color(0xFFFFD873));

    _drawSpokedWheel(
      c,
      const Offset(21, 36),
      13.0,
      distance / 13.0,
      tire: const Color(0xFF9E2124),
      rim: const Color(0xFF424752),
      hub: const Color(0xFFFFCF59),
    );
    _drawSpokedWheel(
      c,
      const Offset(77, 38),
      10.5,
      distance / 10.5,
      tire: const Color(0xFF9E2124),
      rim: const Color(0xFF424752),
      hub: const Color(0xFFFFCF59),
    );
    // Steel coupling rod connecting rear drive wheel and front wheel!
    final crankX = math.cos(distance / 13.0) * 5.0;
    final crankY = math.sin(distance / 13.0) * 5.0;
    c.drawLine(
      Offset(21 + crankX, 36 + crankY),
      Offset(77 + crankX, 38 + crankY),
      _stroke..color = const Color(0xFFE6EDF0)..strokeWidth = 3.0,
    );
  }
}
