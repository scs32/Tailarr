// Talking inside of the conversation. An open line costs money, so most of this
// is about when it's closed; the rest is that what was said, tapped and typed
// meanwhile ends up where it belongs.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/playback.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/modules/chat/core/talk.dart';
import 'package:lunasea/modules/chat/widgets/chat_view.dart';
import 'package:lunasea/modules/voice/core/find_voice.dart';
import 'package:lunasea/modules/voice/core/line_voice.dart';
import 'package:lunasea/modules/voice/core/state.dart';
import 'package:lunasea/modules/voice/core/voice.dart';
import 'package:lunasea/modules/voice/core/voice_audio_io.dart';
import 'package:lunasea/modules/voice/core/voice_credentials.dart';
import 'package:lunasea/modules/voice/routes/voice/route.dart';
import 'package:lunasea/router/router.dart';
import 'package:lunasea/router/routes/dashboard.dart';

import 'support/stand_in_server.dart';

class Line implements LineVoice {
  final _events = StreamController<VoiceEvent>();
  final List<String> sent = [];
  final List<Uint8List> heard = [];
  Completer<void>? opening;
  bool opened = false;
  bool closed = false;

  @override
  Map<String, dynamic> before = const {};
  @override
  String get url => '';
  @override
  Duration get patience => Duration.zero;
  @override
  int get hears => 24000;
  @override
  int get speaks => 24000;
  @override
  Stream<VoiceEvent> get events => _events.stream;
  @override
  Future<void> open() async {
    opened = true;
    await opening?.future;
  }

  @override
  void hear(Uint8List sound) => heard.add(sound);
  @override
  void write(String text, {String? after}) =>
      sent.add('write $text${after == null ? '' : ' after $after'}');
  @override
  void tap(String question, {required bool yes}) =>
      sent.add('tap $question $yes');
  @override
  Future<void> close() async => closed = true;

  void say(VoiceEvent event) => _events.add(event);
  void asked(String text) => say(VoiceAsked(text, spoken: true));
  void arrived() => say(const VoiceAsked('', spoken: false));
  void text(String text) => say(VoiceAnswer(ChatText(text)));
  void end(String id, {bool whole = true}) =>
      say(VoiceAnswer(ChatEnd(id, complete: whole)));
  void asks(String id, {bool onlyButton = false}) => say(
        VoiceAnswer(
          ChatAsks.fromJson({
            'id': id,
            'text': 'Ready to request $id. Shall I?',
            'expires_in': 300,
            'only_button': onlyButton,
            'buttons': [
              {'text': 'Yes', 'yes': true},
              {'text': 'No', 'yes': false},
            ],
          }),
        ),
      );
}

class Sound extends VoiceAudioIO {
  Sound({super.hears, super.speaks});

  static bool allowed = true;
  static Completer<void>? asking;
  static Completer<void>? starting;
  static Completer<void>? ending;

  /// What happened to the one sound of the phone, in this order.
  static final List<String> order = [];
  final List<Uint8List> played = [];
  void Function(Uint8List)? microphone;
  bool off = true;

  @override
  Future<bool> ensureMicPermission() async {
    await asking?.future;
    return allowed;
  }

  @override
  Future<void> startPlayback() async {
    order.add('starts');
    await starting?.future;
    off = false;
  }

  @override
  Future<void> captureInto(void Function(Uint8List pcm16) onChunk) async =>
      microphone = onChunk;
  @override
  void feedPlayback(Uint8List pcm24) => played.add(pcm24);
  @override
  Future<void> dispose() async {
    off = true;
    await ending?.future;
    order.add('off');
  }
}

/// [ms] milliseconds of a loud tone, or of silence.
Uint8List tone(int ms, {bool loud = true}) => Uint8List.sublistView(
      Int16List(24 * ms)..fillRange(0, 24 * ms, loud ? 9000 : 0),
    );

