import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart';

import 'package:lunasea/modules/chat/core/speaking.dart';

/// The answer on its way to the loudspeaker. It arrives much faster than it's
/// spoken, and what the player has, nobody can take back. So it waits here, and
/// the player gets only the next moment of it. Then an interruption really ends
/// it, and it's known when the phone hears itself.
class PlaybackQueue {
  PlaybackQueue({required this.rate, required this.play});

  /// Samples a second, 16 bits each.
  final int rate;
  final void Function(Uint8List sound) play;

  static const Duration ahead = Duration(milliseconds: 300);

  final Queue<({Uint8List sound, bool loud})> _waiting = Queue();
  DateTime _until = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _loudUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _next;

  /// Until when something is heard. ⚠️ One of the voices never stops sending, and what it
  /// sends between its answers is silence. That doesn't count.
  DateTime get loudUntil {
    var at = ends;
    var loud = _loudUntil;
    for (final piece in _waiting) {
      at = at.add(_lasts(piece.sound));
      if (piece.loud) loud = at;
    }
    return loud;
  }

  /// When what the player has already is over.
  DateTime get ends => _until.isBefore(clock.now()) ? clock.now() : _until;

  void add(Uint8List sound) {
    final part = rate ~/ 10 * 2;
    for (var from = 0; from < sound.length; from += part) {
      final piece = Uint8List.sublistView(
        sound,
        from,
        math.min(from + part, sound.length),
      );
      _waiting.add((sound: piece, loud: Speaking.isLoud(piece)));
    }
    _hand();
  }

  /// What isn't in the player yet is never heard. Gives back what would have come next.
  Uint8List drop() {
    final next = _waiting.isEmpty ? Uint8List(0) : _waiting.first.sound;
    _waiting.clear();
    _next?.cancel();
    _next = null;
    return next;
  }

  void _hand() {
    final now = clock.now();
    while (_waiting.isNotEmpty && _until.isBefore(now.add(ahead))) {
      final piece = _waiting.removeFirst();
      if (_until.isBefore(now)) _until = now;
      _until = _until.add(_lasts(piece.sound));
      if (piece.loud) _loudUntil = _until;
      play(piece.sound);
    }
    _next?.cancel();
    _next = _waiting.isEmpty
        ? null
        : Timer(const Duration(milliseconds: 40), _hand);
  }

  Duration _lasts(Uint8List piece) =>
      Duration(microseconds: piece.length ~/ 2 * 1000000 ~/ rate);
}
