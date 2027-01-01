import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';

/// Is the voice heard right now? Nobody says so, but its sound does: how long it
/// lasts, and whether there is more in it than silence.
class Speaking {
  Speaking({required this.rate, required this.onChange});

  /// Samples a second, 16 bits each.
  final int rate;
  final void Function(bool speaking) onChange;

  DateTime _until = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _quiet;
  bool _now = false;

  /// [sound] goes to the speaker, behind what is still there.
  void played(Uint8List sound) {
    final now = clock.now();
    if (_until.isBefore(now)) _until = now;
    _until = _until.add(
      Duration(microseconds: sound.length ~/ 2 * 1000000 ~/ rate),
    );
    if (!isLoud(sound)) return;
    _quiet?.cancel();
    // A breath between two words isn't the end.
    _quiet = Timer(
      _until.difference(now) + const Duration(milliseconds: 400),
      () => _change(false),
    );
    if (!_now) _change(true);
  }

  /// The rest isn't played.
  void hush() {
    _quiet?.cancel();
    _until = clock.now();
    if (_now) _change(false);
  }

  void _change(bool now) {
    _now = now;
    onChange(now);
  }

  void stop() => _quiet?.cancel();

  static bool isLoud(Uint8List sound) {
    final samples = ByteData.sublistView(sound);
    for (var i = 0; i + 1 < sound.length; i += 16) {
      if (samples.getInt16(i, Endian.little).abs() > 500) return true;
    }
    return false;
  }
}
