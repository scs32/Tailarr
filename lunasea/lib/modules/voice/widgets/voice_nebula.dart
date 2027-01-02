import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/voice/core/nebula_motion.dart';

/// The voice: a cloud of glowing gas, like the rest of a star that burst. It
/// drifts while it's quiet, and a voice stirs it up.
///
/// The picture is `shaders/nebula.frag`, the motion is [NebulaMotion]. Where no
/// shader can run, such as in a test, it's a soft glow with the same motion.
class VoiceNebula extends StatefulWidget {
  const VoiceNebula({
    super.key,
    required this.size,
    required this.loudness,
    this.thinking = false,
    this.lit = true,
  });

  final double size;

  /// Asked before each picture.
  final double Function() loudness;

  /// Something is being worked on: it breathes slowly.
  final bool thinking;

  /// Somebody listens. Before that there is no star, only cold gas.
  final bool lit;

  @override
  State<VoiceNebula> createState() => VoiceNebulaState();
}

@visibleForTesting
class VoiceNebulaState extends State<VoiceNebula>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final motion = NebulaMotion(lit: widget.lit);
  final _drawn = ValueNotifier<int>(0);
  Duration _last = Duration.zero;
  ui.FragmentShader? _shader;
  bool _calm = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_step)..start();
    _load();
  }

  Future<void> _load() async {
    try {
      final program = await ui.FragmentProgram.fromAsset('shaders/nebula.frag');
      if (!mounted) return;
      _shader = program.fragmentShader();
      _drawn.value++;
    } catch (_) {
      // No shader here. The soft glow stays.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  /// Forty pictures a second are enough for a cloud, and keep the phone cool.
  void _step(Duration now) {
    final passed = now - _last;
    if (passed < const Duration(milliseconds: 24)) return;
    _last = now;
    final breath = widget.thinking
        ? 0.13 + 0.13 * math.sin(motion.time * 2.4)
        : 0.0;
    motion.step(
      passed.inMicroseconds / 1000000,
      math.max(widget.loudness(), breath),
      calm: _calm,
      lit: widget.lit,
    );
    _drawn.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shader?.dispose();
    _drawn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _Painter(motion, () => _shader, _drawn),
        ),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter(this.motion, this.shader, Listenable drawn) : super(repaint: drawn);

  final NebulaMotion motion;
  final ui.FragmentShader? Function() shader;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = this.shader();
    if (shader == null) return _glow(canvas, size);
    final fronts = motion.fronts;
    final values = [
      size.width,
      size.height,
      motion.time,
      motion.phase,
      motion.level,
      motion.radius,
      for (final front in fronts) front.radius,
      for (final front in fronts) front.strength,
      motion.born,
      motion.spin,
    ];
    for (var i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  void _glow(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 * motion.radius;
    final there = 0.3 + 0.7 * motion.born;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            LunaColours.white.withValues(alpha: (0.5 + 0.5 * motion.level) * there),
            LunaColours.blue.withValues(alpha: 0.6 * there),
            LunaColours.orange.withValues(alpha: 0.5 * motion.born),
            LunaColours.orange.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.35, 0.75, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(covariant _Painter old) => old.motion != motion;
}
