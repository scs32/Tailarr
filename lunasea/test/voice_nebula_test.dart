// The cloud that stands for the voice: it drifts while it's quiet, and a voice
// stirs it up.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/modules/voice/core/nebula_motion.dart';
import 'package:lunasea/modules/voice/widgets/voice_nebula.dart';

void main() {
  void run(NebulaMotion it, double seconds, double voice, {bool calm = false}) {
    for (var i = 0; i < seconds * 50; i++) {
      it.step(0.02, voice, calm: calm);
    }
  }

  double strongest(NebulaMotion it) =>
      it.fronts.map((f) => f.strength).reduce((a, b) => a > b ? a : b);

  test('quiet: it drifts, and nothing else', () {
    final it = NebulaMotion();
    final before = it.phase;
    run(it, 2, 0.0);
    expect(it.phase - before, closeTo(0.32, 0.01));
    expect(it.level, 0.0);
    expect(it.radius, closeTo(0.74, 0.001));
    expect(strongest(it), 0.0);
  });

  test('a voice makes it larger, brighter and faster, and it calms down', () {
    final it = NebulaMotion();
    run(it, 1, 0.8);
    expect(it.level, closeTo(0.8, 0.01));
    expect(it.radius, closeTo(0.86, 0.02));
    final before = it.phase;
    run(it, 1, 0.8);
    expect(it.phase - before, greaterThan(1.2));
    run(it, 3, 0.0);
    expect(it.level, lessThan(0.01));
    expect(it.radius, closeTo(0.74, 0.005));
  });

  test('each word sends out one front, which slows down and fades', () {
    final it = NebulaMotion();
    run(it, 0.5, 0.0);
    run(it, 0.2, 0.8);
    expect(it.fronts.where((f) => f.punch > 0), hasLength(1));
    final front = it.fronts.firstWhere((f) => f.punch > 0);
    final first = front.radius;
    final strong = front.strength;
    run(it, 0.2, 0.8);
    final second = front.radius;
    run(it, 0.2, 0.8);
    expect(second, greaterThan(first));
    expect(front.radius - second, lessThan(second - first));
    expect(front.strength, lessThan(strong));
    run(it, 1, 0.0);
    run(it, 0.2, 0.8);
    expect(it.fronts.where((f) => f.punch > 0), hasLength(2));
  });

  test('it never leaves its picture, however somebody shouts', () {
    final it = NebulaMotion();
    for (var i = 0; i < 1500; i++) {
      it.step(0.02, (i ~/ 12).isEven ? 1.0 : 0.0);
      expect(it.radius, inInclusiveRange(0.6, 1.0));
    }
  });

  test('after a break it goes on where it was', () {
    final it = NebulaMotion();
    final before = it.phase;
    it.step(60, 1.0);
    expect(it.phase - before, lessThan(0.1));
    expect(it.radius, lessThan(0.8));
  });

  test('who wants less motion gets the light, and no fronts', () {
    final it = NebulaMotion();
    final before = it.phase;
    run(it, 1, 0.9, calm: true);
    expect(it.level, closeTo(0.9, 0.01));
    expect(it.phase - before, closeTo(0.05, 0.001));
    expect(strongest(it), 0.0);
  });

  void waits(NebulaMotion it, double seconds, {bool lit = false, bool calm = false}) {
    for (var i = 0; i < seconds * 50; i++) {
      it.step(0.02, 0.0, lit: lit, calm: calm);
    }
  }

  test('before the line is open there is no star, and a light runs around', () {
    final it = NebulaMotion(lit: false);
    waits(it, 5);
    expect(it.born, 0.0);
    expect(it.radius, closeTo(0.60, 0.001));
    expect(it.spin, closeTo(2.1, 0.05));
    expect(strongest(it), 0.0);
  });

  test('then it ignites: once, with one front, and it’s the cloud as ever', () {
    final it = NebulaMotion(lit: false);
    waits(it, 1);
    waits(it, 0.3, lit: true);
    expect(it.born, closeTo(0.4, 0.03));
    expect(it.fronts.where((f) => f.punch > 0), hasLength(1));
    for (var i = 0; i < 100; i++) {
      it.step(0.02, 0.0);
      expect(it.radius, lessThan(1.0));
    }
    expect(it.born, 1.0);
    waits(it, 2, lit: true);
    expect(it.radius, closeTo(0.74, 0.005));
    expect(it.fronts.where((f) => f.punch > 0), hasLength(1));
  });

  test('a cloud that was always lit doesn’t ignite', () {
    final it = NebulaMotion();
    waits(it, 1, lit: true);
    expect(it.born, 1.0);
    expect(it.fronts.where((f) => f.punch > 0), isEmpty);
  });

  test('who wants less motion sees it light up, and nothing bursts', () {
    final it = NebulaMotion(lit: false);
    waits(it, 5, calm: true);
    expect(it.spin, closeTo(0.25, 0.01));
    waits(it, 1, lit: true, calm: true);
    expect(it.born, 1.0);
    expect(strongest(it), 0.0);
  });

  Widget host(
    double Function() loudness, {
    bool calm = false,
    bool thinking = false,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: calm),
      child: Center(
        child: VoiceNebula(size: 96, loudness: loudness, thinking: thinking),
      ),
    ),
  );
  NebulaMotion motion(WidgetTester tester) =>
      tester.state<VoiceNebulaState>(find.byType(VoiceNebula)).motion;
  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
  }

  testWidgets('on the page it follows what it’s told', (tester) async {
    var loud = 0.0;
    await tester.pumpWidget(host(() => loud));
    await wait(tester);
    expect(motion(tester).level, 0.0);
    expect(tester.getSize(find.byType(VoiceNebula)), const Size(96, 96));
    loud = 0.9;
    await wait(tester);
    expect(motion(tester).level, closeTo(0.9, 0.02));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('while it thinks it breathes, and the phone’s wish for less '
      'motion counts', (tester) async {
    await tester.pumpWidget(host(() => 0.0, thinking: true));
    await wait(tester);
    expect(motion(tester).level, inExclusiveRange(0.0, 0.27));
    final before = motion(tester).phase;
    await tester.pumpWidget(host(() => 0.9, calm: true));
    await wait(tester);
    expect(motion(tester).phase - before, closeTo(0.05, 0.005));
    await tester.pumpWidget(const SizedBox());
  });
}
