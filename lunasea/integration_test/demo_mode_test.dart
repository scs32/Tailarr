// The demo house in the real app on an iPhone simulator: the conversation, and
// the Radarr catalogue from assets/demo/. No backend.
//   flutter test integration_test/demo_mode_test.dart -d <sim-udid>
//
// It stops for pictures: it says "PICTURE <name>" and waits until <name>.png is
// in the folder of --dart-define=PICTURES (see tool/first_build.sh).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/main.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/talk.dart';
import 'package:lunasea/modules/chat/widgets/chat_view.dart';
import 'package:lunasea/modules/radarr/routes/radarr/route.dart';
import 'package:lunasea/modules/voice/core/find_voice.dart';
import 'package:lunasea/modules/voice/core/voice.dart';
import 'package:lunasea/router/router.dart';
import 'package:lunasea/router/routes/dashboard.dart';
import 'package:lunasea/system/demo/demo.dart';

import '../test/support/stand_in_line.dart';

const _pictures = String.fromEnvironment('PICTURES');

/// Let the app run for some time, without waiting for everything to stand still.
Future<void> live(WidgetTester tester, Duration time) async {
  final end = DateTime.now().add(time);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> picture(WidgetTester tester, String name) async {
  await live(tester, const Duration(seconds: 1));
  // One line for the script, so not debugPrint, which may cut or delay it.
  // ignore: avoid_print
  print('PICTURE $name');
  if (_pictures.isEmpty) return live(tester, const Duration(seconds: 5));
  final file = File('$_pictures/$name.png');
  for (var i = 0; i < 60 && !file.existsSync(); i++) {
    await live(tester, const Duration(seconds: 1));
  }
}

bool _started = false;

/// The app with the demo switched on, as after "Start Demo Mode".
Future<void> demo() async {
  if (!_started) {
    await bootstrap();
    _started = true;
  }
  await LunaBox.profiles.update(DemoMode.profileName, DemoMode.build());
  LunaSeaDatabase.ENABLED_PROFILE.update(DemoMode.profileName);
  expect(DemoMode.active, isTrue);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // The app's own code in ios/Runner. A channel that is made too early is
  // missing without any error, and then there are no push messages.
  testWidgets('the app on the iPhone answers', (tester) async {
    const own = 'com.stephenspeicher.tailarr';
    expect(
      await const MethodChannel('$own/push').invokeMethod('getPushEnvironment'),
      isIn(['development', 'production']),
    );
    expect(
      await const MethodChannel('$own/voice_audio')
          .invokeMethod('probeSession'),
      containsPair('sampleRate', isA<double>()),
    );
    for (final on in [true, false]) {
      await const MethodChannel('$own/voice_audio')
          .invokeMethod<void>('keepScreenOn', on);
    }
  }, skip: !Platform.isIOS);

  testWidgets('a conversation in the demo house', (tester) async {
    await demo();
    await tester.pumpWidget(const LunaBIOS());
    LunaRouter.router.go(DashboardRoutes.HOME.path);
    await live(tester, const Duration(seconds: 3));

    Future<void> ask(String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      FocusManager.instance.primaryFocus?.unfocus();
      // Otherwise the next text finds no keyboard, and is lost.
      tester.binding.focusedEditable = null;
      await live(tester, const Duration(seconds: 1));
    }

    /// The answer came to its end.
    Future<void> answered() async {
      for (var i = 0; i < 30; i++) {
        if (find.byTooltip('Stop').evaluate().isEmpty) return;
        await live(tester, const Duration(seconds: 1));
      }
      fail('The answer never came to its end');
    }

    await picture(tester, 'chat-1-start');
    await ask('What can we watch tonight?');
    await answered();
    expect(find.textContaining('Cosmos Laundromat\n'), findsWidgets);
    await picture(tester, 'chat-2-posters');

    await ask('Can we get Sprite Fright and Charge?');
    await answered();
    expect(find.text('Yes'), findsNWidgets(2));
    await picture(tester, 'chat-3-questions');

    await tester.tap(find.text('Yes').first);
    await live(tester, const Duration(seconds: 1));
    await answered();
    expect(find.textContaining('Requested “Sprite Fright” (2021).'), findsOneWidget);
    await picture(tester, 'chat-4-yes');

    await tester.tap(find.byIcon(Icons.history_rounded));
    await live(tester, const Duration(seconds: 1));
    await picture(tester, 'chat-5-conversations');
  });

  testWidgets('the simple look in the demo house', (tester) async {
    await demo();
    // The server says both together with its services.
    final profile = LunaProfile.current
      ..serverOwned = true
      ..uiBasic = true;
    await profile.save();
    await tester.pumpWidget(const LunaBIOS());
    LunaRouter.router.go(DashboardRoutes.HOME.path);
    await live(tester, const Duration(seconds: 3));
    expect(find.byIcon(Icons.menu_rounded), findsNothing);
    await picture(tester, 'simple-1-start');
    await tester.tap(find.byTooltip('More'));
    await live(tester, const Duration(seconds: 1));
    expect(find.text('Leave Server'), findsOneWidget);
    await picture(tester, 'simple-2-leave');
  });

  // The page and everything behind it are the app's own. Only the line to the
  // server and the sound are made up, so nothing is heard and nothing is sent.
  testWidgets('talking in the demo house', (tester) async {
    await demo();
    await tester.pumpWidget(const LunaBIOS());
    LunaRouter.router.go(DashboardRoutes.HOME.path);
    await live(tester, const Duration(seconds: 3));
    final page = tester.element(find.byType(ChatView));
    page.read<ChatState>().startNew();
    final line = Line();
    final talk = page.read<TalkState>()
      ..find = (() async => FoundVoice(line))
      ..sound = Sound.new;

    await talk.start();
    await picture(tester, 'talk-1-open');

    line
      ..say(const VoiceHeard('Can we get Charge?'))
      ..asked('Can we get Charge?')
      ..text('Charge (2022) isn’t here yet. I can ask for it.')
      ..say(
        VoiceAnswer(
          ChatCards([
            ChatCard.fromJson({
              'title': 'Charge',
              'year': 2022,
              'media_type': 'movie',
              'poster': DemoMode.poster('charge'),
            }),
          ]),
        ),
      )
      ..asks('“Charge” (2022)')
      ..end('a1')
      ..say(const VoiceSays('Charge isn’t here yet. Shall I ask for it?'))
      ..say(VoiceSound(tone(4000)));
    await live(tester, const Duration(seconds: 1));
    expect(find.text('Yes'), findsOneWidget);
    await picture(tester, 'talk-2-answer');

    line.say(const VoiceQuiet(Duration(seconds: 20)));
    await live(tester, const Duration(seconds: 1));
    await picture(tester, 'talk-3-quiet');

    line.say(
      const VoiceClosed(
        'quiet',
        text: 'Nobody was talking, so I closed the line.',
      ),
    );
    await live(tester, const Duration(seconds: 1));
    expect(find.text('Talk Again'), findsOneWidget);
    await picture(tester, 'talk-4-closed');
  });

  testWidgets('Radarr catalogue renders demo fixtures', (tester) async {
    await demo();
    await tester.pumpWidget(
      LunaState.providers(
        child: MaterialApp(
          theme: LunaTheme().activeTheme(),
          darkTheme: LunaTheme().activeTheme(),
          home: const RadarrRoute(),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(seconds: 2));

    // The Blender open-movie titles from assets/demo/radarr/movies.json.
    expect(find.text('Big Buck Bunny', findRichText: true), findsWidgets);

    await picture(tester, 'demo');
  });
}
