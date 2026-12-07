import 'dart:math' as math;
import 'dart:ui';

import 'cloth_physics.dart';

enum DinoAnimationState {
  idle,
  run,
  jump,
  doubleJump,
  fall,
  land,
  damage,
  rocket,
}

enum DinoPowerState { none, shield, magnet, giant }

/// Continuous motion in a 100 x 120 design space. No sprite-frame timer.
class DinoMotion {
  bool driving = false;
  double drivingMix = 0;
  double phase = 0;
  double time = 0;
  double run = 0;
  double air = 0;
  double spaceMix = 0;
  double spacePitch = 0;
  double fall = 0;
  double landing = 0;
  double launch = 0;
  double frequency = 2.4;
  DinoAnimationState state = DinoAnimationState.idle;
  DinoPowerState power = DinoPowerState.none;
  double damage = 0;
  double accessoryLag = 0;
  double idleTime = 0;
  double yawn = 0;
  double look = 0;
  double wave = 0;
  double wag = 0;
  double stretch = 0;
  double bounce = 0;
  double _damageAge = 1;
  bool _doubleJump = false;
  bool _grounded = true;
  double _landingAge = 1;
  double _launchAge = 1;

  /// Verlet cloth ribbons for scarves, bandanas, and layered capes.
  final ClothRibbon scarfCloth = ClothRibbon(
    count: 5,
    segmentLength: 5.8,
    gravity: 165,
    drag: 0.968,
    turbulence: 1.05,
  );
  final ClothRibbon capeUpperCloth = ClothRibbon(
    count: 5,
    segmentLength: 7.4,
    gravity: 185,
    drag: 0.965,
    turbulence: 1.1,
  );
  final ClothRibbon capeLowerCloth = ClothRibbon(
    count: 5,
    segmentLength: 7.0,
    gravity: 195,
    drag: 0.968,
    turbulence: 0.88,
  );

  /// Secondary spring oscillators for hats, feathers, pom-poms, and backpacks.
  final AccessorySpring hatSpring = AccessorySpring(
    stiffness: 195,
    damping: 12,
  );
  final AccessorySpring packSpring = AccessorySpring(
    stiffness: 165,
    damping: 11,
  );

  DinoMotion() {
    resetCloth();
  }

  /// Settles ribbons into a natural gentle resting breeze curve for frame 0.
  void resetCloth() {
    scarfCloth.reset();
    capeUpperCloth.reset();
    capeLowerCloth.reset();
    hatSpring.reset();
    packSpring.reset();
    for (int i = 0; i < 16; i++) {
      scarfCloth.step(1 / 60, anchor: Offset.zero, windX: -48, time: i / 60);
      capeUpperCloth.step(
        1 / 60,
        anchor: Offset.zero,
        windX: -52,
        time: i / 60 + 0.35,
      );
      capeLowerCloth.step(
        1 / 60,
        anchor: Offset.zero,
        windX: -44,
        time: i / 60 + 0.72,
      );
    }
  }

  static double ease(double x) => x * x * (3 - 2 * x);
  static double follow(double from, double to, double rate, double dt) =>
      to + (from - to) * math.exp(-rate * dt);

  void jump({bool doubleJump = false}) {
    _launchAge = 0;
    _doubleJump = doubleJump;
    hatSpring.kick(doubleJump ? -3.0 : -2.2);
    packSpring.kick(doubleJump ? -2.6 : -1.9);
    state = doubleJump
        ? DinoAnimationState.doubleJump
        : DinoAnimationState.jump;
  }

  void hit() {
    _damageAge = 0;
    hatSpring.kick(3.2);
    packSpring.kick(2.8);
    state = DinoAnimationState.damage;
  }

