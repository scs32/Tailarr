// The conversation with Tailarr, from the line that the server sends to what
// the person sees, and back. What matters most: a yes goes to exactly the
// question it was for, and a change is never sent twice.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/database/config.dart';
import 'package:lunasea/database/database.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/modules/chat/widgets/home.dart';
import 'package:lunasea/modules/chat/widgets/turn.dart';
import 'package:lunasea/modules/voice/widgets/assistant_view.dart';
import 'package:lunasea/router/router.dart';
import 'package:lunasea/router/routes/dashboard.dart';
import 'package:lunasea/system/demo/demo.dart';
import 'package:lunasea/utils/profile_tools.dart';

import 'support/stand_in_server.dart' hide settle;
import 'support/stand_in_server.dart' as support show settle;

/// One answer, line by line, as the test says it.
class Talk {
  Talk(this.call);

  final Call call;
  final _lines = StreamController<Object>();
  bool gone = false;

  Map<String, dynamic> get body => call.body;
  Stream<Object> get lines {
    _lines.onCancel = () => gone = true;
    return _lines.stream;
  }

  void line(Object line) => _lines.add(line);
  void text(String text) => line({'event': 'text', 'text': text});
  void asks(String id, String text, {bool onlyButton = false, Map? again}) =>
      line({
        'event': 'question',
        'id': id,
        'text': text,
        'expires_in': again == null ? 300 : 24 * 60 * 60,
        if (again != null) 'again': again,
        'only_button': onlyButton,
        'buttons': [
          {'text': 'Yes', 'yes': true},
          {'text': 'No', 'yes': false},
        ],
      });
  void done(String text) => line({'event': 'done', 'text': text});
  void end(String id, {bool complete = true}) {
    line({'event': 'end', 'answer': id, 'complete': complete, 'cents': 0.2});
    _lines.close();
  }

  void breakOff() => _lines.close();
}

late StandInServer server;
final talks = <Talk>[];

/// The server has a conversation, and each message becomes a [Talk].
FutureOr<Answer> talking(Call call) {
  if (call.path != '/self/ai/chat') return Answer.json({'ok': false}, 404);
  if (call.body.isEmpty) return refusal('not_valid', 'An app is too old.');
  final talk = Talk(call);
  talks.add(talk);
  return Answer.lines(talk.lines);
}

Answer refusal(String? why, String text, [int status = 400]) => Answer.json(
      {'ok': false, 'error': text, if (why != null) 'why': why},
      status,
    );

/// A stream that is cancelled says so outside of the test's own time.
Future<void> settle(WidgetTester tester, [Duration time = Duration.zero]) async {
  await support.settle(tester, time);
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await support.settle(tester);
}

Widget app() => LunaState.providers(
      child: MaterialApp.router(routerConfig: LunaRouter.router),
    );

ChatState state(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).first).read<ChatState>();

Finder button(String text) => find.widgetWithText(LunaButton, text);
Finder says(String text) =>
    find.textContaining(text, findRichText: true);

Future<void> write(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.pump();
  await tester.tap(find.byTooltip('Send'));
  await settle(tester);
}

Future<void> start(WidgetTester tester) async {
  LunaRouter().initialize();
  LunaRouter.router.go('/dashboard');
  await tester.pumpWidget(app());
  await settle(tester);
}

/// The profile's identity that the tunnel has right now.
String runsAs = 'home-1';

