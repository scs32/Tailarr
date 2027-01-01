import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lunasea/modules/voice/core/loudness.dart';

/// Lets a voice through, and turns everything else into silence.
///
/// The one who answers hears every sound of the room, and takes a chair or a
/// keyboard for words, sometimes in another language. So it gets nothing but
/// silence until somebody talks. A voice has a pitch. A whisper has none, but it goes
/// up and down with each syllable, which a breath or a fan doesn't. What was said just before that is sent along, or the first
/// sound of a word would be missing.
class VoiceGate {
  VoiceGate(this.rate);

  /// Samples a second.
  final int rate;

  static const int _ms = 20; // one step
  static const int _before = 1000 ~/ _ms;
  static const int _after = 800 ~/ _ms;

  late final int _step = rate * _ms ~/ 1000 * 2;
  final BytesBuilder _rest = BytesBuilder(copy: false);
  final Queue<Uint8List> _past = Queue();

  /// Of the last steps, which had a pitch, which were loud, and where it rose.
  int _pitched = 0;
  int _loud = 0;
  int _rises = 0;
  double _low = 0.0;
  double _high = -120.0;
  double _last = 0.0;

  double _room = -45.0;
  int _open = 0;

  bool get open => _open > 0;

  /// What to send in place of [sound]. [answering]: the answer is in somebody's ears, and a
  /// little of it may come back, so they have to say more to get through. [deaf]: it's in the
  /// air, and it is a voice, too. Nothing tells it from a person, so nothing goes through.
  Uint8List pass(Uint8List sound, {bool answering = false, bool deaf = false}) {
    if (deaf) {
      _rest.clear();
      _past.clear();
      _open = _pitched = _loud = _rises = 0;
      _low = 0.0;
      _high = -120.0;
      return Uint8List(sound.length);
    }
    _rest.add(sound);
    final all = _rest.takeBytes();
    final out = BytesBuilder(copy: false);
    var from = 0;
    for (; from + _step <= all.length; from += _step) {
      _one(Uint8List.sublistView(all, from, from + _step), answering, out);
    }
    _rest.add(Uint8List.fromList(Uint8List.sublistView(all, from)));
    return out.takeBytes();
  }

  void _one(Uint8List step, bool answering, BytesBuilder out) {
    final loud = Loudness.decibels(step);
    _room = math.min(_room + 1.8 * _ms / 1000, loud.clamp(-85.0, 0.0));
    final above = loud - _room;
    final enough = loud > -62.0 && above > (answering ? 18.0 : 9.0);
    // A knock has a pitch, too, but it only dies away.
    final holds = loud > _last - 5.0;
    _last = loud;
    _pitched =
        (_pitched << 1 | (enough && holds && _hasPitch(step) ? 1 : 0)) & 0x3ff;
    _loud = (_loud << 1 | (enough ? 1 : 0)) & 0x3fffffffffff;
    _rises = (_rises << 1 | (_rose(loud) && enough ? 1 : 0)) & 0x3fffffffffff;
    final voice =
        _count(_pitched) >= (answering ? 8 : 3) ||
        !answering && _count(_loud) >= 20 && _count(_rises) >= 3;

    if (voice) {
      if (!open) {
        _past.forEach(out.add);
        _past.clear();
      }
      _open = _after;
    } else if (open) {
      _open--;
    }
    if (open) {
      out.add(step);
    } else {
      out.add(Uint8List(step.length));
      _past.add(Uint8List.fromList(step));
      if (_past.length > _before) _past.removeFirst();
    }
  }

  /// It went down by 7 decibels and is up again by as much: the next syllable.
  bool _rose(double loud) {
    _low = math.min(_low, loud);
    if (loud > _low + 7.0) {
      _low = _high = loud;
      return true;
    }
    _high = math.max(_high, loud);
    if (loud > _high - 7.0) _low = loud;
    return false;
  }

  /// The sound repeats itself between 80 and 400 times a second, as a voice does.
  /// A knock, a keyboard and a hiss don't.
  bool _hasPitch(Uint8List step) {
    final data = ByteData.sublistView(step);
    final every = math.max(1, rate ~/ 8000);
    final n = step.length ~/ 2 ~/ every;
    final s = Float64List(n);
    var mean = 0.0;
    for (var i = 0; i < n; i++) {
      var sum = 0;
      for (var k = 0; k < every; k++) {
        sum += data.getInt16((i * every + k) * 2, Endian.little);
      }
      s[i] = sum / every;
      mean += s[i] / n;
    }
    for (var i = 0; i < n; i++) {
      s[i] -= mean;
    }
    final slowest = math.min(rate ~/ every ~/ 80, n * 3 ~/ 5);
    for (var lag = rate ~/ every ~/ 400; lag <= slowest; lag++) {
      var both = 0.0, a = 1e-9, b = 1e-9;
      for (var i = 0; i + lag < n; i++) {
        both += s[i] * s[i + lag];
        a += s[i] * s[i];
        b += s[i + lag] * s[i + lag];
      }
      if (both > 0.72 * math.sqrt(a * b)) return true;
    }
    return false;
  }

  static int _count(int bits) {
    var n = 0;
    for (; bits != 0; bits &= bits - 1) {
      n++;
    }
    return n;
  }
}