late StandInServer server;
final lines = <Line>[];
final sounds = <Sound>[];
final screen = <Object?>[];
late FutureOr<FoundVoice?> Function() theVoice;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.tailarr.tailscale_embed/method'),
      (call) async => call.method == 'status'
          ? '{"running": true, "tailnet": {"magicDNSSuffix": "example.ts.net"}}'
          : null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) => Completer<Object?>().future,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.stephenspeicher.tailarr/voice_audio'),
      (call) async {
        if (call.method == 'keepScreenOn') screen.add(call.arguments);
        return null;
      },
    );
    lines.clear();
    sounds.clear();
    screen.clear();
    Sound.allowed = true;
    Sound.asking = Sound.starting = Sound.ending = null;
    Sound.order.clear();
    theVoice = () {
      lines.add(Line());
      return FoundVoice(lines.last);
    };
    server = StandInServer(
      (call) => call.path == '/self/ai/chat' && call.body.isEmpty
          ? Answer.json({'ok': false, 'error': 'Empty.', 'why': 'not_valid'}, 400)
          : Answer.json({'ok': false}, 404),
    );
    HttpOverrides.global = server;
    await openProfiles({
      'Home': serverProfile()..tailscaleIdentity = 'home-1',
      'Cabin': serverProfile(host: 'https://cabin.example.ts.net')
        ..tailscaleIdentity = 'cabin-1',
    });
  });

  tearDown(() async {
    HttpOverrides.global = null;
    binding.resetInternalState();
    await Hive.close();
  });

  ChatState chat(WidgetTester tester) =>
      tester.element(find.byType(ChatView)).read<ChatState>();
  TalkState talk(WidgetTester tester) =>
      tester.element(find.byType(ChatView)).read<TalkState>();
  Finder button(String text) => find.widgetWithText(LunaButton, text);
  Finder says(String text) => find.textContaining(text, findRichText: true);

  Future<void> start(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Talk'));
    await settle(tester);
  }

  Future<void> write(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
  }

  void check(String what, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(what, (tester) async {
        LunaRouter().initialize();
        LunaRouter.router.go('/dashboard');
        await tester.pumpWidget(
          LunaState.providers(
            child: ChangeNotifierProvider(
              create: (context) => TalkState(
                context.read<ChatState>(),
                find: () async => theVoice(),
                sound: ({hears = 0, speaks = 0}) {
                  sounds.add(Sound(hears: hears, speaks: speaks));
                  return sounds.last;
                },
              ),
              child: MaterialApp.router(routerConfig: LunaRouter.router),
            ),
          ),
        );
        await settle(tester);
        await body(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 6));
      });

  group('While somebody talks', () {
    check('it says who hears it before the microphone is on', (tester) async {
      theVoice = () {
        lines.add(Line()..opening = Completer());
        return FoundVoice(lines.last);
      };
      await start(tester);
      expect(says('What you say goes to OpenAI.'), findsOneWidget);
      expect(sounds.single.microphone, isNull);
    });

    check('the microphone goes to the server, and its voice to the speaker',
        (tester) async {
      await start(tester);
      expect(says('Talk now.'), findsOneWidget);
      sounds.single.microphone!(tone(50));
      expect(lines.single.heard, [tone(50)]);
      lines.single.say(VoiceSound(tone(100)));
      await settle(tester);
      expect(sounds.single.played, [tone(100)]);
      await settle(tester, const Duration(seconds: 1));
      expect(screen, [true]);
    });

    check('what was understood and its answer are in the conversation',
        (tester) async {
      await start(tester);
      lines.single
        ..say(const VoiceHeard('Can we get '))
        ..say(const VoiceHeard('Sintel?'))
        ..asked('Can we get Sintel?')
        ..say(const VoiceAnswer(ChatLooking('Looking in the library')));
      await settle(tester);
      expect(says('Looking in the library'), findsOneWidget);
      expect(says('Can we get Sintel?'), findsNWidgets(2));
      lines.single
        ..text('Sintel (2010) is here.')
        ..say(const VoiceSays('Good news, '))
        ..say(const VoiceSays('it is here!'))
        ..say(const VoiceAnswer(ChatDone('Marked it as seen.')))
        ..end('a1');
      await settle(tester);
      expect(says('Sintel (2010) is here.'), findsOneWidget);
      expect(says('Good news, it is here!'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

      final kept = ChatStore.all(ChatStore.owner).single;
      expect(kept.after, 'a1');
      expect(kept.turns.single.you, 'Can we get Sintel?');
      expect(kept.turns.single.text, 'Sintel (2010) is here.');
      expect(kept.toJson().toString(), isNot(contains('Good news')));
    });

    check('the server hears what was written before', (tester) async {
      await start(tester);
      lines.single
        ..asked('Hello')
        ..text('Good evening.')
        ..end('a1');
      await settle(tester);
      await tester.tap(find.byTooltip('Hang Up'));
      await settle(tester);
      await start(tester);
      expect(lines.last.before, {
        'said': [
          {'who': 'you', 'text': 'Hello'},
          {'who': 'tailarr', 'text': 'Good evening.'},
        ],
        'after': 'a1',
      });
    });

    check('a tap goes through the line, and names its question',
        (tester) async {
      await start(tester);
      lines.single
        ..asked('Both, please')
        ..asks('q1')
        ..asks('q2')
        ..end('a1');
      await settle(tester);
      await tester.tap(button('Yes').last);
      await settle(tester);
      expect(lines.single.sent, ['tap q2 true']);
      expect(server.to('/self/ai/chat', 'POST').where((c) => c.body.isNotEmpty),
          isEmpty);
      lines.single
        ..arrived()
        ..say(const VoiceAnswer(ChatDone('Requested q2.')))
        ..end('a2');
      await settle(tester);
      expect(says('Requested q2.'), findsOneWidget);
      expect(says('You said yes.'), findsOneWidget);
    });

    check('a typed message ends the answer before it', (tester) async {
      await start(tester);
      lines.single
        ..asked('What can we watch?')
        ..text('There is ')
        ..asks('q1');
      await settle(tester);
      await write(tester, 'Only short ones');
      expect(lines.single.sent, ['write Only short ones']);
      // What still comes is the answer before it.
      lines.single
        ..text('a lot.')
        ..end('a1', whole: false)
        ..arrived()
        ..text('Three short ones.')
        ..end('a2');
      await settle(tester);
      final turns = chat(tester).current.turns;
      expect([for (final one in turns) '${one.you}: ${one.text}'], [
        'What can we watch?: There is a lot.',
        'Only short ones: Three short ones.',
      ]);
      expect(button('Yes'), findsNothing);
      expect(chat(tester).busy, isFalse);
    });

    check('the next spoken question ends the ones before it', (tester) async {
      await start(tester);
      lines.single
        ..asked('Sintel, please')
        ..asks('q1')
        ..end('a1');
      await settle(tester);
      expect(button('Yes'), findsOneWidget);
      lines.single.asked('Forget it');
      await settle(tester);
      expect(button('Yes'), findsNothing);
      expect(says('This question is over.'), findsOneWidget);
    });

    check('what it still had to say is gone when somebody speaks over it',
        (tester) async {
      await start(tester);
      for (var i = 0; i < 30; i++) {
        lines.single.say(VoiceSound(tone(100)));
      }
      lines.single.say(const VoiceInterrupted());
      await settle(tester, const Duration(seconds: 4));
      expect(sounds.single.played.length, lessThan(10));
    });

    check('what can’t be undone has only its button', (tester) async {
      await start(tester);
      lines.single
        ..asked('Delete Sintel')
        ..asks('q1', onlyButton: true)
        ..end('a1');
      await settle(tester);
      expect(says('Only the button does it.'), findsOneWidget);
      await tester.tap(button('Yes'));
      await settle(tester);
      expect(lines.single.sent, ['tap q1 true']);
    });

    group('a typed “Yes” names the questions on the page:', () {
      Future<void> twoOpen(WidgetTester tester) async {
        await start(tester);
        lines.single
          ..asked('Both, please')
          ..asks('q1')
          ..asks('q2')
          ..end('a1');
        await settle(tester);
      }

      check('those of the last answer', (tester) async {
        await twoOpen(tester);
        await write(tester, 'Yes');
        expect(lines.single.sent, ['write Yes after a1']);
      });

      check('the other one after a tap', (tester) async {
        await twoOpen(tester);
        await tester.tap(button('Yes').first);
        await settle(tester);
        lines.single
          ..arrived()
          ..end('a2');
        await settle(tester);
        await write(tester, 'Yes');
        expect(lines.single.sent.last, 'write Yes after a1');
      });

      check('the same ones after “busy”', (tester) async {
        await twoOpen(tester);
        await write(tester, 'Yes');
        lines.single
          ..arrived()
          ..say(const VoiceAnswer(ChatProblem('busy', 'Later.')))
          ..end('x', whole: false);
        await settle(tester);
        await write(tester, 'Yes');
        expect(lines.single.sent.last, 'write Yes after a1');
      });

      check('none while the next answer still comes', (tester) async {
        await twoOpen(tester);
        lines.single
          ..asked('And Charge')
          ..asks('q3');
        await settle(tester);
        await write(tester, 'Yes');
        expect(lines.single.sent, ['write Yes']);
      });

      check('none after an answer that isn’t whole', (tester) async {
        await twoOpen(tester);
        lines.single
          ..asked('And Charge')
          ..end('a2', whole: false);
        await settle(tester);
        await write(tester, 'Yes');
        expect(lines.single.sent, ['write Yes']);
      });
    });

    check('no word does what can’t be undone, and the page says so',
        (tester) async {
      await start(tester);
      lines.single
        ..asked('Delete Sintel')
        ..asks('q1', onlyButton: true)
        ..end('a1');
      await settle(tester);
      expect(says('Only the button does it.'), findsOneWidget);
      expect(
        find.textContaining(RegExp('say yes|said yes', caseSensitive: false)),
        findsNothing,
      );
      await write(tester, 'Yes');
      await tester.tap(find.byTooltip('Hang Up'));
      await settle(tester);
      // It can't have been done.
      expect(says('it may have gone through'), findsNothing);
      expect(button('Ask If It Went Through'), findsNothing);
    });

    check('the buttons come back when a message came to nothing',
        (tester) async {
      await start(tester);
      lines.single
        ..asked('Sintel, please')
        ..asks('q1')
        ..end('a1');
      await settle(tester);
      await write(tester, 'Yes');
      expect(button('Yes'), findsNothing);
      lines.single
        ..arrived()
        ..say(const VoiceAnswer(ChatProblem('money', 'The buttons work.')))
        ..end('x', whole: false);
      await settle(tester);
      expect(button('Yes'), findsOneWidget);
      expect(chat(tester).before['after'], 'a1');
    });

    check('they stay away when it also cut an answer short', (tester) async {
      await start(tester);
      lines.single
        ..asked('Sintel, please')
        ..asks('q1')
        ..end('a1')
        ..asked('And Charge')
        ..asks('q2');
      await settle(tester);
      await write(tester, 'Yes');
      lines.single
        ..end('a2', whole: false)
        ..arrived()
        ..say(const VoiceAnswer(ChatProblem('busy', 'Later.')))
        ..end('x', whole: false);
      await settle(tester);
      expect(button('Yes'), findsNothing);
      expect(chat(tester).before, isNot(contains('after')));
    });

    check('a line that broke takes `after` with it', (tester) async {
      await start(tester);
      lines.single
        ..asked('Sintel, please')
        ..asks('q1')
        ..end('a1');
      await settle(tester);
      await write(tester, 'Yes');
      lines.single.say(const VoiceClosed('broke', text: 'Gone.', broke: true));
      await settle(tester);
      expect(button('Yes'), findsNothing);
      expect(says('it may have gone through'), findsOneWidget);
      expect(chat(tester).before, isNot(contains('after')));
    });

    check('only one message waits at a time', (tester) async {
      await start(tester);
      await write(tester, 'One');
      await tester.enterText(find.byType(TextField).first, 'Two');
      await tester.pump();
      expect(find.byTooltip('Send'), findsNothing);
      lines.single.arrived();
      await settle(tester);
      expect(find.byTooltip('Send'), findsOneWidget);
    });

    check('a word while a message is on its way stands before it',
        (tester) async {
      await start(tester);
      await write(tester, 'Typed');
      lines.single
        ..asked('Spoken')
        ..text('To the spoken one.')
        ..end('a1')
        ..arrived()
        ..text('To the typed one.')
        ..end('a2');
      await settle(tester);
      final turns = chat(tester).current.turns;
      expect([for (final one in turns) '${one.you}: ${one.text}'], [
        'Spoken: To the spoken one.',
        'Typed: To the typed one.',
      ]);
    });
  });

  group('The line is closed', () {
    void isOff() {
      expect(lines.last.closed, isTrue, reason: 'the line is still open');
      expect(sounds.last.off, isTrue, reason: 'the microphone is still on');
      expect(screen.last, isFalse, reason: 'the screen stays on');
    }

    check('by hanging up, and the answer that came says so', (tester) async {
      await start(tester);
      lines.single.asked('Hello');
      await settle(tester);
      await tester.tap(find.byTooltip('Hang Up'));
      await settle(tester);
      isOff();
      expect(says('You stopped this answer.'), findsOneWidget);
      expect(find.byTooltip('Talk'), findsOneWidget);
    });

    check('and a conversation that was deleted meanwhile stays deleted',
        (tester) async {
      await start(tester);
      lines.single.asked('Hello');
      await settle(tester);
      // As when this person's account is gone: first the conversations, and
      // then everything begins anew.
      await ChatStore.deleteAll(ChatStore.owner);
      LunaState.reset(tester.element(find.byType(ChatView)));
      await settle(tester);
      isOff();
      expect(ChatStore.all(ChatStore.owner), isEmpty);
    });

    check('by hanging up while it opens', (tester) async {
      final opening = Completer<void>();
      theVoice = () {
        lines.add(Line()..opening = opening);
        return FoundVoice(lines.last);
      };
      await start(tester);
      expect(says('Opening the line…'), findsOneWidget);
      await tester.tap(find.byTooltip('Hang Up'));
      await settle(tester);
      isOff();
      opening.complete();
      await settle(tester);
      expect(sounds.single.microphone, isNull);
      expect(talk(tester).phase, TalkPhase.off);
    });

    for (final (what, set) in [
      ('asks for the microphone', (Completer<void> it) => Sound.asking = it),
      ('opens the speaker', (Completer<void> it) => Sound.starting = it),
    ]) {
      check('by hanging up while the phone still $what', (tester) async {
        final it = Completer<void>();
        set(it);
        await start(tester);
        await tester.tap(find.byTooltip('Hang Up'));
        await settle(tester);
        it.complete();
        await settle(tester);
        expect(lines.single.opened, isFalse);
        expect(sounds.single.off, isTrue, reason: 'the speaker stays open');
      });
    }

    check('by the server when nobody talks, and one tap opens it again',
        (tester) async {
      await start(tester);
      lines.single.say(const VoiceQuiet(Duration(seconds: 10)));
      await settle(tester);
      expect(says('Nobody is talking. The line closes in 10 seconds.'),
          findsOneWidget);
      await settle(tester, const Duration(seconds: 7));
      expect(says('The line closes in 3 seconds.'), findsOneWidget);
      lines.single.say(
        const VoiceClosed('quiet', text: 'Nobody talked for 30 seconds.'),
      );
      await settle(tester);
      isOff();
      expect(says('Nobody talked for 30 seconds.'), findsOneWidget);
      await tester.tap(button('Talk Again'));
      await settle(tester);
      expect(lines, hasLength(2));
      expect(says('Nobody talked for 30 seconds.'), findsNothing);
    });

    check('by nobody while it can’t be seen', (tester) async {
      await start(tester);
      server.answer = (_) => Answer.json({'ok': false}, 404);
      await tester.runAsync(chat(tester).look);
      await settle(tester);
      expect(find.byTooltip('Hang Up'), findsOneWidget);
    });

    check('later when somebody talks after all', (tester) async {
      await start(tester);
      lines.single
        ..say(const VoiceQuiet(Duration(seconds: 10)))
        ..say(const VoiceQuiet(null));
      await settle(tester);
      expect(says('Nobody is talking'), findsNothing);
    });

    check('without “again” when that wouldn’t help', (tester) async {
      await start(tester);
      lines.single.say(
        const VoiceClosed('money', text: 'The money is used up.', again: false),
      );
      await settle(tester);
      expect(says('The money is used up.'), findsOneWidget);
      expect(button('Talk Again'), findsNothing);
      await tester.tap(button('Close'));
      await settle(tester);
      expect(says('The money is used up.'), findsNothing);
    });

    check('when the app goes away', (tester) async {
      await start(tester);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
      isOff();
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
      expect(says('You left the app, so the line was closed.'), findsOneWidget);
      expect(lines, hasLength(1));
    });

    // ⚠️ On another page nobody sees that the microphone is on.
    for (final (what, leave) in <(String, void Function())>[
      ('another page', () => LunaRouter.router.go('/settings')),
      ('a page above it', () => LunaRouter.router.push('/settings')),
      ('the list of conversations', DashboardRoutes.CONVERSATIONS.go),
    ]) {
      check('when somebody goes to $what', (tester) async {
        await start(tester);
        leave();
        await settle(tester, const Duration(seconds: 1));
        isOff();
        LunaRouter.router.go('/dashboard');
        await settle(tester, const Duration(seconds: 1));
        expect(
          says('You left the conversation, so the line was closed.'),
          findsOneWidget,
        );
        expect(lines, hasLength(1));
      });
    }

    check('when somebody leaves the voice’s own page', (tester) async {
      server.answer = (call) => Answer.json(
            {'ok': true, 'voice': 'line', 'path': '/self/ai/voice'},
          );
      final state =
          tester.element(find.byType(ChatView)).read<VoiceAssistantState>();
      LunaRouter.router.push(VoiceRoute.path);
      await settle(tester, const Duration(seconds: 1));
      await tester.runAsync(state.startVoice);
      await settle(tester, const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Talk').last);
      await settle(tester);
      expect(lines.single.opened, isTrue);
      LunaRouter.router.pop();
      await settle(tester, const Duration(seconds: 1));
      isOff();
    });

    check('not by a question on top of the page', (tester) async {
      await start(tester);
      showDialog<void>(
        context: tester.element(find.byType(ChatView)),
        builder: (_) => const Text('Really?'),
      ).ignore();
      await settle(tester, const Duration(seconds: 1));
      expect(lines.single.closed, isFalse);
      LunaRouter.router.pop();
      await settle(tester, const Duration(seconds: 1));
      expect(find.byTooltip('Hang Up'), findsOneWidget);
    });

    check('when another conversation begins', (tester) async {
      await start(tester);
      lines.single
        ..asked('Hello')
        ..end('a1');
      await settle(tester);
      chat(tester).startNew();
      await settle(tester);
      isOff();
      lines.single.asked('Late');
      await settle(tester);
      expect(chat(tester).current.turns, isEmpty);
    });

    check('by a lost connection, and opens once by itself', (tester) async {
      await start(tester);
      await settle(tester, const Duration(seconds: 20));
      lines.single.asked('Hello');
      await settle(tester);
      const gone =
          VoiceClosed('broke', text: 'The line broke off.', broke: true);
      lines.single.say(gone);
      await settle(tester);
      expect(lines, hasLength(2));
      expect(lines.first.closed, isTrue);
      expect(sounds.first.off, isTrue);
      expect(talk(tester).phase, TalkPhase.open);
      expect(says('broke off before an answer came'), findsOneWidget);

      lines.last.say(gone);
      await settle(tester);
      expect(lines, hasLength(2), reason: 'again and again');
      expect(says('The line broke off.'), findsOneWidget);
      expect(button('Talk Again'), findsOneWidget);
    });

    check('by a lost connection, again and again, without a word',
        (tester) async {
      const gone =
          VoiceClosed('broke', text: 'The line broke off.', broke: true);
      await start(tester);
      for (var i = 0; i < 3; i++) {
        await settle(tester, const Duration(seconds: 15));
        lines.last.say(gone);
        await settle(tester);
      }
      expect(lines, hasLength(2), reason: 'each one costs money');
      expect(button('Talk Again'), findsOneWidget);
    });

    check('by a lost connection, and again after somebody spoke',
        (tester) async {
      const gone =
          VoiceClosed('broke', text: 'The line broke off.', broke: true);
      await start(tester);
      for (var i = 0; i < 3; i++) {
        lines.last.say(const VoiceHeard('Hello'));
        await settle(tester, const Duration(seconds: 15));
        lines.last.say(gone);
        await settle(tester);
      }
      expect(lines, hasLength(4));
      expect(talk(tester).phase, TalkPhase.open);
    });

    check('and the next one waits until the old sound is off', (tester) async {
      final ending = Sound.ending = Completer<void>();
      await start(tester);
      await tester.tap(find.byTooltip('Hang Up'));
      await settle(tester);
      await start(tester);
      expect(Sound.order, ['starts']);
      ending.complete();
      await settle(tester);
      expect(Sound.order.take(3), ['starts', 'off', 'starts']);
      expect(talk(tester).phase, TalkPhase.open);
    });

    check('also when the old one was still starting', (tester) async {
      final starting = Sound.starting = Completer<void>();
      await start(tester);
      await tester.tap(find.byTooltip('Hang Up'));
      await settle(tester);
      await start(tester);
      starting.complete();
      await settle(tester);
      expect(Sound.order, ['starts', 'off', 'starts']);
      expect(sounds.first.off, isTrue);
      expect(sounds.last.off, isFalse);
    });

    check('by a lost connection while nobody talked, and stays closed',
        (tester) async {
      await start(tester);
      await settle(tester, const Duration(seconds: 20));
      lines.single
        ..say(const VoiceQuiet(Duration(seconds: 10)))
        ..say(const VoiceClosed('broke', text: 'Gone.', broke: true));
      await settle(tester);
      expect(lines, hasLength(1));
      expect(says('Gone.'), findsOneWidget);
    });

    check('and a question stays open: its tap goes the usual way',
        (tester) async {
      await start(tester);
      lines.single
        ..asked('Sintel, please')
        ..asks('q1')
        ..end('a1');
      await settle(tester);
      await tester.tap(find.byTooltip('Hang Up'));
      await settle(tester);
      server.calls.clear();
      await tester.tap(button('Yes'));
      await settle(tester);
      expect(lines.single.sent, isEmpty);
      expect(server.calls.single.body, {
        'tap': {'question': 'q1', 'yes': true},
      });
    });
  });

  group('It doesn’t open', () {
    check('without the microphone', (tester) async {
      Sound.allowed = false;
      await start(tester);
      expect(lines.single.opened, isFalse, reason: 'that costs money');
      expect(says('Tailarr may not use the microphone.'), findsOneWidget);
      await write(tester, 'Then I write');
      expect(server.calls.last.body['message'], 'Then I write');
    });

    check('while the server says no', (tester) async {
      theVoice = () => const FoundVoice.none(
            VoiceUnavailableReason.noBadge,
            'Ask Alex for AI access.',
          );
      await start(tester);
      expect(says('Ask Alex for AI access.'), findsOneWidget);
      expect(button('Talk Again'), findsNothing);
    });

    check('on a server with the voice of before: that has its own page',
        (tester) async {
      theVoice = () => null;
      await start(tester);
      expect(find.byType(VoiceRoute), findsOneWidget);
      expect(sounds, isEmpty);
    });
  });

  group('Which voice', () {
    check('the server’s own, when it says so', (tester) async {
      server.answer = (call) => Answer.json(
            {'ok': true, 'voice': 'line', 'path': '/self/ai/voice'},
          );
      server.calls.clear();
      final found = await tester.runAsync(findLine);
      expect(server.calls.single.path, '/self/ai/session');
      expect(server.calls.single.body, {
        'voices': ['line'],
      });
      final voice = found!.voice! as LineVoice;
      expect(voice.url, endsWith('/self/ai/voice'));
      expect(voice.url, startsWith('ws://'));
    });

    check('the one of before: no key is made that nobody uses',
        (tester) async {
      server.answer = (call) => Answer.json({
            'ok': true,
            'auth': {'type': 'ephemeral_token', 'value': 'short-lived'},
            'model': 'made-up',
            'mcp_url': 'http://tools.example.ts.net/mcp',
          });
      server.calls.clear();
      expect(await tester.runAsync(findLine), isNull);
      expect([for (final one in server.calls) one.path], ['/self/ai/session']);
    });

    check('none, and the reason', (tester) async {
      server.answer = (call) =>
          Answer.json({'ok': false, 'error': 'Something else.'}, 200);
      final found = await tester.runAsync(findLine);
      expect(found!.voice, isNull);
      expect(found.message, 'Something else.');
    });

    check('what was typed on one server never comes up on another',
        (tester) async {
      server.answer = (call) => Answer.json({'ok': false}, 404);
      final state =
          tester.element(find.byType(ChatView)).read<VoiceAssistantState>();
      await tester.runAsync(() => state.sendText('From before'));
      state.reset();
      server.answer = (call) => Answer.json(
            {'ok': true, 'voice': 'line', 'path': '/self/ai/voice'},
          );
      await tester.runAsync(state.startVoice);
      expect(state.moved, isTrue);
      expect(state.takeDraft(), isEmpty);
    });

    check('today’s assistant moves over to the conversation', (tester) async {
      server.answer = (call) => Answer.json(
            {'ok': true, 'voice': 'line', 'path': '/self/ai/voice'},
          );
      final state =
          tester.element(find.byType(ChatView)).read<VoiceAssistantState>();
      LunaRouter.router.push(VoiceRoute.path);
      await settle(tester, const Duration(seconds: 1));
      await tester.runAsync(() => state.sendText('Is Sintel here?'));
      await settle(tester, const Duration(seconds: 1));
      expect(state.moved, isTrue);
      expect(
        find.descendant(
          of: find.byType(VoiceRoute),
          matching: find.text('Is Sintel here?'),
        ),
        findsOneWidget,
        reason: 'what was typed is lost',
      );
    });
  });

  group('The speaker', () {
    testWidgets('gets the sound only a little ahead', (tester) async {
      final played = <Uint8List>[];
      final speaking = <bool>[];
      final playback = Playback(
        rate: 24000,
        play: played.add,
        onSpeaking: speaking.add,
      );
      // Three seconds at once.
      for (var i = 0; i < 30; i++) {
        playback.add(tone(100));
      }
      expect(played.length, inInclusiveRange(4, 5));
      await tester.pump(const Duration(seconds: 1));
      expect(played.length, inInclusiveRange(5, 15));
      playback.hush();
      final until = played.length;
      await tester.pump(const Duration(seconds: 3));
      expect(played, hasLength(until), reason: 'somebody spoke over it');
      expect(speaking, [true, false]);

      playback.add(tone(100, loud: false));
      expect(played, hasLength(until + 1));
      expect(speaking, [true, false], reason: 'silence isn’t speaking');
      playback.stop();
    });
  });
}