/// The state's clocks stop, and nothing moves any more.
Future<void> leave(WidgetTester tester) async {
  await settle(tester, const Duration(seconds: 10));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(minutes: 6));
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const folders = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    // Without an answer here a page in a test waits for it forever.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.tailarr.tailscale_embed/method'),
      (call) async => switch (call.method) {
        'status' =>
          '{"running": true, "tailnet": {"magicDNSSuffix": "example.ts.net"}}',
        'getActiveIdentity' => runsAs,
        _ => null,
      },
    );
    // No folder for the pictures of the web, so none is fetched or kept.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      folders,
      (_) => Completer<Object?>().future,
    );
    talks.clear();
    server = StandInServer(talking);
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

  /// Leaving a profile tidies up its messages, in a folder of the app.
  void theAppHasAFolder() {
    final folder = Directory.systemTemp.createTempSync('chat_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      folders,
      (_) async => folder.path,
    );
  }

  void check(String what, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(what, (tester) async {
        await start(tester);
        await body(tester);
        await leave(tester);
      });

  /// Tailarr asks two things, and its answer came to its end.
  Future<void> twoQuestions(WidgetTester tester) async {
    await write(tester, 'Can we get The Example and The Other?');
    talks.last
      ..text('Two things.')
      ..asks('yes-1', 'Ready to request “The Example”. Shall I do it?')
      ..asks('yes-2', 'Ready to request “The Other”. Shall I do it?')
      ..end('a1');
    await settle(tester);
  }

  Finder inQuestion(String title, String text) => find.descendant(
        of: find.ancestor(
          of: says(title),
          matching: find.byType(ChatQuestionView),
        ),
        matching: button(text),
      );

  group('An answer', () {
    check('comes piece by piece', (tester) async {
      await write(tester, 'Is The Example here?');
      expect(server.calls.last.host, 'tailarr-gate.example.ts.net');
      expect(server.calls.last.method, 'POST');
      expect(talks.single.body, {
        'message': 'Is The Example here?',
        'spoken': false,
        'said': <dynamic>[],
      });
      expect(says('Is The Example here?'), findsOneWidget);

      talks.single.line({'event': 'looking', 'text': 'Looking in the library'});
      await settle(tester);
      expect(says('Looking in the library'), findsOneWidget);

      talks.single.text('Yes, The Example');
      await settle(tester);
      expect(says('Yes, The Example'), findsOneWidget);
      expect(says('Looking in the library'), findsNothing);

      talks.single.text(' is here.');
      talks.single.end('a1');
      await settle(tester);
      expect(says('Yes, The Example is here.'), findsOneWidget);
      expect(find.byTooltip('Stop'), findsNothing);
    });

    check('goes with what was said before, and with its id', (tester) async {
      await write(tester, 'Is The Example here?');
      talks.last
        ..text('Yes.')
        ..end('a1');
      await settle(tester);
      await write(tester, 'And The Other?');
      expect(talks.last.body['after'], 'a1');
      expect(talks.last.body['said'], [
        {'who': 'you', 'text': 'Is The Example here?'},
        {'who': 'tailarr', 'text': 'Yes.'},
      ]);
      talks.last.end('a2');
      await settle(tester);
      await write(tester, 'Thanks');
      expect(talks.last.body['after'], 'a2');
      talks.last.end('a3');
    });

    check('shows its titles with their posters', (tester) async {
      await write(tester, 'What can we watch?');
      talks.last
        ..text('The Example or The Series.')
        ..line({
          'event': 'cards',
          'cards': [
            {
              'title': 'The Example',
              'year': 1999,
              'media_type': 'movie',
              'poster': 'https://pictures.example.com/1.jpg',
            },
            {'title': 'The Series', 'year': null, 'media_type': 'series'},
          ],
        })
        ..end('a1');
      await settle(tester);
      final cards =
          tester.widgetList<ChatPoster>(find.byType(ChatPoster)).toList();
      expect(
        [for (final one in cards) one.card.title],
        ['The Example', 'The Series'],
      );
      expect(
        [
          for (final one in tester
              .widgetList<FadeInImage>(find.byType(FadeInImage)))
            '${one.image}',
        ],
        [contains('https://pictures.example.com/1.jpg')],
      );
      expect(says('1999'), findsOneWidget);
    });

    check('goes on after a line that the app doesn’t know', (tester) async {
      await write(tester, 'Hello');
      talks.last
        ..line({'event': 'wait'})
        ..line({'event': 'something_new', 'text': 'Secret'})
        ..line('{"event": "te\n')
        ..line('[]\n')
        ..text('Hello!')
        ..end('a1');
      await settle(tester);
      expect(says('Hello!'), findsOneWidget);
      expect(says('Secret'), findsNothing);
      expect(says('broke off'), findsNothing);
    });

    check('says what went wrong in the server’s words', (tester) async {
      await write(tester, 'Hello');
      talks.last
        ..line({
          'event': 'problem',
          'why': 'money',
          'text': 'This month’s money is used up.',
        })
        ..end('a1', complete: false);
      await settle(tester);
      expect(says('This month’s money is used up.'), findsOneWidget);
      expect(button('Try Again'), findsNothing);
    });

    check('can be stopped', (tester) async {
      await write(tester, 'Hello');
      talks.last.text('Once upon');
      await settle(tester);
      await tester.tap(find.byTooltip('Stop'));
      await settle(tester);
      expect(talks.last.gone, isTrue, reason: 'the server isn’t told to stop');
      expect(says('You stopped this answer.'), findsOneWidget);
      expect(says('Once upon'), findsOneWidget);
      await write(tester, 'Something else');
      expect(talks, hasLength(2));
      expect(talks.last.body.containsKey('after'), isFalse);
      talks.last.end('a2');
    });
  });

  group('A question', () {
    check('has its words in full, and each its own buttons', (tester) async {
      await twoQuestions(tester);
      expect(
        says('Ready to request “The Example”. Shall I do it?'),
        findsOneWidget,
      );
      expect(button('Yes'), findsNWidgets(2));

      await tester.tap(inQuestion('The Other', 'Yes'));
      await settle(tester);
      expect(talks.last.body, {
        'tap': {'question': 'yes-2', 'yes': true},
      });
      talks.last
        ..text('“The Other” is requested.')
        ..end('a2');
      await settle(tester);
      expect(says('You said yes.'), findsOneWidget);

      await tester.tap(inQuestion('The Example', 'No'));
      await settle(tester);
      expect(talks.last.body, {
        'tap': {'question': 'yes-1', 'yes': false},
      });
      talks.last.end('a3');
      await settle(tester);
      expect(says('You said no.'), findsOneWidget);
      expect(button('Yes'), findsNothing);
      expect(talks, hasLength(3));
    });

    check('waits for the end of its answer', (tester) async {
      await write(tester, 'Can we get The Example?');
      talks.last.asks('yes-1', 'Ready to request “The Example”?');
      await settle(tester);
      await tester.tap(button('Yes'));
      await settle(tester);
      expect(talks, hasLength(1));
      talks.last.end('a1');
      await settle(tester);
      await tester.tap(button('Yes'));
      await settle(tester);
      expect(talks, hasLength(2));
      talks.last.end('a2');
    });

    check('goes out once, also with two quick taps', (tester) async {
      await twoQuestions(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await tester.tap(inQuestion('The Example', 'Yes'));
      await tester.tap(inQuestion('The Other', 'Yes'));
      await settle(tester);
      expect(talks, hasLength(2));
      talks.last.end('a2');
    });

    check('is over with the next message', (tester) async {
      await twoQuestions(tester);
      await write(tester, 'What else is there?');
      talks.last.end('a2');
      await settle(tester);
      expect(button('Yes'), findsNothing);
      expect(says('This question is over.'), findsNWidgets(2));
    });

    check('is over after five minutes', (tester) async {
      await twoQuestions(tester);
      await tester.pump(const Duration(minutes: 4));
      expect(button('Yes'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 70));
      await tester.pump();
      expect(button('Yes'), findsNothing);
      expect(says('This question is over.'), findsNWidgets(2));
    });

    check('is over when its answer broke off', (tester) async {
      await write(tester, 'Can we get The Example?');
      talks.last
        ..asks('yes-1', 'Ready to request “The Example”?')
        ..breakOff();
      await settle(tester);
      expect(button('Yes'), findsNothing);
      await settle(tester, const Duration(seconds: 1));
      await write(tester, 'Can we get The Other?');
      talks.last
        ..asks('yes-2', 'Ready to request “The Other”?')
        ..end('a2', complete: false);
      await settle(tester);
      expect(button('Yes'), findsNothing);
    });

    check('says when only the button does it', (tester) async {
      await write(tester, 'Delete The Example');
      talks.last
        ..asks('yes-1', 'Delete “The Example”?', onlyButton: true)
        ..end('a1');
      await settle(tester);
      expect(
        says('This can’t be undone. Only the button does it.'),
        findsOneWidget,
      );
    });
  });

  // Servers from 0.278.0 on: people ask in words, and act with a tap.
  group('A card that stays', () {
    Map again(String title) => {
          'tool': 'preview_request',
          'args': {'title': title},
          'names': {},
        };
    final pale = find.byWidgetPredicate(
      (one) => one is AnimatedOpacity && one.opacity == 0.4,
    );

    Future<void> twoCards(WidgetTester tester) async {
      await write(tester, 'Can we get The Example and The Other?');
      talks.last
        ..text('Two things.')
        ..asks('yes-1', 'Request “The Example”?', again: again('The Example'))
        ..asks('yes-2', 'Request “The Other”?', again: again('The Other'))
        ..end('a1');
      await settle(tester);
    }

    Conversation kept() => ChatStore.all(ChatStore.owner).single;

    check('can be tapped long after, and shows what came of it', (tester) async {
      await twoCards(tester);
      await write(tester, 'No. What else is there?');
      talks.last
        ..text('A lot.')
        ..end('a2');
      await settle(tester, const Duration(hours: 3));
      expect(button('Yes'), findsNWidgets(2));
      expect(pale, findsNothing);

      final turns = kept().turns.length;
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      expect(talks.last.body, {
        'tap': {'question': 'yes-1', 'yes': true},
      });
      expect(says('Doing it'), findsOneWidget);
      talks.last
        ..done('Requested “The Example”.')
        ..text('Requested “The Example”.')
        ..end('a3');
      await settle(tester);
      expect(says('Requested “The Example”.'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(button('Yes'), findsOneWidget);
      expect(kept().turns, hasLength(turns), reason: 'the list would jump');
      expect(kept().after, 'a2');

      await write(tester, 'And now?');
      final said = json.encode(talks.last.body['said']);
      expect(said, contains('They tapped Yes. Requested “The Example”.'));
      expect(said, isNot(contains('“The Other”? They')));
      talks.last.end('a4');
    });

    check('waits for no other, and goes out once', (tester) async {
      await twoCards(tester);
      await write(tester, 'Something slow');
      final slow = talks.last;
      await tester.tap(inQuestion('The Example', 'Yes'));
      await tester.tap(inQuestion('The Example', 'Yes'));
      await tester.tap(inQuestion('The Other', 'No'));
      await settle(tester);
      expect(talks, hasLength(4));
      for (final talk in talks.skip(2)) {
        final yes = talk.body['tap']['yes'] as bool;
        if (yes) talk.done('Requested.');
        talk
          ..text(yes ? 'Requested.' : 'All right, nothing was changed.')
          ..end('x');
      }
      await settle(tester);
      expect(says('Requested.'), findsOneWidget);
      expect(says('All right, nothing was changed.'), findsOneWidget);
      slow
        ..text('There.')
        ..end('a2');
      await settle(tester);
      expect(says('There.'), findsOneWidget);
      expect(kept().after, 'a2');
    });

    check('is pale when its time is over, and a tap refreshes it',
        (tester) async {
      await twoCards(tester);
      await tester.pump(const Duration(hours: 24, seconds: 1));
      await settle(tester);
      expect(button('Yes'), findsNothing);
      expect(pale, findsNWidgets(2));
      expect(says('Tap to refresh'), findsNWidgets(2));

      await tester.tap(says('The Other”?'));
      await settle(tester);
      expect(talks.last.body, {'again': again('The Other')});
      expect(says('Looking again'), findsOneWidget);
      talks.last
        ..asks('yes-9', 'Request “The Other” in HD?', again: again('The Other'))
        ..end('a2');
      await settle(tester);
      expect(pale, findsOneWidget);
      expect(says('Request “The Other”?'), findsNothing);
      await tester.tap(inQuestion('The Other', 'Yes'));
      await settle(tester);
      expect(talks.last.body['tap'], {'question': 'yes-9', 'yes': true});
      talks.last.end('a3');
    });

    check('is pale when the server doesn’t know it any more', (tester) async {
      await twoCards(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      talks.last
        ..line({'event': 'problem', 'why': 'over', 'text': 'Too old.'})
        ..end('a2', complete: false);
      await settle(tester);
      expect(pale, findsOneWidget);
      await tester.tap(says('Tap to refresh'));
      await settle(tester);
      talks.last
        ..text('“The Example” is here already.')
        ..end('a3');
      await settle(tester);
      expect(says('“The Example” is here already.'), findsOneWidget);
      expect(pale, findsOneWidget);
    });

    check('shows what is different since then', (tester) async {
      await twoCards(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      talks.last
        ..text('Something has changed, so nothing was done yet.')
        ..asks('yes-9', 'Request “The Example”? Alex has to approve it.',
            again: again('The Example'))
        ..end('a2');
      await settle(tester);
      expect(says('Something has changed'), findsOneWidget);
      expect(says('Alex has to approve it.'), findsOneWidget);
      expect(button('Yes'), findsNWidgets(2));
    });

    check('is never sent twice when its answer broke off', (tester) async {
      await twoCards(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      expect(
        Conversation.fromJson(json.decode(json.encode(kept().toJson())))
            .turns
            .first
            .questions
            .first
            .canRefresh(DateTime.now()),
        isTrue,
        reason: 'the app was closed in the middle of it',
      );
      talks.last.breakOff();
      await settle(tester);
      expect(says('this may have gone through'), findsOneWidget);
      expect(pale, findsOneWidget);
      expect(button('Yes'), findsOneWidget);
      await tester.tap(says('Tap to refresh'));
      await settle(tester);
      expect(talks.last.body.keys, ['again']);
      talks.last.end('a3');
    });

    check('works again when the tap never reached the server', (tester) async {
      await twoCards(tester);
      server.answer = (_) => refusal('busy', 'Try again in a minute.');
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      expect(says('Try again in a minute.'), findsOneWidget);
      expect(button('Yes'), findsNWidgets(2));
    });

    check('doesn’t bring back a conversation that was deleted', (tester) async {
      await twoCards(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      await state(tester).delete(kept());
      await settle(tester);
      talks.last
        ..done('Requested.')
        ..end('a2');
      await settle(tester);
      expect(ChatStore.all(ChatStore.owner), isEmpty);
    });

    check('keeps what came of it when its conversation is opened again',
        (tester) async {
      await twoCards(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      final answer = talks.last;
      state(tester).startNew();
      await settle(tester);
      state(tester).open(state(tester).earlier.single);
      await settle(tester);
      expect(says('may have gone through'), findsNothing);
      expect(says('Doing it'), findsOneWidget);
      await write(tester, 'What else is there?');
      answer
        ..done('Requested “The Example”.')
        ..text('Requested “The Example”.')
        ..end('a2');
      talks.last
        ..text('A lot.')
        ..end('a3');
      await settle(tester);
      expect(says('Requested “The Example”.'), findsOneWidget);
      expect(kept().turns, hasLength(2));
      expect(kept().turns.first.questions.first.outcome,
          'Requested “The Example”.');
    });

    check('doesn’t bring back a conversation of a profile that is gone',
        (tester) async {
      await twoCards(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      await ChatStore.forget(ChatStore.owner);
      talks.last
        ..done('Requested.')
        ..end('a2');
      await settle(tester);
      expect(ChatStore.all(ChatStore.owner), isEmpty);
    });

    check('is counted in the list of the conversations', (tester) async {
      await twoCards(tester);
      DashboardRoutes.CONVERSATIONS.go();
      await settle(tester, const Duration(seconds: 1));
      expect(says('2 cards wait for a tap'), findsOneWidget);
    });
  });

  group('What the card says is what a yes does', () {
    Map<String, dynamic> sent() => talks.last.body;

    void problem(String why) => talks.last
      ..line({'event': 'problem', 'why': why, 'text': 'The buttons work.'})
      ..end('no-$why', complete: false);

    for (final why in ['money', 'busy', 'count', 'provider', 'away']) {
      check('“$why”: the buttons come back, and work', (tester) async {
        await twoQuestions(tester);
        await write(tester, 'Yes');
        problem(why);
        await settle(tester);
        expect(button('Yes'), findsNWidgets(2));
        await tester.tap(inQuestion('“The Other”', 'Yes'));
        await settle(tester);
        expect(sent(), {
          'tap': {'question': 'yes-2', 'yes': true},
        });
      });
    }

    for (final (what, happens) in [
      ('something was done', () {
        talks.last.done('Requested “The Example”.');
        problem('away');
      }),
      ('it may still go through', () => problem('slow')),
      ('nobody knows what happened', () => problem('fault')),
    ]) {
      check('they stay away when $what', (tester) async {
        await twoQuestions(tester);
        await write(tester, 'Yes');
        happens();
        await settle(tester);
        expect(button('Yes'), findsNothing);
        await write(tester, 'Yes');
        expect(sent(), isNot(contains('after')));
      });
    }

    check('they stay away after a no', (tester) async {
      await twoQuestions(tester);
      await write(tester, 'No, thanks');
      problem('busy');
      await settle(tester);
      expect(button('Yes'), findsNothing);
      await write(tester, 'Yes');
      expect(sent(), isNot(contains('after')));
    });

    check('“Yes” once more after “busy” is for the same questions',
        (tester) async {
      await twoQuestions(tester);
      await write(tester, 'Yes');
      problem('busy');
      await settle(tester);
      await tester.tap(button('Try Again'));
      await settle(tester);
      expect(sent(), containsPair('message', 'Yes'));
      expect(sent(), containsPair('after', 'a1'));
    });

    check('“Yes” after a tap is for the other question', (tester) async {
      await twoQuestions(tester);
      await tester.tap(inQuestion('“The Example”', 'Yes'));
      await settle(tester);
      talks.last
        ..done('Requested “The Example”.')
        ..end('a2');
      await settle(tester);
      expect(button('Yes'), findsOneWidget);
      await write(tester, 'Yes');
      expect(sent(), containsPair('after', 'a1'));
    });

    for (final (what, happens) in [
      (
        'was stopped',
        (WidgetTester tester) => tester.tap(find.byTooltip('Stop')),
      ),
      ('broke off', (WidgetTester tester) async => talks.last.breakOff()),
    ]) {
      check('after an answer that $what, “Yes” is for none', (tester) async {
        await twoQuestions(tester);
        await write(tester, 'What is The Example about?');
        await happens(tester);
        await settle(tester);
        expect(button('Yes'), findsNothing);
        await write(tester, 'Yes');
        expect(sent(), isNot(contains('after')));
      });
    }

    check('also when the app was closed in the middle', (tester) async {
      await twoQuestions(tester);
      await write(tester, 'What is The Example about?');
      final kept = ChatStore.all(ChatStore.owner).single;
      expect(kept.openQuestions(DateTime.now()), isEmpty);
      expect(kept.after, isNull);
    });

    check('a stopped “Yes” says that it may have gone through',
        (tester) async {
      await twoQuestions(tester);
      await write(tester, 'Yes');
      await tester.tap(find.byTooltip('Stop'));
      await settle(tester);
      expect(says('it may have gone through'), findsOneWidget);
      expect(button('Ask If It Went Through'), findsOneWidget);
      expect(button('Try Again'), findsNothing);
    });

    check('a stopped tap leaves the other question open', (tester) async {
      await twoQuestions(tester);
      await tester.tap(inQuestion('“The Example”', 'Yes'));
      await settle(tester);
      await tester.tap(find.byTooltip('Stop'));
      await settle(tester);
      expect(button('Yes'), findsOneWidget);
      await write(tester, 'Yes');
      expect(sent(), containsPair('after', 'a1'));
    });
  });

  group('A change', () {
    Finder mark() => find.byIcon(Icons.check_circle_rounded);

    check('has a check mark, and the model’s “Done!” has none', (tester) async {
      await write(tester, 'Request Sprite Fright');
      talks.last.text('Done!');
      talks.last.end('a1');
      await settle(tester);
      expect(says('Done!'), findsOneWidget);
      expect(mark(), findsNothing, reason: 'nothing was changed');

      await write(tester, 'Yes');
      talks.last.done('Requested “Sprite Fright” (2021).');
      talks.last.text('There you go.');
      talks.last.end('a2');
      await settle(tester);
      expect(mark(), findsOneWidget);
      expect(says('Requested “Sprite Fright” (2021).'), findsOneWidget);
      expect(says('There you go.'), findsOneWidget);
    });

    check('is in the history, whatever the model said', (tester) async {
      await write(tester, 'Yes');
      talks.last
        ..text('Sorry, that didn’t work.')
        ..done('Requested “Charge” (2022).')
        ..end('a1');
      await settle(tester);
      await write(tester, 'Thanks');
      expect(
        talks.last.body['said'].last['text'],
        'Sorry, that didn’t work.\n\nRequested “Charge” (2022).',
      );
    });

    check('comes once for each, and stays', (tester) async {
      await write(tester, 'Yes, both');
      talks.last.done('Requested “Sprite Fright” (2021).');
      talks.last.done('Requested “Charge” (2022).');
      talks.last.end('a1');
      await settle(tester);
      expect(mark(), findsNWidgets(2));
      final kept = ChatStore.all(ChatStore.owner).single;
      expect(kept.turns.single.changes, hasLength(2));
    });

    check('after a tap isn’t said twice', (tester) async {
      await write(tester, 'Request Sprite Fright');
      talks.last.asks('q1', 'Ready to request it. Shall I?');
      talks.last.end('a1');
      await settle(tester);
      await tester.tap(button('Yes'));
      await settle(tester);
      talks.last.done('Requested “Sprite Fright”.');
      talks.last.text('Requested “Sprite Fright”.');
      talks.last.end('a2');
      await settle(tester);
      expect(mark(), findsOneWidget);
      expect(says('Requested “Sprite Fright”.'), findsOneWidget);
      // The server reads it in the next message all the same.
      expect(state(tester).current.said().last['text'],
          'Requested “Sprite Fright”.');
    });

    check('is never asked for a second time', (tester) async {
      // The app saw no yes in it, and the server did.
      await write(tester, 'Mach das');
      talks.last.done('Requested “Sprite Fright”.');
      await settle(tester);
      talks.last.breakOff();
      await settle(tester);
      expect(button('Try Again'), findsNothing);
      expect(button('Ask If It Went Through'), findsOneWidget);
    });
  });

  group('An older server holds the lines back', () {
    check('and the answer is there all the same, only later', (tester) async {
      await write(tester, 'Hello');
      // Nothing for more than a minute, and then all of it.
      await settle(tester, const Duration(seconds: 70));
      expect(find.byTooltip('Stop'), findsOneWidget);
      talks.last.text('Good evening');
      await settle(tester, const Duration(seconds: 60));
      expect(find.byTooltip('Stop'), findsOneWidget);
      talks.last.text(', Maya.');
      talks.last.end('a1');
      await settle(tester);
      expect(says('Good evening, Maya.'), findsOneWidget);
      expect(says('broke off'), findsNothing);
    });
  });

  group('An answer that broke off', () {
    check('says so, and the same can be asked again', (tester) async {
      await write(tester, 'Hello');
      talks.last.end('a1');
      await settle(tester);
      await write(tester, 'Is The Example here?');
      talks.last
        ..text('Yes, The Ex')
        ..breakOff();
      await settle(tester);
      expect(says('The answer broke off here.'), findsOneWidget);

      await tester.tap(button('Try Again'));
      await settle(tester);
      expect(talks, hasLength(3));
      // The same, but it can't be a yes to anything from before.
      expect(talks[1].body['after'], 'a1');
      expect(talks.last.body, {...talks[1].body}..remove('after'));
      expect(says('Is The Example here?'), findsOneWidget);
      expect(says('broke off'), findsNothing);
      talks.last.end('a2');
    });

    check('after a yes: the yes isn’t sent a second time', (tester) async {
      await twoQuestions(tester);
      await write(tester, 'Yes, both');
      talks.last.breakOff();
      await settle(tester);
      expect(says('it may have gone through'), findsOneWidget);
      expect(button('Try Again'), findsNothing);

      await tester.tap(button('Ask If It Went Through'));
      await settle(tester);
      expect(talks.last.body['message'], 'Did that go through?');
      expect(
        talks.where((one) => one.body['message'] == 'Yes, both'),
        hasLength(1),
      );
      talks.last.end('a3');
    });

    check('after a tap: the tap isn’t sent a second time', (tester) async {
      await twoQuestions(tester);
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      talks.last.breakOff();
      await settle(tester);
      expect(button('Try Again'), findsNothing);
      expect(inQuestion('The Example', 'Yes'), findsNothing);
      await tester.tap(button('Ask If It Went Through'));
      await settle(tester);
      expect(talks.where((one) => one.body['tap'] != null), hasLength(1));
      talks.last.end('a3');
    });

    check('is one that says nothing for 35 seconds', (tester) async {
      await write(tester, 'Hello');
      talks.last.line({'event': 'wait'});
      await settle(tester, const Duration(seconds: 30));
      talks.last.line({'event': 'wait'});
      await settle(tester, const Duration(seconds: 30));
      expect(find.byTooltip('Stop'), findsOneWidget);
      await settle(tester, const Duration(seconds: 6));
      expect(says('broke off before an answer came'), findsOneWidget);
      expect(find.byTooltip('Stop'), findsNothing);
    });

    check('is one that the app was closed in', (tester) async {
      await write(tester, 'Hello');
      talks.last.text('Once upon');
      await settle(tester);
      // What is on the phone is from the moment it was sent.
      final kept = ChatStore.all(ChatStore.owner).single;
      expect(kept.turns.single.you, 'Hello');
      expect(kept.turns.single.running, isFalse);
      expect(kept.turns.single.state.name, 'broke');
      talks.last.end('a1');
    });
  });

  group('A message that never reached the server', () {
    check('takes nothing away, and can be sent again', (tester) async {
      await twoQuestions(tester);
      server.answer = (_) => throw const SocketException('Connection refused');
      await write(tester, 'Yes, both');
      expect(says('This didn’t reach your server.'), findsOneWidget);
      expect(button('Yes'), findsNWidgets(2));

      server.answer = talking;
      await tester.tap(button('Try Again'));
      await settle(tester);
      expect(talks.last.body['message'], 'Yes, both');
      expect(talks.last.body['after'], 'a1');
      talks.last.end('a2');
    });

    check('isn’t part of what was said', (tester) async {
      server.answer = (_) => throw const SocketException('Connection refused');
      await write(tester, 'Never heard');
      server.answer = talking;
      await write(tester, 'Hello');
      expect(talks.last.body['said'], isEmpty);
      talks.last.end('a1');
    });

    check('can be a tap', (tester) async {
      await twoQuestions(tester);
      server.answer = (_) => throw const SocketException('Connection refused');
      await tester.tap(inQuestion('The Example', 'Yes'));
      await settle(tester);
      expect(inQuestion('The Example', 'Yes'), findsOneWidget);

      server.answer = talking;
      await tester.tap(button('Try Again'));
      await settle(tester);
      expect(talks.last.body['tap'], {'question': 'yes-1', 'yes': true});
      talks.last.end('a2');
    });

    check('is none that got lost on the way back', (tester) async {
      await twoQuestions(tester);
      server.answer = (_) =>
          throw const SocketException('Connection reset by peer');
      await write(tester, 'Yes');
      expect(button('Try Again'), findsNothing);
      expect(button('Ask If It Went Through'), findsOneWidget);
      expect(button('Yes'), findsNothing);
    });

    check('can be too long, and then it stays where it is', (tester) async {
      await tester.enterText(find.byType(TextField).first, 'a' * 2001);
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await settle(tester);
      expect(talks, isEmpty);
      expect(says('2000 characters are the most'), findsOneWidget);
      expect(says('a' * 2001), findsOneWidget);
    });
  });

  group('A server without a conversation', () {
    for (final (name, answer, words) in [
      (
        'an older gateway',
        refusal(null, 'not found', 404),
        'This needs a newer Tailarr on your server.',
      ),
      (
        'an older server',
        refusal(null, 'unknown request'),
        'This needs a newer Tailarr on your server.',
      ),
      (
        'no key yet',
        refusal('not_set_up', 'The conversation isn’t set up here yet.'),
        'The conversation isn’t set up here yet.',
      ),
    ]) {
      testWidgets('$name: today’s assistant, and one sentence', (tester) async {
        server.answer = (_) => answer;
        await start(tester);
        expect(find.byType(AssistantView), findsOneWidget);
        expect(says(words), findsOneWidget);

        // The server was updated while the app was away.
        server.answer = talking;
        await awayAndBack(tester);
        expect(find.byType(AssistantView), findsNothing);
        await write(tester, 'Hello');
        expect(talks, hasLength(1));
        talks.last.end('a1');
        await leave(tester);
      });
    }

    testWidgets('a person without AI reads why', (tester) async {
      server.answer = (_) => refusal('not_allowed', 'AI isn’t on for you.');
      await start(tester);
      expect(says('AI isn’t on for you.'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('after a change of profile: as soon as the tunnel is its own',
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
        (tester) async {
      runsAs = 'home-1';
      await start(tester);
      expect(find.byType(AssistantView), findsNothing);
      server.calls.clear();
      server.answer = (_) => refusal(null, 'not found', 404);
      final cabin = LunaBox.profiles.read('Cabin')!..tailscaleEnabled = true;
      await tester.runAsync(cabin.save);
      LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      state(tester).reset();
      await settle(tester, const Duration(seconds: 5));
      // ⚠️ Until then the server of the profile before would answer.
      expect(server.calls, isEmpty);

      runsAs = 'cabin-1';
      await settle(tester, const Duration(seconds: 3));
      expect(server.calls, hasLength(1));
      expect(find.byType(AssistantView), findsOneWidget);
      await settle(tester, const Duration(seconds: 10));
      expect(server.calls, hasLength(1));
      await leave(tester);
    });

    check('in the middle of one: a sentence, and a way on', (tester) async {
      await write(tester, 'Hello');
      talks.last.end('a1');
      await settle(tester);
      server.answer = (_) => refusal('not_set_up', 'It isn’t set up.');
      await write(tester, 'Are you there?');
      expect(says('It isn’t set up.'), findsOneWidget);
      expect(says('Are you there?'), findsOneWidget);
      expect(button('Open the Voice Assistant'), findsOneWidget);
    });

    check('that only doesn’t answer: nothing is taken away', (tester) async {
      server.answer = (_) => refusal(null, 'controller unreachable', 502);
      await write(tester, 'Hello');
      expect(find.byType(AssistantView), findsNothing);
      expect(button('Try Again'), findsOneWidget);
      expect(says('controller unreachable'), findsNothing);
    });
  });

  group('Who reads it', () {
    check('stands there before the first message, and only then',
        (tester) async {
      expect(says('What you write here goes to OpenAI'), findsOneWidget);
      await write(tester, 'Hello');
      talks.last.end('a1');
      await settle(tester);
      state(tester).startNew();
      await settle(tester);
      expect(says('goes to OpenAI'), findsNothing);
    });

    check('no backup and no log', (tester) async {
      await write(tester, 'Something private');
      talks.last
        ..text('An answer to it')
        ..breakOff();
      await settle(tester);
      expect(LunaConfig().export(), isNot(contains('omething private')));
      final log = LunaBox.logs.data.map((one) => json.encode(one.toJson()));
      expect(log.join(), isNot(contains('omething private')));
    });

    check('no other profile', (tester) async {
      await write(tester, 'Something for Home');
      talks.last.end('a1');
      await settle(tester);
      LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      state(tester).reset();
      await settle(tester);
      expect(says('Something for Home'), findsNothing);
      expect(state(tester).earlier, isEmpty);
      LunaSeaDatabase.ENABLED_PROFILE.update('Home');
      state(tester).reset();
      await settle(tester);
      expect(says('Something for Home'), findsOneWidget);
    });
  });

  group('The conversations', () {
    Future<void> three(WidgetTester tester) async {
      for (final text in ['First', 'Second', 'Third']) {
        state(tester).startNew();
        await settle(tester);
        await write(tester, text);
        talks.last.end('a');
        await settle(tester, const Duration(seconds: 1));
      }
      await tester.tap(find.byIcon(Icons.history_rounded));
      await settle(tester, const Duration(seconds: 1));
    }

    check('are on a page, the newest first', (tester) async {
      await three(tester);
      final titles = tester
          .widgetList<LunaBlock>(find.byType(LunaBlock))
          .map((one) => one.title);
      expect(titles, ['Third', 'Second', 'First']);

      await tester.tap(says('First'));
      await settle(tester, const Duration(seconds: 1));
      await write(tester, 'Once more');
      expect(talks.last.body['said'], [
        {'who': 'you', 'text': 'First'},
      ]);
      talks.last.end('a');
    });

    check('can be deleted one by one', (tester) async {
      await three(tester);
      await tester.tap(find.byIcon(Icons.delete_rounded).at(1));
      await settle(tester, const Duration(seconds: 1));
      await tester.tap(find.text('Delete'));
      await settle(tester, const Duration(seconds: 1));
      expect(
        [for (final one in state(tester).earlier) one.title],
        ['Third', 'First'],
      );
      expect(
        LunaBox.chats.data.join(),
        isNot(contains('Second')),
      );
    });

    check('can be deleted all at once, of this profile', (tester) async {
      await three(tester);
      LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      state(tester)
        ..reset()
        ..say('In the cabin');
      await settle(tester);
      talks.last.end('a');
      await settle(tester);
      LunaSeaDatabase.ENABLED_PROFILE.update('Home');
      state(tester).reset();
      await settle(tester);

      await tester.tap(button('Delete All'));
      await settle(tester, const Duration(seconds: 1));
      await tester.tap(find.text('Delete'));
      await settle(tester, const Duration(seconds: 1));
      expect(state(tester).earlier, isEmpty);
      expect(state(tester).current.turns, isEmpty);
      final left = LunaBox.chats.data.join();
      expect(left, isNot(contains('Third')));
      expect(left, contains('In the cabin'));
    });

    check('one that is deleted while it answers stays deleted',
        (tester) async {
      await write(tester, 'Something private');
      await state(tester).delete(state(tester).current);
      talks.last
        ..text('An answer')
        ..end('a1');
      await settle(tester);
      expect(LunaBox.chats.data.join(), isNot(contains('omething private')));
    });

    /// While [act] runs, no conversation may count as one of a gone profile: a
    /// person could be looking at the button that deletes those.
    Future<void> neverLost(
      WidgetTester tester,
      Future<void> Function() act,
    ) async {
      final home = LunaBox.profiles.read('Home')!..tailscaleIdentity = '';
      await tester.runAsync(home.save);
      state(tester).reset();
      for (final text in ['First', 'Second']) {
        state(tester).startNew();
        await write(tester, text);
        talks.last.end('a1');
        await settle(tester);
      }
      await tester.runAsync(() async {
        var done = false;
        final counts = <int>{};
        final end = act().whenComplete(() => done = true);
        while (!done) {
          for (var i = 0; i < 20; i++) {
            counts.add(ChatStore.lost.length);
            await Future<void>.value();
          }
          await Future<void>.delayed(Duration.zero);
        }
        await end;
        expect(counts, {0});
      });
      await settle(tester);
      expect(state(tester).earlier, hasLength(2));
    }

    check('are never lost while the profile gets its identity', (tester) async {
      await neverLost(tester, () => LunaProfileTools.giveIdentity('Home'));
    });

    check('are never lost while the server renames the profile',
        (tester) async {
      final home = LunaBox.profiles.read('Home')!..serverOwned = true;
      await tester.runAsync(home.save);
      theAppHasAFolder();
      await neverLost(tester, () async {
        expect(
          await LunaProfileTools().renameServerOwnedProfile(
            LunaProfile.current,
            'The House',
          ),
          'The House',
        );
      });
    });

    /// A profile as an older version left it: joined, but without a name from the
    /// server and without an identity of its own. And one conversation.
    Future<void> fromAnOlderVersion(
      WidgetTester tester, {
      bool joined = true,
    }) async {
      const name = LunaProfile.DEFAULT_PROFILE;
      await tester.runAsync(() async {
        await LunaBox.profiles.clear();
        await LunaBox.profiles.update(
          name,
          serverProfile()..tailscaleEnabled = joined,
        );
      });
      LunaSeaDatabase.ENABLED_PROFILE.update(name);
      state(tester).reset();
      await write(tester, 'From before');
      talks.last.end('a1');
      await settle(tester);
    }

    void stillThere(WidgetTester tester) {
      state(tester).reset();
      expect(ChatStore.lost, isEmpty);
      expect(state(tester).earlier.single.title, 'From before');
    }

    check('stay when the app starts without any profile', (tester) async {
      await write(tester, 'From before');
      talks.last.end('a1');
      await settle(tester);
      await tester.runAsync(() async {
        await LunaBox.profiles.clear();
        await LunaDatabase().open();
      });
      expect(LunaProfile.list, [LunaProfile.DEFAULT_PROFILE]);
      expect(ChatStore.lost, hasLength(1));
      // "Clear Configuration" still takes everything.
      await tester.runAsync(LunaDatabase().bootstrap);
      expect(ChatStore.lost, isEmpty);
    });

    check('stay with a profile that gets its name at the start',
        (tester) async {
      await fromAnOlderVersion(tester);
      await tester.runAsync(LunaDatabase().migrateLegacyServerProfiles);
      expect(LunaProfile.list, ['Tailarr']);
      stillThere(tester);
    });

    check('stay with a profile that gets its identity at the start',
        (tester) async {
      await fromAnOlderVersion(tester, joined: false);
      LunaSeaDatabase.TAILSCALE_ENABLED.update(true);
      await tester.runAsync(LunaDatabase().migrateGlobalTailscaleToProfile);
      expect(LunaProfile.current.tailscaleIdentity, 'default');
      stillThere(tester);
    });

    check('stay after an old backup was restored', (tester) async {
      await fromAnOlderVersion(tester);
      final backup = LunaConfig().export();
      await tester.runAsync(
        () => LunaConfig().import(tester.element(find.byType(ChatHome)), backup),
      );
      expect(LunaProfile.list, ['Tailarr']);
      await settle(tester);
      stillThere(tester);
    });

    check('stay with a profile that gets its identity later', (tester) async {
      final home = LunaBox.profiles.read('Home')!..tailscaleIdentity = '';
      await tester.runAsync(home.save);
      state(tester).reset();
      await write(tester, 'From before');
      talks.last.end('a1');
      await settle(tester);

      await tester.runAsync(() => LunaProfileTools.giveIdentity('Home'));
      expect(home.tailscaleIdentity, isNotEmpty);
      await settle(tester);
      expect(state(tester).earlier.single.title, 'From before');
      // And it goes on there.
      await write(tester, 'And now');
      talks.last.end('a2');
      await settle(tester);
      expect(state(tester).earlier.single.turns, hasLength(2));
    });

    group('of a profile that is gone', () {
      /// As after a backup of another phone: the profiles are others.
      Future<void> gone(WidgetTester tester) async {
        await write(tester, 'In the old house');
        talks.last.end('a1');
        await settle(tester);
        LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
        await tester.runAsync(() => LunaBox.profiles.delete('Home'));
        state(tester).reset();
        await settle(tester);
      }

      Future<void> list(WidgetTester tester) async {
        await tester.tap(find.byIcon(Icons.history_rounded));
        await settle(tester, const Duration(seconds: 1));
      }

      check('can be deleted, but not read', (tester) async {
        await gone(tester);
        await list(tester);
        expect(says('In the old house'), findsNothing);
        expect(says('1 conversation of a profile that is gone'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.delete_rounded).first);
        await settle(tester, const Duration(seconds: 1));
        await tester.tap(find.text('Delete'));
        await settle(tester, const Duration(seconds: 1));
        expect(LunaBox.chats.data.join(), isNot(contains('old house')));
        expect(says('No Conversations Yet'), findsOneWidget);
      });

      /// A third profile with a conversation, and back in the cabin.
      Future<void> boat(WidgetTester tester) async {
        await tester.runAsync(
          () => LunaBox.profiles.update(
            'Boat',
            serverProfile()..tailscaleIdentity = 'boat-1',
          ),
        );
        LunaSeaDatabase.ENABLED_PROFILE.update('Boat');
        state(tester).reset();
        await write(tester, 'On the boat');
        talks.last.end('a1');
        await settle(tester);
        LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
        state(tester).reset();
      }

      check('stay when another profile is deleted', (tester) async {
        await gone(tester);
        await boat(tester);
        theAppHasAFolder();
        await tester.runAsync(
          () => LunaProfileTools().remove('Boat', showSnackbar: false),
        );
        await settle(tester);
        final left = LunaBox.chats.data.join();
        expect(left, isNot(contains('On the boat')));
        expect(left, contains('In the old house'));
        await list(tester);
        expect(says('1 conversation of a profile that is gone'), findsOneWidget);
      });

      for (final which in ['From Before', 'Delete All']) {
        check('only what the question was about goes: $which', (tester) async {
          await gone(tester);
          await boat(tester);
          await write(tester, 'In the cabin');
          talks.last.end('a1');
          await settle(tester);
          await list(tester);
          await tester.tap(
            which == 'Delete All'
                ? button(which)
                : find.descendant(
                    of: find.ancestor(
                      of: find.text(which),
                      matching: find.byType(LunaBlock),
                    ),
                    matching: find.byIcon(Icons.delete_rounded),
                  ),
          );
          await settle(tester, const Duration(seconds: 1));
          // Meanwhile one profile is back, and another one is gone.
          await tester.runAsync(() async {
            await LunaBox.profiles.update(
              'Home',
              serverProfile()..tailscaleIdentity = 'home-1',
            );
            await LunaBox.profiles.delete('Boat');
          });
          await tester.tap(find.text('Delete'));
          await settle(tester, const Duration(seconds: 1));
          final left = LunaBox.chats.data.join();
          expect(left, contains('In the old house'));
          expect(left, contains('On the boat'));
          expect(
            left,
            which == 'Delete All'
                ? isNot(contains('In the cabin'))
                : contains('In the cabin'),
          );
        });
      }

      check('go with all others, and only they', (tester) async {
        await gone(tester);
        await boat(tester);
        await write(tester, 'In the cabin');
        talks.last.end('a1');
        await settle(tester);
        await list(tester);
        await tester.tap(button('Delete All'));
        await settle(tester, const Duration(seconds: 1));
        await tester.tap(find.text('Delete'));
        await settle(tester, const Duration(seconds: 1));
        final left = LunaBox.chats.data.join();
        expect(left, isNot(contains('In the cabin')));
        expect(left, isNot(contains('old house')));
        expect(left, contains('On the boat'));
      });
    });

    check('go with their profile', (tester) async {
      await write(tester, 'Something for Home');
      talks.last.end('a1');
      await settle(tester);
      LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      state(tester).reset();
      theAppHasAFolder();
      await tester.runAsync(
        () => LunaProfileTools().remove('Home', showSnackbar: false),
      );
      await settle(tester);
      expect(LunaBox.profiles.contains('Home'), isFalse);
      expect(LunaBox.chats.data.join(), isNot(contains('omething for Home')));
    });
  });

  /// One message and its answer, in real time.
  Future<void> talk(
    ChatState state,
    String message,
    void Function(Talk) answer,
  ) async {
    Future<void> until(bool Function() there) async {
      for (var i = 0; i < 400 && !there(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(there(), isTrue, reason: 'it never came: $message');
    }

    final before = talks.length;
    unawaited(state.say(message));
    await until(() => talks.length > before);
    answer(talks.last);
    await until(() => !state.busy);
  }

  test('keep their profile when its name changes', () async {
    // Without an identity only the name tells whose they are.
    await LunaBox.profiles.update('Old', LunaProfile());
    await LunaBox.profiles.update('New', LunaProfile());
    LunaSeaDatabase.ENABLED_PROFILE.update('Old');
    final state = ChatState();
    addTearDown(state.dispose);
    await talk(state, 'Hello', (one) => one.end('a1'));
    await ChatStore.move(ChatStore.ownerOf('Old'), ChatStore.ownerOf('New'));
    LunaSeaDatabase.ENABLED_PROFILE.update('New');
    state.reset();
    expect(state.current.title, 'Hello');
    expect(ChatStore.all(ChatStore.ownerOf('Old')), isEmpty);
  });

  test('no more goes along than the server reads', () async {
    final state = ChatState();
    addTearDown(state.dispose);
    for (var i = 0; i < 30; i++) {
      await talk(
        state,
        'Message $i',
        (one) => one
          ..text(i == 29 ? 'x' * 20000 : 'Answer $i')
          ..end('a$i'),
      );
    }
    final said = state.current.said();
    expect(said, hasLength(40));
    expect(said.last['text'], 'x' * 20000);
    await talk(
      state,
      'y' * 2000,
      (one) => one
        ..text('z' * 3000)
        ..end('b'),
    );
    expect(
      state.current.said().map((one) => one['text']![0]),
      ['y', 'z'],
    );
  });

  group('“Simple phone app”', () {
    Future<void> switchOn(WidgetTester tester) async {
      final profile = LunaProfile.current
        ..serverOwned = true
        ..uiBasic = true;
      await tester.runAsync(profile.save);
      await settle(tester);
    }

    check('shows only the conversation, and the way out', (tester) async {
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      await switchOn(tester);
      expect(find.byIcon(Icons.menu_rounded), findsNothing);
      // Nor by pulling it in from the side.
      await tester.dragFrom(const Offset(2, 300), const Offset(400, 0));
      await settle(tester, const Duration(seconds: 1));
      expect(find.byType(LunaDrawer), findsNothing);

      await write(tester, 'Hello');
      talks.last
        ..text('Good evening.')
        ..end('a1');
      await settle(tester);
      expect(says('Good evening.'), findsOneWidget);
      expect(find.byIcon(Icons.history_rounded), findsOneWidget);

      await tester.tap(find.byTooltip('More'));
      await settle(tester, const Duration(seconds: 1));
      await tester.tap(find.text('Leave Server'));
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('Leave'), findsOneWidget);
      // Nothing happens without that.
      LunaRouter.router.pop();
      await settle(tester, const Duration(seconds: 1));
      expect(LunaProfile.current.serverOwned, isTrue);
    });

    check('says before leaving that the conversations go, if there are any',
        (tester) async {
      Future<void> ask() async {
        await tester.tap(find.byTooltip('More'));
        await settle(tester, const Duration(seconds: 1));
        await tester.tap(find.text('Leave Server'));
        await settle(tester, const Duration(seconds: 1));
        expect(says('You can rejoin later'), findsOneWidget);
      }

      // Only another profile has one.
      LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      state(tester).reset();
      await write(tester, 'In the cabin');
      talks.last.end('a1');
      await settle(tester);
      LunaSeaDatabase.ENABLED_PROFILE.update('Home');
      state(tester).reset();
      await switchOn(tester);
      const sentence = 'Your conversations with it will be deleted from this '
          'phone.';
      await ask();
      expect(says(sentence), findsNothing);
      LunaRouter.router.pop();
      await settle(tester, const Duration(seconds: 1));

      await write(tester, 'Hello');
      talks.last.end('a1');
      await settle(tester);
      await ask();
      expect(says(sentence), findsOneWidget);
    });

    check('locks nobody in whose profile isn’t the server’s', (tester) async {
      final profile = LunaProfile.current
        ..serverOwned = false
        ..uiBasic = true;
      await tester.runAsync(profile.save);
      await settle(tester);
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
    });

    check('leaves everything as it is without a conversation', (tester) async {
      server.answer = (_) => Answer.json({'ok': false}, 404);
      await tester.runAsync(state(tester).look);
      await switchOn(tester);
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      expect(find.byTooltip('More'), findsNothing);
    });
  });

  group('In the demo house', () {
    setUp(() async {
      await LunaBox.profiles.update(DemoMode.profileName, DemoMode.build());
      LunaSeaDatabase.ENABLED_PROFILE.update(DemoMode.profileName);
    });

    check('Tailarr answers, asks and does', (tester) async {
      await tester.tap(button('Can we get Sprite Fright?'));
      await settle(tester, const Duration(seconds: 5));
      expect(says('Sprite Fright (2021) isn’t here yet.'), findsOneWidget);
      expect(find.byType(ChatPoster), findsOneWidget);

      await write(tester, 'Yes please');
      await settle(tester, const Duration(seconds: 5));
      expect(says('Requested “Sprite Fright” (2021).'), findsNothing);
      await tester.tap(button('Yes'));
      await settle(tester, const Duration(seconds: 5));
      expect(says('Requested “Sprite Fright” (2021).'), findsOneWidget);
      expect(server.calls, isEmpty, reason: 'the demo went to the network');

      theAppHasAFolder();
      await tester.runAsync(() async {
        await LunaProfileTools().leaveDemo();
        // What it has only begun by then.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settle(tester);
      expect(DemoMode.active, isFalse);
      expect(LunaBox.chats.data.join(), isNot(contains('Sprite Fright')));
    });

    check('the posters come with the app', (tester) async {
      await tester.tap(button('What can we watch tonight?'));
      await settle(tester, const Duration(seconds: 6));
      final pictures = tester
          .widgetList<FadeInImage>(find.byType(FadeInImage))
          .map((one) => one.image);
      expect(pictures, hasLength(3));
      for (final one in pictures) {
        final file = (one as AssetImage).assetName;
        expect(File(file).existsSync(), isTrue, reason: file);
      }
    });
  });
}
