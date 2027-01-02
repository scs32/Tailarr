import 'dart:math' as math;

/// How the cloud moves: what drifts while it's quiet, and what a voice does to
/// it. Nothing in here draws.
class NebulaMotion {
  NebulaMotion({bool lit = true}) : _lit = lit, born = lit ? 1.0 : 0.0;

  /// Without a star the cloud is smaller.
  double get _rest => 0.60 + 0.14 * born;

  /// Of the half of the picture. It hangs on a spring, so it swings a little.
  late double radius = _rest;
  double _speed = 0.0;

  /// Follows the voice: up at once, down slowly.
  double level = 0.0;

  /// Goes on faster the louder it is, and never jumps.
  double phase = 3.0;
  double time = 40.0;

  /// From 0 to 1. Before the line is open there is no star yet, only cold gas, and
  /// a light that runs around it ([spin]). When it's open, the star ignites.
  double born;
  double spin = 0.0;
  bool _lit;

  /// What the voice was like in the last moment. A word is louder than that.
  double _before = 0.0;
  double _sinceWord = 1.0;
  bool _between = true;

  /// Each word sends out a front. It slows down like the one of a star that
  /// burst (Sedov and Taylor: with the time to the power of 0.4).
  final List<Front> fronts = List.generate(4, (_) => Front());

  /// [seconds] later, with a voice this loud. [calm]: for who asked their phone
  /// for less motion.
  void step(
    double seconds,
    double voice, {
    bool calm = false,
    bool lit = true,
  }) {
    final dt = seconds.clamp(0.0, 0.05);
    time += dt;
    spin += dt * (calm ? 0.05 : 0.42);
    if (lit && !_lit && !calm) {
      _front(1.0);
      _speed += 1.5;
    }
    _lit = lit;
    born = (born + (lit ? dt / 0.75 : -dt / 0.35)).clamp(0.0, 1.0);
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
      final punch = math.min(1.0, 0.35 + 1.1 * louder);
      _front(punch);
      _speed += 0.35 * punch;
    }
    for (final front in fronts) {
      front.age += dt;
    }
  }

  void _front(double punch) => fronts.reduce((a, b) => a.age > b.age ? a : b)
    ..age = 0.0
    ..punch = punch;
}

class Front {
  double age = 9.0;
  double punch = 0.0;

  double get radius => 1.12 * math.pow(age / 1.25, 0.4);
  double get strength =>
      punch * math.exp(-2.4 * age) * math.min(1.0, age * 12.0);
}
