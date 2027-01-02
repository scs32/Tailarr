// What is heard while the line opens, and when it's open.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/modules/voice/core/loudness.dart';
import 'package:lunasea/modules/voice/core/voice_cue.dart';

void main() {
  Int16List samples(Uint8List sound) => Int16List.sublistView(sound);
  int steepest(Int16List all) {
    var most = 0;
    for (var i = 1; i < all.length; i++) {
      final step = (all[i] - all[i - 1]).abs();
      if (step > most) most = step;
    }
    return most;
  }

  for (final rate in [16000, 24000]) {
    test('at $rate a second it goes around without a crack', () {
      final once = VoiceCue.hum(rate);
      expect(once.length, rate * 2 * 2);
      final twice = Uint8List.fromList([...once, ...once]);
      expect(steepest(samples(twice)), steepest(samples(once)));
      expect(samples(once).first.abs(), lessThan(50));
    });

    test('at $rate a second the star is much louder than the hum', () {
      final hum = Loudness.decibels(VoiceCue.hum(rate));
      final bloom = VoiceCue.bloom(rate);
      expect(hum, inInclusiveRange(-36, -30));
      expect(Loudness.decibels(bloom) - hum, greaterThan(10));
      final peak = samples(bloom).map((v) => v.abs()).reduce((a, b) => a > b ? a : b);
      expect(peak, lessThan(20000), reason: 'it would be cut off');
      expect(samples(bloom).first, 0);
      expect(samples(bloom).last.abs(), lessThan(50));
    });
  }

  test('the hum fades under what comes next, and nothing cracks', () {
    final hum = VoiceCue.hum(24000);
    // Cut off where it's far from zero, or there would be no crack anyway.
    final all = samples(hum);
    var at = 12000;
    for (var i = 12000; i < 14000; i++) {
      if (all[i].abs() > all[at].abs()) at = i;
    }
    expect(all[at].abs(), greaterThan(1500));
    final middle = Uint8List.sublistView(hum, at * 2, at * 2 + 4800);
    final next = VoiceCue.bloom(24000);
    final both = VoiceCue.over(middle, next);
    expect(both.length, next.length);
    expect((samples(both).first - all[at - 1]).abs(), lessThan(400));
    expect((samples(both)[2399] - samples(next)[2399]).abs(), lessThan(10));
    expect(both.sublist(4800), next.sublist(4800));
    expect(next, VoiceCue.bloom(24000), reason: 'it was changed in its place');
  });
}
