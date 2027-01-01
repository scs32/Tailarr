import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart';

/// How loud it is right now, from 0 to 1: the person in the microphone, or the
/// voice that answers. Measured from the same sound that is sent and played, so
/// when this moves, the microphone works.
class Loudness {
  static const int _bytes = 2; // in one sample: 16 bits, the low byte first

  /// The microphone is measured against the quietest of the last seconds: one
  /// phone gives a soft sound, another one a loud one.
  double? _room;
  double _loudest = -30.0;
  double _heard = 0.0;
  DateTime _heardUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// The answer arrives faster than it's spoken, so each piece has its time.
  final Queue<({DateTime at, double loud})> _said = Queue();
  DateTime _saidUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// A piece of what the microphone hears, with this many samples a second.
  void hears(Uint8List sound, int rate) {
    final now = decibels(sound);
    final seconds = sound.length / _bytes / rate;
    _heardUntil = clock.now().add(const Duration(milliseconds: 300));
    if (now < -115.0) {
      _heard = 0.0; // switched off or muted: that isn't a quiet room
      return;
    }
    // Whoever talks at once doesn't make it a loud room: the first breath corrects it.
    final room = math.min(
      (_room ?? -35.0) + 1.8 * seconds,
      now.clamp(-85.0, 0.0),
    );
    _room = room;
    _loudest = math.max(math.max(_loudest - 1.2 * seconds, now), room + 24.0);
    _heard = ((now - room - 5.0) / (_loudest - room - 5.0)).clamp(0.0, 1.0);
  }

  /// A piece of the answer. It's spoken after what is still there.
  void says(Uint8List sound, int rate) {
    final now = clock.now();
    if (_saidUntil.isBefore(now)) {
      _said.clear();
      _saidUntil = now;
    }
    final part = rate ~/ 20 * _bytes;
    for (var from = 0; from < sound.length; from += part) {
      final piece = Uint8List.sublistView(
        sound,
        from,
        math.min(from + part, sound.length),
      );
      _said.add((
        at: _saidUntil,
        loud: ((decibels(piece) + 50.0) / 35.0).clamp(0.0, 1.0),
      ));
      _saidUntil = _saidUntil.add(
        Duration(microseconds: piece.length ~/ _bytes * 1000000 ~/ rate),
      );
    }
  }

  /// Somebody spoke over the answer, and the rest of it isn't played.
  void interrupted() {
    _said.clear();
    _saidUntil = DateTime.fromMillisecondsSinceEpoch(0);
  }

  void silence() {
    interrupted();
    _heard = 0.0;
  }

  /// The loudspeaker talks.
  bool get answers => clock.now().isBefore(_saidUntil);

  double get now {
    final time = clock.now();
    while (_said.length > 1 && !_said.elementAt(1).at.isAfter(time)) {
      _said.removeFirst();
    }
    return math.max(
      time.isBefore(_heardUntil) ? _heard : 0.0,
      time.isBefore(_saidUntil) && _said.isNotEmpty ? _said.first.loud : 0.0,
    );
  }

  /// Below the loudest that fits; -120 is no sound at all.
  static double decibels(Uint8List sound) {
    final count = sound.lengthInBytes ~/ _bytes;
    if (count == 0) return -120.0;
    final samples = ByteData.sublistView(sound);
    var sum = 0.0;
    for (var i = 0; i < count; i++) {
      final one = samples.getInt16(i * _bytes, Endian.little) / 32768.0;
      sum += one * one;
    }
    return 10.0 * math.log(sum / count + 1e-12) / math.ln10;
  }
}
