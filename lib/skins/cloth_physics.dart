import 'dart:math' as math;
import 'dart:ui';

/// Lightweight zero-allocation 2D Verlet ribbon for dynamic scarves, bandanas,
/// and capes running cleanly at 120+ FPS.
class ClothRibbon {
  final int count;
  final double segmentLength;
  final double gravity;
  final double drag;
  final double turbulence;
  final List<Offset> nodes;
  final List<Offset> _prev;
  Offset _lastAnchor = Offset.zero;
  bool _initialized = false;

  ClothRibbon({
    this.count = 5,
    this.segmentLength = 7.5,
    this.gravity = 190.0,
    this.drag = 0.94,
    this.turbulence = 1.0,
  }) : nodes = List<Offset>.filled(count, Offset.zero),
       _prev = List<Offset>.filled(count, Offset.zero) {
    reset();
  }

  void reset([Offset anchor = Offset.zero]) {
    _lastAnchor = anchor;
    for (int i = 0; i < count; i++) {
      final p = Offset(anchor.dx - i * segmentLength * 0.92, anchor.dy + i * 1.4);
      nodes[i] = p;
      _prev[i] = p;
    }
    _initialized = true;
  }

  void step(
    double dt, {
    required Offset anchor,
    required double windX,
    double? windY,
    double verticalVel = 0.0,
    double time = 0.0,
    int iterations = 4,
  }) {
    if (dt <= 0) return;
    if (!_initialized || (anchor - _lastAnchor).distanceSquared > 3600.0) {
      reset(anchor);
    }
    _lastAnchor = anchor;

    final clampedDt = dt.clamp(0.0, 1 / 60);
    final dtSq = clampedDt * clampedDt;
    final ayBase = windY ?? gravity;
    final windMag = math.sqrt(windX * windX + (windY != null ? windY * windY * 0.25 : 0.0));

    nodes[0] = anchor;
    _prev[0] = anchor;

    for (int i = 1; i < count; i++) {
      final curr = nodes[i];
      final old = _prev[i];
      final vx = (curr.dx - old.dx) * drag;
      final vy = (curr.dy - old.dy) * drag;
      _prev[i] = curr;

      final frac = i / (count - 1);
      final flutterFreq = 4.2 + (windMag * 0.032).clamp(0.0, 14.0);
      final waveY =
          math.sin(time * flutterFreq - i * 1.25) *
          (28.0 + windMag * 0.65) *
          frac *
          turbulence;
      final waveX = math.cos(time * flutterFreq * 0.7 - i * 0.9) * 18.0 * frac * turbulence;

      final ax = windX * (0.75 + 0.45 * frac) + waveX;
      final ay = ayBase - verticalVel * 0.55 + waveY;

      nodes[i] = Offset(
        curr.dx + vx + ax * dtSq,
        curr.dy + vy + ay * dtSq,
      );
    }

    for (int iter = 0; iter < iterations; iter++) {
      nodes[0] = anchor;
      for (int i = 0; i < count - 1; i++) {
        final a = nodes[i];
        final b = nodes[i + 1];
        final dx = b.dx - a.dx;
        final dy = b.dy - a.dy;
        final distSq = dx * dx + dy * dy;
        if (distSq < 1e-6) {
          nodes[i + 1] = Offset(a.dx - segmentLength, a.dy);
          continue;
        }
        final dist = math.sqrt(distSq);
        final diff = (dist - segmentLength) / dist;
        if (i == 0) {
          nodes[i + 1] = Offset(b.dx - dx * diff, b.dy - dy * diff);
        } else {
          final half = diff * 0.5;
          nodes[i] = Offset(a.dx + dx * half, a.dy + dy * half);
          nodes[i + 1] = Offset(b.dx - dx * half, b.dy - dy * half);
        }
      }
    }
  }
}

/// Damped secondary spring for hat feathers, pom-poms, leaf tips, and packs.
class AccessorySpring {
  double value = 0.0;
  double velocity = 0.0;
  final double stiffness;
  final double damping;

  AccessorySpring({this.stiffness = 180.0, this.damping = 14.0});

  void reset() {
    value = 0.0;
    velocity = 0.0;
  }

  void kick(double impulse) {
    velocity = (velocity + impulse).clamp(-25.0, 25.0);
  }

  void step(double dt, double target) {
    if (dt <= 0) return;
    final clampedDt = dt.clamp(0.0, 1 / 60);
    final force = (target - value) * stiffness - velocity * damping;
    velocity += force * clampedDt;
    value = (value + velocity * clampedDt).clamp(-12.0, 12.0);
  }
}
