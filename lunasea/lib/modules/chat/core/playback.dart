import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';

/// Gives sound to the speaker only a little ahead of the time when it's heard.
///
/// What was given can't be taken back. So the rest waits here, where it can be
/// thrown away when the person speaks over it.
class Playback {
  Playback({
    required this.rate,
    required this.play,
    required this.onSpeaking,
  });

  /// Samples a second, 16 bits each.
  final int rate;
  final void Function(Uint8List sound) play;

  /// The voice begins to be heard, or it's quiet again.
  final void Function(bool speaking) onSpeaking;

  static const _ahead = Duration(milliseconds: 400);

  final List<Uint8List> _waiting = [];
  DateTime _until = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _loudUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _next;
  Timer? _quiet;
  bool _speaking = false;

  void add(Uint8List sound) {
    _waiting.add(sound);
    _give();
  }

  /// Throw away everything that the speaker doesn't have yet.
  void hush() {
    _waiting.clear();
    _next?.cancel();
  }

  void stop() {
    hush();
    _quiet?.cancel();
  }

  void _give() {
    _next?.cancel();
    while (_waiting.isNotEmpty) {
      final now = clock.now();
      if (_until.isBefore(now)) _until = now;
      final early = _until.difference(now) - _ahead;
      if (early > Duration.zero) {
        _next = Timer(early, _give);
        return;
      }
      final sound = _waiting.removeAt(0);
      _until = _until.add(
        Duration(microseconds: sound.length ~/ 2 * 1000000 ~/ rate),
      );
      play(sound);
      if (isLoud(sound)) _speak(now);
    }
  }

  void _speak(DateTime now) {
    // A breath between two words isn't the end.
    _loudUntil = _until.add(const Duration(milliseconds: 400));
    _quiet?.cancel();
    _quiet = Timer(_loudUntil.difference(now), () {
      _speaking = false;
      onSpeaking(false);
    });
    if (_speaking) return;
    _speaking = true;
    onSpeaking(true);
  }

  /// Is there more in it than silence?
  static bool isLoud(Uint8List sound) {
    final samples = ByteData.sublistView(sound);
    for (var i = 0; i + 1 < sound.length; i += 16) {
      if (samples.getInt16(i, Endian.little).abs() > 500) return true;
    }
    return false;
  }
}
