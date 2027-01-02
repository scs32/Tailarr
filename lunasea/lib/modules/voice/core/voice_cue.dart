import 'dart:math' as math;
import 'dart:typed_data';

/// What is heard while the line opens, and when it's open: a hum, and then the
/// star ignites. Made here, so there is no file, and it fits every voice's rate.
///
/// ⚠️ A phone's loudspeaker plays hardly anything below 250 hertz, so some of it
/// has to be above that.
abstract final class VoiceCue {
  /// Swells once a second. It ends the way it begins, so it can go around.
  static Uint8List hum(int rate) => _sound(rate, 2.0, (t) {
    final swell = 0.55 - 0.45 * math.cos(2 * math.pi * t);
    return 0.051 *
        swell *
        (0.25 * _sine(73, t) +
            0.65 * _sine(146, t) +
            0.45 * _sine(146.5, t) +
            0.45 * swell * _sine(219.5, t) +
            0.45 * _sine(293, t) +
            0.25 * swell * swell * _sine(440, t));
  });

  /// Five tones that come one after the other and go together.
  static Uint8List bloom(int rate) => _sound(rate, 1.15, (t) {
    var all = 0.0;
    for (final (pitch, start, fast, strength) in _tones) {
      final since = t - start;
      if (since <= 0) continue;
      final rises = pitch * (1 - 0.05 * math.exp(-16 * since));
      all += strength *
          (1 - math.exp(-fast * since)) *
          math.exp(-3.4 * since) *
          (_sine(rises, since) +
              0.5 * _sine(rises * 1.003, since) +
              0.22 * math.exp(-6 * since) * _sine(rises * 2, since));
    }
    return 0.27 * all * math.min(1.0, t / 0.008) * math.min(1.0, (1.15 - t) / 0.15);
  });

  static const _tones = [
    (146.83, 0.0, 26.0, 0.9),
    (220.24, 0.05, 20.0, 0.6),
    (293.66, 0.10, 18.0, 0.55),
    (440.49, 0.16, 16.0, 0.34),
    (660.74, 0.22, 14.0, 0.14),
  ];

  /// [next] over what was still to come of [last], which fades. Cut off in the
  /// middle it would crack.
  static Uint8List over(Uint8List last, Uint8List next) {
    final from = ByteData.sublistView(last);
    final to = ByteData.sublistView(Uint8List.fromList(next));
    final length = math.min(last.length, next.length) ~/ 2;
    for (var i = 0; i < length; i++) {
      final sum = to.getInt16(i * 2, Endian.little) +
          from.getInt16(i * 2, Endian.little) * (1 - i / length);
      to.setInt16(i * 2, sum.round().clamp(-32768, 32767), Endian.little);
    }
    return Uint8List.sublistView(to);
  }

  static double _sine(double pitch, double t) =>
      math.sin(2 * math.pi * pitch * t);

  static Uint8List _sound(int rate, double seconds, double Function(double) at) {
    final count = (rate * seconds).round();
    final data = ByteData(count * 2);
    for (var i = 0; i < count; i++) {
      final one = (at(i / rate) * 32767).round().clamp(-32768, 32767);
      data.setInt16(i * 2, one, Endian.little);
    }
    return Uint8List.sublistView(data);
  }
}
