import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Palette finish for Dino's scales, crests, legs, and belly highlight.
class DinoCoat {
  final String id;
  final String name;
  final int price;
  final Color primaryColor;
  final Color highlightColor;
  final Color shadowColor;
  final Color farTint;
  final double targetHueDeg;
  final double satScale;
  final double valScale;
  final double valBias;
  final double pastelLift;
  final double crestHueDeg;
  final double bellyTintMix;
  final Color bellyTintColor;

  const DinoCoat({
    required this.id,
    required this.name,
    required this.price,
    required this.primaryColor,
    required this.highlightColor,
    required this.shadowColor,
    required this.farTint,
    required this.targetHueDeg,
    required this.satScale,
    required this.valScale,
    this.valBias = 0.0,
    this.pastelLift = 0.0,
    required this.crestHueDeg,
    this.bellyTintMix = 0.0,
    this.bellyTintColor = const Color(0xFFFFF9CE),
  });

  bool get isDefault => id == 'sunny_gold';

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  static (int r, int g, int b) _hsvToRgb(double hDeg, double s, double v) {
    final h = ((hDeg % 360.0) + 360.0) % 360.0;
    final c = v * s;
    final x = c * (1.0 - (((h / 60.0) % 2.0) - 1.0).abs());
    final m = v - c;
    double rf = 0, gf = 0, bf = 0;
    if (h < 60) {
      rf = c;
      gf = x;
    } else if (h < 120) {
      rf = x;
      gf = c;
    } else if (h < 180) {
      gf = c;
      bf = x;
    } else if (h < 240) {
      gf = x;
      bf = c;
    } else if (h < 300) {
      rf = x;
      bf = c;
    } else {
      rf = c;
      bf = x;
    }
    return (
      ((rf + m) * 255.0).round().clamp(0, 255),
      ((gf + m) * 255.0).round().clamp(0, 255),
      ((bf + m) * 255.0).round().clamp(0, 255),
    );
  }

  /// Remaps a straight sRGB [Color] using the same HSV bands used on the rig.
  Color remapColor(Color color) {
    if (isDefault) return color;
    final a = (color.a * 255.0).round().clamp(0, 255);
    if (a < 8) return color;
    final r = (color.r * 255.0).round().clamp(0, 255);
    final g = (color.g * 255.0).round().clamp(0, 255);
    final b = (color.b * 255.0).round().clamp(0, 255);
    final (nr, ng, nb) = _remapStraightRgb(r, g, b);
    return Color.fromARGB(a, nr, ng, nb);
  }

  (int, int, int) _remapStraightRgb(int r, int g, int b) {
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final delta = maxC - minC;
    final v = maxC / 255.0;
    if (v < 0.30 || delta < 14) return (r, g, b);

    final s = delta / maxC;
    double h;
    if (maxC == r) {
      h = 60.0 * (((g - b) / delta) % 6.0);
    } else if (maxC == g) {
      h = 60.0 * (((b - r) / delta) + 2.0);
    } else {
      h = 60.0 * (((r - g) / delta) + 4.0);
    }
    if (h < 0) h += 360.0;

    // Primary yellow/gold skin band [30..70 deg], preserving dark ink outlines & whites.
    final hScale =
        _smoothstep(26.0, 33.0, h) * (1.0 - _smoothstep(67.0, 75.0, h));
    final sScale = _smoothstep(0.28, 0.42, s);
    final vScale = _smoothstep(0.32, 0.46, v);
    final scaleW = hScale * sScale * vScale;

    // Dorsal orange-amber crest spines [14..28 deg] at high saturation, sparing blush cheeks.
    final hCrest =
        _smoothstep(10.0, 16.0, h) * (1.0 - _smoothstep(26.0, 32.0, h));
    final sCrest = _smoothstep(0.75, 0.86, s);
    final vCrest = _smoothstep(0.45, 0.60, v);
    final crestW = (hCrest * sCrest * vCrest) * (1.0 - scaleW);

    // Subtle cream belly harmonization on icy/volcanic/cosmic palettes.
    double bellyW = 0.0;
    if (bellyTintMix > 0) {
      final hBelly =
          _smoothstep(30.0, 38.0, h) * (1.0 - _smoothstep(66.0, 74.0, h));
      final sBelly =
          _smoothstep(0.09, 0.16, s) * (1.0 - _smoothstep(0.28, 0.38, s));
      final vBelly = _smoothstep(0.80, 0.90, v);
      bellyW = hBelly * sBelly * vBelly * bellyTintMix;
    }

    if (scaleW < 0.004 && crestW < 0.004 && bellyW < 0.004) {
      return (r, g, b);
    }

    double rf = r.toDouble(), gf = g.toDouble(), bf = b.toDouble();
    if (scaleW >= 0.004) {
      final shiftedHue = targetHueDeg + (h - 50.0) * 0.55;
      final shiftedSat = (s * satScale).clamp(0.0, 1.0);
      final shiftedVal = (v * valScale + valBias).clamp(0.0, 1.0);
      var (tr, tg, tb) = _hsvToRgb(shiftedHue, shiftedSat, shiftedVal);
      if (pastelLift > 0) {
        final lift = pastelLift * (0.45 + 0.55 * v);
        tr = (tr + (255 - tr) * lift).round().clamp(0, 255);
        tg = (tg + (255 - tg) * lift).round().clamp(0, 255);
        tb = (tb + (255 - tb) * lift).round().clamp(0, 255);
      }
      rf = rf + (tr - rf) * scaleW;
      gf = gf + (tg - gf) * scaleW;
      bf = bf + (tb - bf) * scaleW;
    }
    if (crestW >= 0.004) {
      final (cr, cg, cb) = _hsvToRgb(
        crestHueDeg + (h - 20.0) * 0.4,
        (s * 0.96).clamp(0.0, 1.0),
        (v * 1.02).clamp(0.0, 1.0),
      );
      rf = rf + (cr - rf) * crestW;
      gf = gf + (cg - gf) * crestW;
      bf = bf + (cb - bf) * crestW;
    }
    if (bellyW >= 0.004) {
      final br = bellyTintColor.r * 255.0;
      final bg = bellyTintColor.g * 255.0;
      final bb = bellyTintColor.b * 255.0;
      rf = rf + (br - rf) * bellyW;
      gf = gf + (bg - gf) * bellyW;
      bf = bf + (bb - bf) * bellyW;
    }
    return (
      rf.round().clamp(0, 255),
      gf.round().clamp(0, 255),
      bf.round().clamp(0, 255),
    );
  }

