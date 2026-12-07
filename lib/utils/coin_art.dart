import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

/// One cached stamped coin face for the wallet, HUD and spinning pickups.
class CoinArt {
  static final ui.Picture _face = _record();
  static ui.Picture _record() {
    final recorder = ui.PictureRecorder();
    _paint(Canvas(recorder), const Size(28, 28));
    return recorder.endRecording();
  }

  static void draw(Canvas canvas, Rect bounds) {
    canvas.save();
    canvas.translate(bounds.left, bounds.top);
    canvas.scale(bounds.width / 28, bounds.height / 28);
    canvas.drawPicture(_face);
    canvas.restore();
  }

  static void _paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);
    // Warm depth rim shadow
    canvas.drawOval(
      const Rect.fromLTWH(2, 4, 24, 23),
      Paint()..color = const Color(0xFF9C661A),
    );
    // Radiant Mario-style gold coin face
    canvas.drawOval(
      const Rect.fromLTWH(2, 1, 24, 23),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF28C), Color(0xFFFFCA36), Color(0xFFD99018)],
          stops: [0.0, 0.52, 1.0],
        ).createShader(const Rect.fromLTWH(2, 1, 24, 23)),
    );
    // Top-left glossy specular arc
    canvas.drawArc(
      const Rect.fromLTWH(4.5, 3.2, 19, 18.5),
      3.55,
      1.35,
      false,
      Paint()
        ..color = const Color(0xCCFFFDF0)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0,
    );
    // Crisp dark toy-box exterior rim for readability over bright sky/rays
    canvas.drawOval(
      const Rect.fromLTWH(2, 1, 24, 23),
      Paint()
        ..color = const Color(0xFF452706)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(
      const Offset(14, 12),
      8.5,
      Paint()
        ..color = const Color(0xFF9E681E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final stamp = Paint()..color = const Color(0xFF9E651B);
    canvas.drawOval(const Rect.fromLTWH(10, 11, 8, 7), stamp);
    for (final point in [
      const Offset(9, 9),
      const Offset(14, 7),
      const Offset(19, 9),
    ]) {
      canvas.drawCircle(point, 2, stamp);
    }
    canvas.restore();
  }
}
