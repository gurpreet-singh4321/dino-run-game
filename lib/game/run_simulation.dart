/// A fixed real-time step, with time scaling applied once by the caller.
/// Long frames carry their remainder rather than changing physics or losing time.
class RunSimulation {
  static const step = 1 / 120;
  // Tiny VSync jitter cushion keeps 120Hz browser/mobile frames locked 1:1
  // without stalling on 7.9-8.3ms ticks, while still accumulating sub-steps (<7.8ms).
  static const _vsyncJitter = 0.00045;
  double _remainder = 0;
  double elapsed = 0;

  void advance(double dt, void Function(double) simulate) {
    if (!dt.isFinite || dt <= 0) return;
    _remainder += dt;
    var budget = 120;
    while (_remainder + _vsyncJitter >= step && budget-- > 0) {
      _remainder -= step;
      elapsed += step;
      simulate(step);
    }
  }

  void reset() { _remainder = 0; elapsed = 0; }
}
