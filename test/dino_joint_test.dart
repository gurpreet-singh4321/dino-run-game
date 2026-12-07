import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:dino_run_epochs/skins/new_dino_skin.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Painted torso, knees, ankles and feet remain one connected silhouette',
    () async {
      await NewDinoSkin.preload();
      for (var sample = 0; sample < 20; sample++) {
        final skin = NewDinoSkin();
        final idle = sample == 16 || sample == 17;
        final jumping = sample >= 18;
        skin.advanceMotion(
          1,
          speed: 200,
          velocityY: jumping ? -220 : 0,
          grounded: !jumping,
          idle: idle,
        );
        skin.motion.phase = (sample % 16) / 16;
        if (sample == 17) {
          for (var i = 0; i < 420; i++) {
            skin.advanceMotion(
              1 / 120,
              speed: 0,
              velocityY: 0,
              grounded: true,
              idle: true,
            );
          }
        } else if (jumping) {
          skin.onJump(doubleJump: sample == 19);
          for (var i = 0; i < 12; i++) {
            skin.advanceMotion(
              1 / 60,
              speed: 260,
              velocityY: -220,
              grounded: false,
            );
          }
        }
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        skin.renderCharacter(canvas, const ui.Size(200, 240), 0);
        final picture = recorder.endRecording();
        final image = await picture.toImage(200, 240);
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final bytes = data.buffer.asUint8List();
        final visited = <int>{};
        final queue = <int>[160 * 200 + 120]; // Interior of the torso.
        for (var cursor = 0; cursor < queue.length; cursor++) {
          final pixel = queue[cursor];
          if (pixel < 0 ||
              pixel >= 200 * 240 ||
              visited.contains(pixel) ||
              bytes[pixel * 4 + 3] < 100) {
            continue;
          }
          visited.add(pixel);
          final x = pixel % 200, y = pixel ~/ 200;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              if (x + dx >= 0 && x + dx < 200 && y + dy >= 0 && y + dy < 240) {
                queue.add((y + dy) * 200 + x + dx);
              }
            }
          }
        }
        for (final far in [false, true]) {
          final foot = skin.motion.foot(far);
          final pixel =
              ((foot.dy - 1) * 2).round() * 200 + (foot.dx * 2).round();
          expect(
            visited.contains(pixel),
            isTrue,
            reason: 'Detached ankle at sample $sample, far=$far',
          );
          // A connected toe can still hide a pinched or split ankle. Check
          // a solid band through the rotating shin-to-heel attachment too.
          final ankle = foot - const ui.Offset(0, 8);
          final angle = skin.motion.footAngle(far);
          for (var y = -2; y <= 4; y++) {
            for (var x = -2; x <= 2; x++) {
              final point =
                  ankle +
                  ui.Offset(
                    x * math.cos(angle) - y * math.sin(angle),
                    x * math.sin(angle) + y * math.cos(angle) + 8,
                  );
              final bandPixel =
                  (point.dy * 2).round() * 200 + (point.dx * 2).round();
              expect(
                bytes[bandPixel * 4 + 3],
                greaterThanOrEqualTo(240),
                reason: 'Split ankle band at sample $sample, far=$far ($x,$y)',
              );
            }
          }
        }
        // Every opaque pixel of the far/left forearm (x >= 148, chest/belly y 120..185)
        // must belong to the same connected silhouette as the torso.
        for (var py = 120; py <= 185; py++) {
          for (var px = 148; px < 190; px++) {
            final idx = py * 200 + px;
            if (bytes[idx * 4 + 3] >= 200) {
              expect(
                visited.contains(idx),
                isTrue,
                reason: 'Floating far arm/hand pixel at ($px,$py) sample $sample',
              );
            }
          }
        }
        image.dispose();
        picture.dispose();
      }
    },
  );

  test(
    'Yawn and damage mouth cover blends seamlessly inside jawline without spillover',
    () async {
      await NewDinoSkin.preload();

      Future<(ui.Image, List<int>)> capture(String mode) async {
        final skin = NewDinoSkin();
        if (mode == 'base') {
          skin.advanceMotion(0.05, speed: 200, velocityY: 0, grounded: true);
        } else if (mode == 'yawn') {
          skin.motion.idleTime = 4.5;
          skin.advanceMotion(1 / 120, speed: 0, velocityY: 0, grounded: true, idle: true);
          skin.motion.yawn = 1.0;
        } else if (mode == 'damage') {
          skin.onDamage();
          skin.advanceMotion(0.08, speed: 200, velocityY: 0, grounded: true);
        } else if (mode == 'magnet') {
          skin.setPowerState(magnet: true);
          skin.advanceMotion(0.05, speed: 200, velocityY: 0, grounded: true);
        }
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        skin.renderCharacter(canvas, const ui.Size(200, 240), 0);
        final pic = recorder.endRecording();
        final img = await pic.toImage(200, 240);
        pic.dispose();
        final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .buffer
            .asUint8List();
        return (img, bytes);
      }

      final (baseImg, baseBytes) = await capture('base');
      final (yawnImg, yawnBytes) = await capture('yawn');
      final (dmgImg, dmgBytes) = await capture('damage');
      final (magImg, magBytes) = await capture('magnet');

      if (const bool.fromEnvironment('SAVE_DINO_CHECK')) {
        final stripRec = ui.PictureRecorder();
        final c = ui.Canvas(stripRec);
        c.drawColor(const ui.Color(0xFFF6EAD1), ui.BlendMode.src);
        c.drawImage(baseImg, const ui.Offset(0, 0), ui.Paint());
        c.drawImage(yawnImg, const ui.Offset(200, 0), ui.Paint());
        c.drawImage(dmgImg, const ui.Offset(400, 0), ui.Paint());
        c.drawImage(magImg, const ui.Offset(600, 0), ui.Paint());
        final p = stripRec.endRecording();
        final outImg = await p.toImage(800, 240);
        p.dispose();
        final png = await outImg.toByteData(format: ui.ImageByteFormat.png);
        outImg.dispose();
        final outFile = File(
          'C:/Users/gurpr/.gemini/antigravity/brain/d0869baf-7d74-4eb9-bc63-e951e3ec4d8b/scratch/dino_face_check.png',
        );
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(png!.buffer.asUint8List());
      }

      // Just outside the chin/jaw at max head extents must stay transparent
      // (verifying the mouth cover patch stays well inside the silhouette).
      for (int py = 128; py < 142; py++) {
        for (int px = 188; px < 198; px++) {
          final baseA = baseBytes[(py * 200 + px) * 4 + 3];
          if (baseA == 0) {
            expect(
              yawnBytes[(py * 200 + px) * 4 + 3],
              lessThanOrEqualTo(5),
              reason: 'yawn spilled opaque pixels outside chin at ($px,$py)',
            );
          }
        }
      }
      // During damage (jaw rotates downward slightly), far-outer cheek/chin edge must remain clear.
      for (int py = 136; py < 148; py++) {
        for (int px = 188; px < 198; px++) {
          expect(
            dmgBytes[(py * 200 + px) * 4 + 3],
            lessThanOrEqualTo(5),
            reason: 'damage spilled opaque pixels outside chin at ($px,$py)',
          );
        }
      }

      // Magnet powerup must keep head silhouette height unchanged (no head swelling).
      int headTopRow(List<int> rgba) {
        for (int y = 0; y < 80; y++) {
          for (int x = 30; x < 170; x++) {
            if (rgba[(y * 200 + x) * 4 + 3] > 180) return y;
          }
        }
        return -1;
      }

      expect(headTopRow(magBytes), equals(headTopRow(baseBytes)));

      baseImg.dispose();
      yawnImg.dispose();
      dmgImg.dispose();
      magImg.dispose();
    },
  );
}
