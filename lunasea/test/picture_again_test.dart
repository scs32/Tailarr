import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lunasea/widgets/ui.dart';

/// A picture from a network that fails the first [fails] times.
class _Flaky extends ImageProvider<_Flaky> {
  _Flaky(this.picture, this.fails);

  final ui.Image picture;
  int fails;
  int asked = 0;

  @override
  Future<_Flaky> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Flaky key, ImageDecoderCallback decode) {
    asked++;
    return OneFrameImageStreamCompleter(
      asked <= fails
          ? Future<ImageInfo>.error(StateError('no connection'))
          : Future.value(ImageInfo(image: picture.clone())),
    );
  }
}

void main() {
  late ui.Image picture;
  setUpAll(() async => picture = await createTestImage(width: 2, height: 3));

  Future<_Flaky> show(WidgetTester tester, int fails) async {
    final flaky = _Flaky(picture, fails);
    await tester.pumpWidget(MaterialApp(
      home: LunaPicture(image: flaky, width: 20, height: 30),
    ));
    await tester.pump();
    return flaky;
  }

  bool there(WidgetTester tester) => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .any((one) => one.image?.height == 3);

  testWidgets('one that did not arrive is fetched again', (tester) async {
    final flaky = await show(tester, 1);
    expect((flaky.asked, there(tester)), (1, false));
    await tester.pump(const Duration(seconds: 1));
    expect(flaky.asked, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect((flaky.asked, there(tester)), (2, true));
    await tester.pump(const Duration(minutes: 2));
    expect(flaky.asked, 2, reason: 'what is there is not fetched again');
  });

  testWidgets('it gives up, and starts again when the app is opened',
      (tester) async {
    final flaky = await show(tester, 5);
    for (final wait in LunaPicture.waits) {
      await tester.pump(wait);
      await tester.pumpAndSettle();
    }
    expect(flaky.asked, 4);
    await tester.pump(const Duration(hours: 1));
    expect(flaky.asked, 4, reason: 'it does not go on for ever');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(flaky.asked, 5);
    await tester.pump(LunaPicture.waits.first);
    await tester.pumpAndSettle();
    expect((flaky.asked, there(tester)), (6, true));
  });

  testWidgets('nothing is fetched for a list that was closed', (tester) async {
    final flaky = await show(tester, 9);
    await tester.pumpWidget(const SizedBox());
    // The test fails by itself when something still waits here.
    expect(flaky.asked, 1);
  });

  testWidgets('a list that is drawn often asks no more often', (tester) async {
    final flaky = await show(tester, 1);
    for (var n = 0; n < 3; n++) {
      await tester.pumpWidget(MaterialApp(
        home: LunaPicture(image: flaky, width: 20, height: 30.0 + n),
      ));
    }
    await tester.pump(LunaPicture.waits.first);
    await tester.pumpAndSettle();
    expect((flaky.asked, there(tester)), (2, true));
    await tester.pump(const Duration(minutes: 1));
    expect(flaky.asked, 2);
  });
}
