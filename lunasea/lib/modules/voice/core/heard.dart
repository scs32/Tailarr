import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// How loud the microphone is right now: 0 is a quiet room, 1 is a loud voice.
/// Measured on the phone from the same sound that is sent, so when this moves,
/// the microphone works.
class Heard extends ValueNotifier<double> {
  Heard() : super(0.0);

  /// In decibels below the loudest that fits. A quiet room is under the first,
  /// somebody who talks loudly into the phone reaches the second.
  static const double _quiet = -50.0;
  static const double _loud = -15.0;

  /// Mono, 16 bits a sample, the low byte first.
  void add(Uint8List sound) => value = loudness(sound);

  void silence() => value = 0.0;

  static double loudness(Uint8List sound) {
    final count = sound.lengthInBytes ~/ 2;
    if (count == 0) return 0.0;
    final samples = ByteData.sublistView(sound);
    var sum = 0.0;
    for (var i = 0; i < count; i++) {
      final one = samples.getInt16(i * 2, Endian.little) / 32768.0;
      sum += one * one;
    }
    final power = sum / count;
    if (power <= 0.0) return 0.0;
    final decibels = 10.0 * math.log(power) / math.ln10;
    return ((decibels - _quiet) / (_loud - _quiet)).clamp(0.0, 1.0);
  }
}
