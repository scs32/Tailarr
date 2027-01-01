import 'dart:math' as math;

/// How the cloud moves: what drifts while it's quiet, and what a voice does to
/// it. Nothing in here draws.
class NebulaMotion {
  static const double _rest = 0.74;

  /// Of the half of the picture. It hangs on a spring, so it swings a little.
  double radius = _rest;
  double _speed = 0.0;

  /// Follows the voice: up at once, down slowly.
  double level = 0.0;

  /// Goes on faster the louder it is, and never jumps.
  double phase = 3.0;
  double time = 40.0;

  /// What the voice was like in the last moment. A word is louder than that.
  double _before = 0.0;
  double _sinceWord = 1.0;
  bool _between = true;

  /// Each word sends out a front. It slows down like the one of a star that
  /// burst (Sedov and Taylor: with the time to the power of 0.4).
  final List<Front> fronts = List.generate(4, (_) => Front());

  /// [seconds] later, with a voice this loud. [calm]: for who asked their phone
  /// for less motion.
  void step(double seconds, double voice, {bool calm = false}) {
    final dt = seconds.clamp(0.0, 0.05);
    time += dt;
    level +=
        (voice - level) * (1.0 - math.exp(-dt * (voice > level ? 16.0 : 4.2)));
    phase += dt * (calm ? 0.05 : 0.16 + 1.5 * level);

    _speed += (150.0 * (_rest + 0.15 * level - radius) - 9.0 * _speed) * dt;
    radius += _speed * dt;

    _sinceWord += dt;
    _before += (voice - _before) * (1.0 - math.exp(-dt * 3.0));
    final louder = voice - _before;
    if (louder < 0.08) _between = true;
    if (!calm && louder > 0.14 && _between && _sinceWord > 0.2) {
      _sinceWord = 0.0;
      _between = false;
      final front = fronts.reduce((a, b) => a.age > b.age ? a : b);
      front
        ..age = 0.0
        ..punch = math.min(1.0, 0.35 + 1.1 * louder);
      _speed += 0.35 * front.punch;
    }
    for (final front in fronts) {
      front.age += dt;
    }
  }
}

class Front {
  double age = 9.0;
  double punch = 0.0;

  double get radius => 1.12 * math.pow(age / 1.25, 0.4);
  double get strength =>
      punch * math.exp(-2.4 * age) * math.min(1.0, age * 12.0);
}