  void update(
    double dt, {
    required double speed,
    required double velocityY,
    required bool grounded,
    bool idle = false,
    bool space = false,
    double characterWidth = 80,
  }) {
    if (dt <= 0) return;
    // Substeps keep landing envelopes and blends stable across frame rates.
    final steps = (dt / (1 / 120)).ceil().clamp(1, 120);
    final step = dt / steps;
    if (grounded && !_grounded && !idle) {
      _landingAge = 0;
      hatSpring.kick(-3.4);
      packSpring.kick(-3.0);
      // Preserve the stride phase: resetting it makes the limbs pop on impact.
    }
    if (!grounded && _grounded && !space && !idle && _launchAge > .18) jump();
    _grounded = grounded;
    for (int i = 0; i < steps; i++) {
      time += step;
      drivingMix = follow(drivingMix, driving ? 1 : 0, 20, step);
      idleTime = idle ? idleTime + step : 0;
      final beat = idleTime % 26;
      double gesture(double start, double duration) =>
          idle && beat > start && beat < start + duration
          ? math
                .pow(math.sin(math.pi * (beat - start) / duration), 2)
                .toDouble()
          : 0;
      double doubleBeat(double start, double duration) =>
          idle && beat > start && beat < start + duration
          ? math
                .pow(math.sin(math.pi * 2 * (beat - start) / duration), 2)
                .toDouble()
          : 0;
      yawn = follow(yawn, gesture(3.5, 2.0), 18, step);
      look = follow(look, gesture(8, 3) * math.sin((beat - 8) * 2), 14, step);
      wave = follow(wave, gesture(12, 3), 16, step);
      wag = follow(
        wag,
        math.max(gesture(0.6, 2.2), gesture(16, 2.2)),
        16,
        step,
      );
      stretch = follow(stretch, gesture(19, 2.8), 14, step);
      bounce = follow(bounce, doubleBeat(22.5, 2.4), 18, step);
      _landingAge += step;
      _launchAge += step;
      _damageAge += step;
      accessoryLag = follow(
        accessoryLag,
        (velocityY / 600).clamp(-.18, .18),
        8,
        step,
      );
      // Art-directed cadence: short legs must not turn into a high-speed blur.
      // Scenery speed is exaggerated; exact foot/world matching is secondary.
      final targetFrequency = (1.8 + speed / 500).clamp(1.8, 3.2);
      frequency = follow(frequency, targetFrequency, 10, step);
      run = follow(
        run,
        !idle && grounded && !space && !driving ? 1 : 0,
        14,
        step,
      );
      air = follow(air, !grounded && !idle ? 1 : 0, 20, step);
      // Smoothly extend legs before landing instead of snapping at the apex.
      fall = follow(fall, ((velocityY + 80) / 500).clamp(0, 1), 12, step);
      spaceMix = follow(spaceMix, space ? 1 : 0, 12, step);
      spacePitch = follow(
        spacePitch,
        space ? (velocityY / 700).clamp(-0.26, 0.28) : 0.0,
        10,
        step,
      );
      if (!idle && grounded && !space) phase = (phase + frequency * step) % 1;

      final strideWave = math.sin(phase * math.pi * 4);
      final airLag = (velocityY / 620).clamp(-.28, .28) + strideWave * 0.14 * run;
      hatSpring.step(step, airLag + look * 0.08 - bounce * 0.14);
      packSpring.step(step, airLag * 1.15 - stretch * 0.08 + wave * 0.05);

      final anchorY = strideWave * 2.2 * run - bounce * 3.8;
      final baseWindX = idle
          ? -46.0 -
                16.0 * math.sin(time * 1.45) -
                10.0 * math.cos(time * 2.3) -
                bounce * 24.0
          : -(58.0 +
                speed * 0.68 +
                (space ? 230.0 : 0.0) +
                drivingMix * 165.0);
      final double windX;
      final double? windY;
      if (spaceMix > 0.005) {
        final angle = supermanBodyAngle;
        final c = math.cos(angle);
        final s = math.sin(angle);
        final localSpaceX = baseWindX * c + 35.0 * s;
        final localSpaceY = -baseWindX * s + 35.0 * c;
        windX = baseWindX * (1 - spaceMix) + localSpaceX * spaceMix;
        windY = scarfCloth.gravity * (1 - spaceMix) + localSpaceY * spaceMix;
      } else {
        windX = baseWindX;
        windY = null;
      }
      final clothVertVel = idle ? -bounce * 90.0 : velocityY;
      scarfCloth.step(
        step,
        anchor: Offset(0, anchorY),
        windX: windX,
        windY: windY,
        verticalVel: clothVertVel,
        time: time,
      );
      capeUpperCloth.step(
        step,
        anchor: Offset(0, anchorY * 0.9),
        windX: windX * 1.06,
        windY: windY != null ? windY * 1.04 : null,
        verticalVel: clothVertVel,
        time: time + 0.35,
      );
      capeLowerCloth.step(
        step,
        anchor: Offset(0, anchorY * 0.8),
        windX: windX * 0.92,
        windY: windY != null ? windY * 0.95 : null,
        verticalVel: clothVertVel * 1.05,
        time: time + 0.72,
      );
    }
    landing = _landingAge < .24
        ? math.sin(math.pi * _landingAge / .24) * (1 - _landingAge / .24)
        : 0;
    launch = _launchAge < .18
        ? math.sin(math.pi * _launchAge / .18) * (1 - _launchAge / .18)
        : 0;
    // Quick recoil, then a smooth catch and recovery over 360 ms.
    damage = _damageAge < .36
        ? math.sin(math.pi * (_damageAge / .36)) * math.exp(-3 * _damageAge)
        : 0;
    state = idle
        ? DinoAnimationState.idle
        : damage > 0
        ? DinoAnimationState.damage
        : space
        ? DinoAnimationState.rocket
        : grounded
        ? (landing > 0 ? DinoAnimationState.land : DinoAnimationState.run)
        : velocityY >= 0
        ? DinoAnimationState.fall
        : _doubleJump && _launchAge < .3
        ? DinoAnimationState.doubleJump
        : DinoAnimationState.jump;
  }

