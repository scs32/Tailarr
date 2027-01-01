// How loud it is: what the microphone hears, and the answer while it's spoken.
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/modules/voice/core/loudness.dart';

import 'support/hum.dart';

void main() {
  late DateTime time;
  void later(int ms) => time = time.add(Duration(milliseconds: ms));
  void check(String what, void Function(Loudness loudness) body) =>
      test(what, () {
        time = DateTime(2027);
        withClock(Clock(() => time), () => body(Loudness()));
      });

  /// 20 milliseconds after another, as the microphone gives them.
  void listen(Loudness loudness, double loud, {int pieces = 50}) {
    for (var i = 0; i < pieces; i++) {
      loudness.hears(hum(loud), 16000);
      later(20);
    }
  }

  check('a voice stands out from the room, and a louder one more', (it) {
    listen(it, 0.001);
    expect(it.now, 0.0);
    listen(it, 0.02, pieces: 1);
    final soft = it.now;
    listen(it, 0.2, pieces: 1);
    expect(soft, inInclusiveRange(0.2, 0.9));
    expect(it.now, greaterThan(soft));
    listen(it, 0.001, pieces: 1);
    expect(it.now, 0.0);
  });

  check('a soft microphone works, too, and a loud room isn’t a voice', (it) {
    listen(it, 0.0002);
    listen(it, 0.004, pieces: 1);
    expect(it.now, greaterThan(0.5));
    listen(it, 0.02, pieces: 1500);
    expect(it.now, 0.0, reason: 'half a minute of the same noise');
    listen(it, 0.3, pieces: 1);
    expect(it.now, greaterThan(0.5));
  });

  check('a muted microphone is silence, and isn’t taken for a quiet room', (
    it,
  ) {
    listen(it, 0.01);
    it.hears(Uint8List(640), 16000);
    expect(it.now, 0.0);
    listen(it, 0.01, pieces: 1);
    expect(it.now, 0.0);
  });

  check('a microphone that stops in the middle of a word goes quiet', (it) {
    listen(it, 0.001);
    it.hears(hum(0.3), 16000);
    expect(it.now, greaterThan(0.5));
    later(301);
    expect(it.now, 0.0);
  });

  check('the answer counts when it’s spoken, not when it comes', (it) {
    // All at once: a tenth of a second of silence, one of a voice, and another.
    it.says(Uint8List(3200), 16000);
    it.says(
      Uint8List.fromList([for (var i = 0; i < 5; i++) ...hum(0.3)]),
      16000,
    );
    expect(it.now, 0.0);
    later(99);
    expect(it.now, 0.0);
    later(2);
    expect(it.now, greaterThan(0.8));
    later(98);
    expect(it.now, greaterThan(0.8));
    later(2);
    expect(it.now, 0.0);
    it.says(hum(0.3), 16000);
    expect(it.now, greaterThan(0.8), reason: 'the next answer begins at once');
  });

  check('an answer that somebody speaks over is over', (it) {
    it.says(hum(0.3), 16000);
    expect(it.now, greaterThan(0.8));
    it.interrupted();
    expect(it.now, 0.0);
  });

  test('the low byte comes first, and a piece is read from its own start', () {
    double of(List<int> bytes) => Loudness.decibels(Uint8List.fromList(bytes));
    expect(of([0x00, 0x40]), closeTo(-6.0, 0.1));
    expect(of([0x40, 0x00]), lessThan(-50.0));
    expect(of([0x00, 0x40, 0x7f]), closeTo(-6.0, 0.1));
    expect(of([]), -120.0);
    expect(
      Loudness.decibels(
        Uint8List.sublistView(Uint8List.fromList([0xff, 0x7f, 0, 0]), 2),
      ),
      lessThan(-115.0),
    );
  });
}