  /// Creates a palette-shifted copy of [source] (expects premultiplied RGBA8888).
  Future<Image> bakeRigImage(Image source) async {
    if (isDefault) return source;
    final byteData = await source.toByteData(format: ImageByteFormat.rawRgba);
    if (byteData == null) return source;
    final bytes = Uint8List.fromList(byteData.buffer.asUint8List());
    for (int i = 0; i < bytes.length; i += 4) {
      final a = bytes[i + 3];
      if (a < 8) continue;
      final int r, g, b;
      if (a == 255) {
        r = bytes[i];
        g = bytes[i + 1];
        b = bytes[i + 2];
      } else {
        final invA = 255.0 / a;
        r = (bytes[i] * invA).round().clamp(0, 255);
        g = (bytes[i + 1] * invA).round().clamp(0, 255);
        b = (bytes[i + 2] * invA).round().clamp(0, 255);
      }
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      if (maxC < 76 || maxC - minC < 14) continue;
      final (nr, ng, nb) = _remapStraightRgb(r, g, b);
      if (nr == r && ng == g && nb == b) continue;
      if (a == 255) {
        bytes[i] = nr;
        bytes[i + 1] = ng;
        bytes[i + 2] = nb;
      } else {
        final alphaF = a / 255.0;
        bytes[i] = (nr * alphaF).round().clamp(0, a);
        bytes[i + 1] = (ng * alphaF).round().clamp(0, a);
        bytes[i + 2] = (nb * alphaF).round().clamp(0, a);
      }
    }
    final completer = Completer<Image>();
    decodeImageFromPixels(
      bytes,
      source.width,
      source.height,
      PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

class DinoCoatCatalog {
  static const List<DinoCoat> items = [
    DinoCoat(
      id: 'sunny_gold',
      name: 'Sunny Gold',
      price: 0,
      primaryColor: Color(0xFFFFD428),
      highlightColor: Color(0xFFFFF59E),
      shadowColor: Color(0xFFD68C14),
      farTint: Color(0xFFF6D26E),
      targetHueDeg: 50,
      satScale: 1.0,
      valScale: 1.0,
      crestHueDeg: 20,
    ),
    DinoCoat(
      id: 'frost_blue',
      name: 'Glacial Frost',
      price: 260,
      primaryColor: Color(0xFF8BE8FF),
      highlightColor: Color(0xFFE3FBFF),
      shadowColor: Color(0xFF4BA8CF),
      farTint: Color(0xFFD6F3FF),
      targetHueDeg: 194,
      satScale: 0.48,
      valScale: 1.03,
      valBias: 0.11,
      pastelLift: 0.22,
      crestHueDeg: 214,
      bellyTintMix: 0.46,
      bellyTintColor: Color(0xFFF2FCFF),
    ),
    DinoCoat(
      id: 'volcano_ember',
      name: 'Volcano Ember',
      price: 340,
      primaryColor: Color(0xFFFF9B6A),
      highlightColor: Color(0xFFFFE0AD),
      shadowColor: Color(0xFFE0603B),
      farTint: Color(0xFFFFD8C8),
      targetHueDeg: 24,
      satScale: 0.58,
      valScale: 1.04,
      valBias: 0.12,
      pastelLift: 0.18,
      crestHueDeg: 46,
      bellyTintMix: 0.35,
      bellyTintColor: Color(0xFFFFF0D1),
    ),
    DinoCoat(
      id: 'forest_emerald',
      name: 'Forest Emerald',
      price: 280,
      primaryColor: Color(0xFF7BE89A),
      highlightColor: Color(0xFFD8FFD2),
      shadowColor: Color(0xFF3DA664),
      farTint: Color(0xFFD6F7DE),
      targetHueDeg: 130,
      satScale: 0.50,
      valScale: 1.03,
      valBias: 0.10,
      pastelLift: 0.20,
      crestHueDeg: 162,
      bellyTintMix: 0.38,
      bellyTintColor: Color(0xFFF1FFE6),
    ),
    DinoCoat(
      id: 'cosmic_nebula',
      name: 'Cosmic Nebula',
      price: 460,
      primaryColor: Color(0xFFC59BFF),
      highlightColor: Color(0xFFF0DCFF),
      shadowColor: Color(0xFF7B4EC9),
      farTint: Color(0xFFE9D8FF),
      targetHueDeg: 274,
      satScale: 0.42,
      valScale: 1.04,
      valBias: 0.13,
      pastelLift: 0.24,
      crestHueDeg: 320,
      bellyTintMix: 0.44,
      bellyTintColor: Color(0xFFF9F0FF),
    ),
  ];

  static DinoCoat get fallback => items.first;

  static DinoCoat? find(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }
}
