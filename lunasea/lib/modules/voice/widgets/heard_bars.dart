import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:lunasea/core.dart';

/// Five bars that move with what the microphone hears. Five dots mean that it is
/// open and hears nothing.
class HeardBars extends StatelessWidget {
  const HeardBars(this.heard, {super.key, this.height = 32.0});

  final ValueListenable<double> heard;
  final double height;

  static const double _width = 4.0;

  /// The one in the middle moves most.
  static const List<double> _share = [0.45, 0.75, 1.0, 0.75, 0.45];

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'The microphone is on',
      child: SizedBox(
        height: height,
        child: ValueListenableBuilder<double>(
          valueListenable: heard,
          builder: (context, loud, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final share in _share)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  width: _width,
                  height: _width + (height - _width) * loud * share,
                  decoration: BoxDecoration(
                    color: loud > 0.0 ? LunaColours.accent : LunaColours.grey,
                    borderRadius: BorderRadius.circular(_width / 2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