  double get supermanBodyAngle => spaceMix * (1.22 + spacePitch);

  double get bodyY =>
      math.sin(time * 3.2) * .45 * (1 - run) -
      yawn * .8 -
      stretch * .9 -
      bounce * 1.2 +
      (1 + math.cos((phase - .08) * math.pi * 4)) * .7 * run +
      landing * 2.5 +
      damage * 2.4 * (1 - air);
  double get headY =>
      bodyY -
      (0.5 + 0.5 * math.sin(time * 3.2)) * 1.8 * (1 - run) +
      math.sin((phase - .10) * math.pi * 4) * .3 * run -
      yawn * 1.5 -
      stretch * 1.8 -
      bounce * 1.8 -
      spaceMix * 3.5;

  double footAngle(bool far) {
    final p = (phase + (far ? .5 : 0)) % 1;
    final t = ((p - .32) / .68).clamp(0.0, 1.0);
    // The toes follow the returning foot; the sole settles flat at contact.
    final swing = math.sin(math.pi * t);
    final groundAngle =
        .22 * swing * swing * math.sin(2 * math.pi * t) * run * (1 - air) +
        air * (1 - fall) * .12;
    return groundAngle * (1 - spaceMix) + 0.36 * spaceMix;
  }

  double get headAngle =>
      (math.sin(phase * math.pi * 2 - .45) * .022 * run +
              math.sin(time * 2.4) * .075 * (1 - run) -
              air * .045 +
              fall * air * .06 +
              damage * .22 -
              yawn * .20 +
              look * .22 -
              stretch * .24 +
              wag * math.sin(idleTime * 9) * .14 -
              bounce * .10) *
          (1 - spaceMix * 0.6) -
      spaceMix * (0.84 + spacePitch * 0.45);
  double get tailAngle =>
      math.sin(phase * math.pi * 2 - .8) * .07 * run +
      math.sin(time * 3.2) * .22 * (1 - run) +
      wag * math.sin(idleTime * 16) * .42 +
      stretch * .22 +
      air * .15 -
      damage * .18 -
      spaceMix * .42;

  /// Stance moves backwards at a constant rate. Swing has zero vertical
  /// velocity at contact/lift-off and matches stance horizontal velocity.
  static Offset gaitFoot(double phase) {
    final p = phase % 1;
    if (p < .32) return Offset(70 - 26 * p / .32, 113);
    final t = (p - .32) / .68;
    final tangent = -26 / .32 * .68;
    final h00 = 2 * t * t * t - 3 * t * t + 1;
    final h10 = t * t * t - 2 * t * t + t;
    final h01 = -2 * t * t * t + 3 * t * t;
    final h11 = t * t * t - t * t;
    return Offset(
      h00 * 44 + h10 * tangent + h01 * 70 + h11 * tangent,
      113 - 6 * math.pow(math.sin(math.pi * t), 2).toDouble(),
    );
  }

  Offset foot(bool far) {
    final resting = Offset(far ? 62 : 51, 113);
    final running = gaitFoot(phase + (far ? .5 : 0));
    final grounded = Offset.lerp(resting, running, run)!;
    final tucked = Offset(far ? 54 : 60, 106);
    final reaching = Offset(far ? 53 : 65, 111);
    final caught = Offset.lerp(
      grounded,
      Offset(far ? 65 : 48, 113),
      damage * .8,
    )!;
    final moving = Offset.lerp(
      caught,
      Offset.lerp(tucked, reaching, fall)!,
      air * (1 - spaceMix),
    )!;
    final flying = Offset(
      far ? 56.0 : 51.0,
      117.0 + math.sin(time * 8.0 + (far ? 1.4 : 0.0)) * 1.4,
    );
    final groundOrAir = Offset.lerp(
      moving,
      Offset(far ? 65 : 72, 105),
      drivingMix,
    )!;
    return Offset.lerp(groundOrAir, flying, spaceMix)!;
  }

  /// Two-bone inverse kinematics, clamped to avoid straight-knee singularities.
  static Offset knee(Offset hip, Offset foot, double upper, double lower) {
    final delta = foot - hip;
    final distance = delta.distance.clamp(.001, upper + lower - .01);
    final direction = delta.distance > .001
        ? delta / delta.distance
        : const Offset(0, 1);
    final along =
        (upper * upper - lower * lower + distance * distance) / (2 * distance);
    final bend = math.sqrt(math.max(0, upper * upper - along * along));
    return hip + direction * along + Offset(direction.dy, -direction.dx) * bend;
  }
}
