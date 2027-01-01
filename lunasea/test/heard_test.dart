// The sign that the microphone hears something.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/modules/voice/core/heard.dart';
import 'package:lunasea/modules/voice/widgets/heard_bars.dart';

import 'support/hum.dart';

void main() {
  test('a quiet room is nothing, a loud voice is all of it', () {
    expect(Heard.loudness(Uint8List(0)), 0.0);
    expect(Heard.loudness(Uint8List(640)), 0.0);
    expect(Heard.loudness(hum(0.002)), 0.0);
    expect(Heard.loudness(hum(0.9)), 1.0);
    final soft = Heard.loudness(hum(0.02));
    final normal = Heard.loudness(hum(0.1));
    expect(soft, greaterThan(0.1));
    expect(normal, greaterThan(soft + 0.2));
    expect(normal, lessThan(1.0));
  });

  test('the low byte comes first, and a byte too many does no harm', () {
    // 0x4000 is half of the loudest, 0x0040 is next to nothing.
    expect(Heard.loudness(Uint8List.fromList([0x00, 0x40])), 1.0);
    expect(Heard.loudness(Uint8List.fromList([0x40, 0x00])), 0.0);
    expect(Heard.loudness(Uint8List.fromList([0x00, 0x40, 0x7f])), 1.0);
  });

  test('a part in the middle of a longer piece is read from its own start', () {
    final whole = Uint8List.fromList([0xff, 0x7f, 0, 0, 0, 0]);
    expect(Heard.loudness(Uint8List.sublistView(whole, 2)), 0.0);
  });

  testWidgets('the bars grow with the voice and are dots without one',
      (tester) async {
    final heard = Heard();
    await tester.pumpWidget(
      MaterialApp(home: Center(child: HeardBars(heard))),
    );
    List<double> heights() => [
          for (final bar in find.byType(AnimatedContainer).evaluate())
            bar.size!.height,
        ];
    expect(heights(), List.filled(5, 4.0));
    heard.add(hum(0.9));
    await tester.pumpAndSettle();
    final loud = heights();
    expect(loud[2], 32.0);
    expect(loud.reduce(math.min), greaterThan(4.0));
    heard.silence();
    await tester.pumpAndSettle();
    expect(heights(), List.filled(5, 4.0));
  });
}
