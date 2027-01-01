// The cards that show something: a download, a title, a list and so on. What
// matters most: a tap goes out once, with exactly what the person saw and chose,
// and a card never looks true when it may not be.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/core/store.dart';
import 'package:lunasea/modules/chat/widgets/info.dart';
import 'package:lunasea/modules/chat/widgets/turn.dart';
import 'package:lunasea/system/demo/demo.dart';
import 'package:lunasea/system/demo/demo_cards.dart';
import 'package:lunasea/system/demo/demo_chat.dart';

import 'support/chat_house.dart';

const look = {
  'tool': 'get_download_status',
  'args': <String, dynamic>{},
  'id': 'info-1',
};

Map<String, dynamic> card([Map<String, dynamic> more = const {}]) => {
      'id': 'info-1',
      'kind': 'download',
      'icon': 'movie',
      'title': 'Charge',
      'at': DateTime(2027, 1, 1, 20, 42).millisecondsSinceEpoch ~/ 1000,
      ...more,
    };

Map<String, dynamic> tapOf(String id, {bool yes = true}) =>
    {'question': id, 'yes': yes};

final pale = find.byWidgetPredicate(
  (one) => one is AnimatedOpacity && one.opacity == 0.4,
);
Finder press(String text) => find.byWidgetPredicate(
      (one) => one is ChatInfoPress && one.text == text,
    );
bool isOff(WidgetTester tester, String text) =>
    tester.widget<ChatInfoPress>(press(text)).onTap == null;

Iterable<Talk> sent(String what) =>
    talks.where((one) => one.body.containsKey(what));

Conversation kept() => ChatStore.all(ChatStore.owner).single;

/// An answer with a card, up to its end.
Future<void> shows(WidgetTester tester, Map<String, dynamic> info) async {
  await write(tester, 'How is it going?');
  talks.last
    ..text('Well.')
    ..line({'event': 'info', 'info': info})
    ..end('a1');
  await settle(tester);
}

Future<void> again(WidgetTester tester, Map<String, dynamic> info) async {
  talks.last
    ..line({'event': 'info', 'info': info})
    ..end('x');
  await settle(tester);
}

Future<void> tapOn(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pump();
  await tester.tap(what);
  await settle(tester);
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  setUpHouse();

  group('Each kind is drawn', () {
    final questions = {
      'download': 'how is the download of charge going?',
      'requests': 'how are my requests doing?',
      'series': 'do we have all of harbor lights?',
      'title': 'what\'s sintel about?',
      'which': 'the one with the bunny',
      'person': 'anything with mara holt?',
      'dates': 'what\'s coming this week?',
      'message': 'tell me when charge is here',
      'copy': 'why did sintel change?',
      'downloads': 'what\'s downloading?',
      'waiting': 'is anyone waiting for me?',
      'storage': 'how full are we?',
      'health': 'is everything okay?',
    };
    for (final MapEntry(key: kind, value: question) in questions.entries) {
      testWidgets('$kind, at each width and size of letters', (tester) async {
        for (final wide in [320.0, 390.0]) {
          for (final large in [1.0, 2.0]) {
            tester.view.physicalSize = Size(wide, 3000);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);
            final info = ChatInfo.fromJson(DemoCards().answer(question)!.info)!;
            expect(info.kind, kind);
            final turn = ChatTurn.message('', risky: false)
              ..info = ChatInfoCard(info, checked: DateTime.now())
              ..end(whole: true);
            final chat = ChatState()..current.turns.add(turn);
            await tester.pumpWidget(
              ChangeNotifierProvider.value(
                value: chat,
                child: MaterialApp(
                  home: MediaQuery(
                    data: MediaQueryData(
                      size: Size(wide, 3000),
                      textScaler: TextScaler.linear(large),
                    ),
                    child: Scaffold(
                      body: SingleChildScrollView(child: ChatInfoView(turn)),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(seconds: 1));
            expect(tester.takeException(), isNull, reason: '$wide, $large');
            for (final text in [
              info.title,
              ?info.state?.text,
              ?info.words,
              ...info.chips,
              for (final one in info.rows) ...[one.title, ?one.sub, ?one.value],
              for (final one in info.parts) ...[one.name, ?one.text],
              for (final one in info.buttons) one.text,
            ]) {
              expect(says(text), findsWidgets, reason: text);
            }
            for (final one in tester.widgetList(find.byType(ChatInfoPress))) {
              expect(
                tester.getSize(find.byWidget(one)).height,
                greaterThanOrEqualTo(44),
              );
            }
            await tester.pumpWidget(const SizedBox());
            chat.dispose();
          }
        }
      });
    }
  });

  group('What the server sends', () {
    check('is drawn without the posters', (tester) async {
      await write(tester, 'How is it going?');
      talks.last
        ..line({'event': 'info', 'info': card()})
        ..line({
          'event': 'cards',
          'cards': [
            {'title': 'Charge', 'year': 2022},
          ],
        })
        ..end('a1');
      await settle(tester);
      expect(find.byType(ChatInfoView), findsOneWidget);
      expect(find.byType(ChatPoster), findsNothing);
      expect(pale, findsNothing, reason: 'it can’t be asked for again');
    });

    check('without a card is as before', (tester) async {
      await write(tester, 'How is it going?');
      talks.last
        ..line({
          'event': 'cards',
          'cards': [
            {'title': 'Charge', 'year': 2022},
          ],
        })
        ..end('a1');
      await settle(tester);
      expect(find.byType(ChatInfoView), findsNothing);
      expect(find.byType(ChatPoster), findsOneWidget);
      expect(kept().turns.single.toJson().containsKey('info'), isFalse);
    });

    test('never throws', () {
      const junk = [null, 7, -1, 'x', true, [], {}, [null, 3, 'x', {}, []]];
      const fields = [
        'id', 'kind', 'icon', 'at', 'sub', 'poster', 'state', 'percent', //
        'words', 'chips', 'facts', 'rows', 'parts', 'buttons', 'look', 'every',
      ];
      for (final one in junk) {
        expect(ChatInfo.fromJson(one), isNull);
        for (final field in fields) {
          final info = ChatInfo.fromJson(card({field: one}))!;
          expect(ChatInfo.fromJson(info.toJson())!.title, 'Charge');
        }
        for (final field in ['sub', 'percent', 'tone', 'value', 'buttons']) {
          ChatInfo.fromJson(card({
            'rows': [
              {'title': 'A', field: one},
            ],
          }));
        }
        for (final field in ['tap', 'again', 'ask', 'reason', 'options']) {
          ChatInfo.fromJson(card({
            'buttons': [
              {'text': 'A', 'tap': tapOf('q'), field: one},
            ],
          }));
        }
        ChatInfo.fromJson(card({
          'parts': [
            {'name': 'A', 'share': one},
            {
              'name': 'A',
              'share': [
                [one, one],
              ],
            },
          ],
        }));
      }
    });

    test('is cut when it’s too long, and grey when it’s unknown', () {
      final info = ChatInfo.fromJson(card({
        'kind': 'weather',
        'percent': 250,
        'state': {'tone': 'sparkling', 'text': 'New'},
        'rows': List.filled(99, {'title': 'A'}),
        'parts': List.filled(99, {'name': 'A'}),
      }))!;
      expect(info.state!.tone, ChatTone.wait);
      expect(info.percent, 100);
      expect(info.rows, hasLength(30));
      expect(info.parts, hasLength(20));
      expect((info.toJson()['rows'] as List), hasLength(30));
    });
  });

  group('A button', () {
    check('with a message sends it as the person’s next one', (tester) async {
      await shows(
        tester,
        card({
          'rows': [
            {'title': 'Sintel', 'ask': 'Tell me about Sintel'},
          ],
          'buttons': [
            {'text': 'More like this', 'ask': 'What is like Charge?'},
          ],
        }),
      );
      await tapOn(tester, press('More like this'));
      expect(talks.last.body['message'], 'What is like Charge?');
      expect(isOff(tester, 'More like this'), isTrue);
      await tester.tap(says('Sintel').first);
      await settle(tester);
      expect(talks, hasLength(2), reason: 'an answer is still coming');
      talks.last.end('a2');
      await settle(tester);
      await tapOn(tester, find.text('Sintel'));
      expect(talks.last.body['message'], 'Tell me about Sintel');
      talks.last.end('a3');
    });

    check('is read out with what it does and whether it can', (tester) async {
      final reader = tester.ensureSemantics();
      await shows(
        tester,
        card({
          'rows': [
            {'title': 'Sintel', 'sub': '2010', 'value': 'Here', 'ask': 'Sintel?'},
          ],
          'buttons': [
            {'text': 'More like this', 'ask': 'What is like Charge?'},
          ],
        }),
      );
      for (final label in ['More like this', 'Sintel\n2010\nHere']) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(label)),
          isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
        );
      }
      reader.dispose();
    });

    check('can bring a question, and that changes nothing', (tester) async {
      final ask = {
        'tool': 'preview_request',
        'args': {'title': 'Charge'},
        'names': {},
      };
      await shows(
        tester,
        card({
          'buttons': [
            {'text': 'Ask for it', 'tone': 'main', 'again': ask},
          ],
        }),
      );
      for (final id in ['yes-1', 'yes-2']) {
        await tapOn(tester, press('Ask for it'));
        expect(talks.last.body, {'again': ask});
        talks.last
          ..line({
            'event': 'question',
            'id': id,
            'text': 'Request “Charge”?',
            'expires_in': 86400,
            'again': ask,
            'about': {'title': 'Charge', 'media_type': 'movie'},
            'buttons': [
              {'text': 'Yes', 'yes': true},
            ],
          })
          ..end('x');
        await settle(tester);
      }
      expect(kept().turns, hasLength(1));
      expect(kept().turns.single.questions.single.id, 'yes-2');
      expect(kept().turns.single.questions.single.about!.title, 'Charge');
      expect(
        find.descendant(
          of: find.byType(ChatQuestionView),
          matching: find.byType(ChatPicture),
        ),
        findsOneWidget,
      );
      await tapOn(tester, button('Yes'));
      expect(talks.last.body, {'tap': tapOf('yes-2')});
      talks.last.end('x');
    });

    Map<String, dynamic> two({
      String ids = '',
      bool first = true,
      Map<String, dynamic> more = const {},
    }) =>
        card({
          'kind': 'waiting',
          'title': 'They wait for you',
          'look': look,
          'rows': [
            for (final (i, one) in ['Sintel', 'Charge'].indexed)
              if (i == 1 || first)
                {
                  'title': one,
                  'sub': 'Robin',
                  'buttons': [
                    {'text': 'Approve $one', 'tap': tapOf('yes-$one$ids')},
                    {
                      'text': 'Not $one',
                      'tap': tapOf('no-$one$ids'),
                      'reason': ['No room', 'You can stream it'],
                    },
                  ],
                },
          ],
          ...more,
        });

    check('taps once, several at once, and shows what came of it',
        (tester) async {
      await shows(tester, two());
      await write(tester, 'Something slow');
      final slow = talks.last;
      // An older card that the person has just refreshed.
      await tapOn(tester, says('Tap to refresh'));
      await again(tester, two(ids: '-b'));
      await tester.ensureVisible(press('Approve Sintel'));
      await tester.pump();
      await tester.tap(press('Approve Sintel'));
      await tester.tap(press('Approve Sintel'));
      await tester.tap(press('Approve Charge'));
      await settle(tester);
      final taps = [...sent('tap')];
      expect(
        [for (final one in taps) one.body],
        [
          {'tap': tapOf('yes-Sintel-b')},
          {'tap': tapOf('yes-Charge-b')},
        ],
      );
      expect(says('Doing it'), findsNWidgets(2));
      taps.first
        ..done('Approved “Sintel”.')
        ..end('x');
      await settle(tester);
      expect(says('Approved “Sintel”.'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(press('Approve Sintel'), findsNothing);
      expect(
        sent('look'),
        hasLength(1),
        reason: 'it would end the question of the other tap',
      );
      taps.last
        ..line({'event': 'problem', 'why': 'fault', 'text': 'That failed.'})
        ..end('x', complete: false);
      await settle(tester);
      expect(says('That failed.'), findsOneWidget);
      expect(sent('look'), hasLength(2));
      await again(tester, two(ids: '-c', first: false));
      expect(says('Approved “Sintel”.'), findsOneWidget, reason: 'on the card');
      await tapOn(tester, press('Approve Charge'));
      expect(talks.last.body, {'tap': tapOf('yes-Charge-c')});
      talks.last.end('x');
      slow.end('a2');
      await settle(tester);
      expect(
        kept().said().map((one) => one['text']).join(),
        contains('They tapped Approve Sintel. Approved “Sintel”.'),
      );
    });

    check('takes a reason along, a given one or an own one', (tester) async {
      await shows(tester, two());
      await tapOn(tester, press('Not Sintel'));
      expect(sent('tap'), isEmpty);
      expect(says('What should they read?'), findsOneWidget);
      await tapOn(tester, press('Back'));
      await tapOn(tester, press('Not Sintel'));
      await tapOn(tester, press('No room'));
      expect(talks.last.body, {
        'tap': {...tapOf('no-Sintel'), 'reason': 'No room'},
      });
      talks.last
        ..done('Declined.')
        ..end('x');
      await settle(tester);
      await again(tester, two(ids: '-b', first: false));

      await tapOn(tester, press('Not Charge'));
      await tapOn(tester, press('Write your own'));
      expect(isOff(tester, 'Not Charge'), isTrue);
      final field = find.descendant(
        of: find.byType(ChatInfoView),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, ' ${'a' * 400} ');
      await tester.pump();
      await tapOn(tester, press('Not Charge'));
      final said = talks.last.body['tap'] as Map;
      expect(said['question'], 'no-Charge-b');
      expect(said['reason'], matches(r'^a{299,300}$'));
      talks.last.end('x');
    });

    check('takes the picked option along', (tester) async {
      await shows(
        tester,
        card({
          'buttons': [
            {
              'text': 'Approve',
              'tap': tapOf('yes-1'),
              'options': [
                {'text': 'HD', 'on': true},
                {'text': 'Ultra-HD'},
              ],
            },
          ],
        }),
      );
      expect(
        find.descendant(
          of: find.byWidgetPredicate(
            (one) => one is ChatInfoPress && one.text == 'HD',
          ),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      await tapOn(tester, press('Ultra-HD'));
      await tapOn(tester, press('Approve'));
      expect(talks.last.body, {
        'tap': {...tapOf('yes-1'), 'choice': 'Ultra-HD'},
      });
      talks.last.end('x');
    });

    check('is never sent twice when its answer broke off', (tester) async {
      await shows(
        tester,
        card({
          'buttons': [
            {'text': 'Approve', 'tap': tapOf('yes-1')},
          ],
        }),
      );
      await tapOn(tester, press('Approve'));
      final closed = ChatTurn.fromJson(
        json.decode(json.encode(kept().turns.single.toJson())),
      ).info!;
      expect(closed.made.single.text, contains('may have gone through'));
      expect(closed.isSpent(closed.info.buttons.single), isTrue);
      talks.last.breakOff();
      await settle(tester);
      expect(says('this may have gone through'), findsOneWidget);
      expect(press('Approve'), findsNothing);
    });

    check('works again when the server took nothing', (tester) async {
      await shows(
        tester,
        card({
          'buttons': [
            {'text': 'Approve', 'tap': tapOf('yes-1')},
          ],
        }),
      );
      server.answer = (_) => refusal('busy', 'Try again in a minute.');
      await tapOn(tester, press('Approve'));
      expect(says('Try again in a minute.'), findsOneWidget);
      expect(isOff(tester, 'Approve'), isFalse);
    });

    check('that is over makes the card pale', (tester) async {
      await shows(tester, two());
      await tapOn(tester, press('Approve Sintel'));
      talks.last
        ..line({'event': 'problem', 'why': 'over', 'text': 'Too old.'})
        ..end('x', complete: false);
      await settle(tester);
      expect(pale, findsOneWidget);
      expect(says('Too old.'), findsOneWidget);
      expect(sent('look'), isEmpty);
      await tapOn(tester, says('Tap to refresh'));
      await again(tester, two(ids: '-b'));
      expect(pale, findsNothing);
      await tapOn(tester, press('Approve Sintel'));
      expect(talks.last.body, {'tap': tapOf('yes-Sintel-b')});
      talks.last.end('x');
    });

    check('waits for a look on its way, and sends the new question',
        (tester) async {
      await shows(tester, two(more: {'every': 10}));
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      final asked = sent('look').single;
      await tapOn(tester, press('Approve Sintel'));
      expect(sent('tap'), isEmpty);
      asked
        ..line({'event': 'info', 'info': two(ids: '-b', more: {'every': 10})})
        ..end('x');
      await settle(tester);
      expect(talks.last.body, {'tap': tapOf('yes-Sintel-b')});
      talks.last.end('x');
    });

    check('doesn’t reach another person’s line', (tester) async {
      await shows(tester, two());
      await tapOn(tester, press('Not Sintel'));
      state(tester).current.turns.single.info!.info = ChatInfo.fromJson(
        two(ids: '-b', more: {
          'rows': [
            {
              'title': 'Sintel',
              'sub': 'Kim',
              'buttons': [
                {'text': 'Not Sintel', 'tap': tapOf('no-kim')},
              ],
            },
          ],
        }),
      )!;
      await tester.tap(press('No room'));
      await settle(tester);
      expect(sent('tap'), isEmpty);
    });
  });

  group('What is too much at once', () {
    check('of a list is behind a button', (tester) async {
      await shows(
        tester,
        card({
          'rows': [
            for (var i = 0; i < 30; i++) {'title': 'Line $i.'},
          ],
        }),
      );
      expect(says('Line 5.'), findsOneWidget);
      expect(says('Line 6.'), findsNothing);
      await tapOn(tester, press('Show all 30'));
      expect(says('Line 29.'), findsOneWidget);
      expect(press('Show all 30'), findsNothing);
    });

    check('of the options is, too, and what is picked goes along',
        (tester) async {
      await shows(
        tester,
        card({
          'rows': [
            {
              'title': 'Sintel',
              'buttons': [
                {
                  'text': 'Approve',
                  'tap': tapOf('yes-1'),
                  'options': [
                    for (var i = 0; i < 14; i++)
                      {'text': 'Quality $i', 'on': i == 3},
                  ],
                },
              ],
            },
          ],
        }),
      );
      expect(press('Quality 3'), findsOneWidget);
      expect(press('Quality 4'), findsNothing);
      await tapOn(tester, press('Other'));
      await tapOn(tester, press('Quality 12'));
      expect(press('Quality 3'), findsNothing);
      await tapOn(tester, press('Approve'));
      expect(talks.last.body['tap']['choice'], 'Quality 12');
      talks.last.end('x');
    });

    check('of a warning is, too', (tester) async {
      final long = 'This app takes calls from everywhere. ' * 5;
      await shows(
        tester,
        card({
          'rows': [
            {'title': 'Lidarr', 'sub': long},
          ],
        }),
      );
      final text = find.textContaining('This app takes calls');
      final short = tester.getSize(text).height;
      await tapOn(tester, says('Show more'));
      expect(tester.getSize(text).height, greaterThan(short));
      await tapOn(tester, says('Show less'));
      expect(tester.getSize(text).height, short);
    });
  });

  group('A card that can be asked for again', () {
    Map<String, dynamic> at(int percent, {Object? every = 10}) => card({
          'look': look,
          'every': every,
          'percent': percent,
          'state': {'tone': 'go', 'text': '$percent percent'},
        });

    /// How many came in [time], each answered at once.
    Future<int> looksIn(WidgetTester tester, Duration time) async {
      final before = sent('look').length;
      final answered = {...talks};
      for (var left = time.inSeconds; left > 0; left--) {
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        for (final one in [...talks]) {
          if (!answered.add(one) || !one.body.containsKey('look')) continue;
          one
            ..line({'event': 'info', 'info': at(62)})
            ..end('x');
        }
        await tester.pump();
      }
      await settle(tester);
      return sent('look').length - before;
    }

    check('goes on in its place, one look at a time', (tester) async {
      await shows(tester, at(62));
      await tester.pump(const Duration(seconds: 9));
      expect(sent('look'), isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      expect(talks.last.body, {'look': look});
      await tester.pump(const Duration(seconds: 25));
      expect(sent('look'), hasLength(1), reason: 'the first is still coming');
      await again(tester, at(65));
      expect(says('65 percent'), findsOneWidget);
      expect(says('62 percent'), findsNothing);
      expect(find.byType(ChatInfoView), findsOneWidget);
      expect(kept().turns.single.info!.info.percent, 65);
      expect(pale, findsNothing);
    });

    check('tells nobody when nothing changed', (tester) async {
      await shows(tester, at(62));
      final before = kept().changed;
      var told = 0;
      void count() => told++;
      state(tester).addListener(count);
      var saved = 0;
      final saves = LunaBox.chats.listenable();
      void save() => saved++;
      saves.addListener(save);
      expect(await looksIn(tester, const Duration(seconds: 35)), 3);
      saves.removeListener(save);
      state(tester).removeListener(count);
      expect((told, saved), (0, 0));
      expect(kept().changed, before);
    });

    check('keeps what is there without an answer', (tester) async {
      await shows(tester, at(62));
      await tester.pump(const Duration(seconds: 11));
      await settle(tester);
      talks.last.breakOff();
      await settle(tester);
      expect(says('62 percent'), findsOneWidget);
      expect(pale, findsNothing);
      expect(await looksIn(tester, const Duration(seconds: 25)), 2);
    });

    check('is asked for no more often than every 5 seconds', (tester) async {
      await shows(tester, at(62, every: 1));
      await tester.pump(const Duration(seconds: 4));
      expect(sent('look'), isEmpty);
    });

    check('isn’t asked for by itself without a number', (tester) async {
      await shows(tester, at(62, every: null));
      expect(await looksIn(tester, const Duration(minutes: 5)), 0);
      expect(pale, findsNothing);
      await tester.pump(const Duration(minutes: 11));
      await settle(tester);
      expect(pale, findsOneWidget);
      await tapOn(tester, says('Tap to refresh'));
      await again(tester, at(70, every: null));
      expect(says('70 percent'), findsOneWidget);
      expect(pale, findsNothing);
    });

    check('ends after 15 minutes, and a tap begins again', (tester) async {
      await shows(tester, at(62));
      final many = await looksIn(tester, const Duration(minutes: 15));
      expect(many, inInclusiveRange(75, 90));
      expect(pale, findsOneWidget);
      expect(says('As of'), findsOneWidget);
      expect(says('8:42'), findsOneWidget);
      expect(await looksIn(tester, const Duration(minutes: 5)), 0);
      await tapOn(tester, says('Tap to refresh'));
      expect(says('Looking again'), findsOneWidget);
      await again(tester, at(90));
      expect(pale, findsNothing);
      expect(await looksIn(tester, const Duration(seconds: 25)), 2);
    });

    check('ends when something else is said', (tester) async {
      await shows(tester, at(62));
      await write(tester, 'Thanks');
      talks.last.end('a2');
      await settle(tester);
      expect(pale, findsOneWidget);
      expect(await looksIn(tester, const Duration(minutes: 2)), 0);
      await tapOn(tester, says('Tap to refresh'));
      await again(tester, at(80));
      expect(says('80 percent'), findsOneWidget);
      expect(pale, findsNothing);
      expect(await looksIn(tester, const Duration(minutes: 3)), 0);
      expect(pale, findsOneWidget, reason: 'it gets older again');
    });

    check('says why there is none any more', (tester) async {
      await shows(tester, at(62));
      await tester.pump(const Duration(seconds: 11));
      await settle(tester);
      talks.last
        ..text('“Charge” isn’t downloading any more.')
        ..end('x');
      await settle(tester);
      expect(says('isn’t downloading any more'), findsOneWidget);
      expect(pale, findsOneWidget);
      expect(await looksIn(tester, const Duration(minutes: 1)), 0);
    });

    check('rests while the app is in the background', (tester) async {
      await shows(tester, at(62));
      for (final one in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(one);
      }
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      expect(sent('look'), isEmpty);
      for (final one in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(one);
      }
      await settle(tester);
      expect(sent('look'), hasLength(1), reason: 'at once');
      talks.last.end('x');
    });

    check('rests while it’s off the screen', (tester) async {
      await write(tester, 'How is it going?');
      talks.last.line({'event': 'info', 'info': at(62)});
      for (var i = 0; i < 9; i++) {
        talks.last.asks('yes-$i', 'Request “$i”?', again: {'tool': '$i'});
      }
      talks.last.end('a1');
      await settle(tester);
      expect(await looksIn(tester, const Duration(minutes: 1)), 0);
      await tester.ensureVisible(find.byType(ChatInfoView));
      await tester.pump();
      expect(await looksIn(tester, const Duration(seconds: 25)), 2);
    });

    check('ends with its conversation and its profile', (tester) async {
      await shows(tester, at(62));
      final chat = state(tester);
      final first = chat.current;
      chat.startNew();
      await settle(tester);
      expect(await looksIn(tester, const Duration(minutes: 1)), 0);

      chat.open(first);
      await settle(tester);
      expect(sent('look'), hasLength(1));
      LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      chat.reset();
      talks.last
        ..line({'event': 'info', 'info': at(99)})
        ..end('x');
      await settle(tester);
      expect(await looksIn(tester, const Duration(minutes: 1)), 0);
      expect(first.turns.single.info!.info.percent, 62);
    });

    check('doesn’t bring back a conversation that was deleted',
        (tester) async {
      await shows(tester, at(62));
      await tester.pump(const Duration(seconds: 11));
      await settle(tester);
      await state(tester).delete(kept());
      talks.last
        ..line({'event': 'info', 'info': at(99)})
        ..end('x');
      await settle(tester);
      expect(ChatStore.all(ChatStore.owner), isEmpty);
      expect(await looksIn(tester, const Duration(minutes: 1)), 0);
    });

    check('is there after a restart, and looks at once', (tester) async {
      await shows(tester, at(62));
      state(tester).reset();
      await settle(tester);
      expect(says('62 percent'), findsOneWidget);
      expect(sent('look'), hasLength(1));
      await again(tester, at(77));
      expect(says('77 percent'), findsOneWidget);
    });
  });

  group('In the demo house', () {
    setUp(() async {
      await LunaBox.profiles.update(DemoMode.profileName, DemoMode.build());
      LunaSeaDatabase.ENABLED_PROFILE.update(DemoMode.profileName);
    });

    test('each kind is there to find', () {
      final house = DemoCards();
      final found = <String>{};
      final asked = <String>{};
      final left = [...DemoChat.examples];
      while (left.isNotEmpty) {
        final ask = left.removeLast();
        if (!asked.add(ask)) continue;
        final shown =
            house.answer(ask.toLowerCase().replaceAll('’', '\''))?.info;
        if (shown == null) continue;
        final info = ChatInfo.fromJson(shown)!;
        found.add(info.kind);
        left.addAll(
          [
            ...info.buttons.map((one) => one.ask),
            ...info.rows.map((one) => one.ask),
          ].nonNulls,
        );
      }
      expect(found, hasLength(13));
    });

    check('a download goes on', (tester) async {
      await write(tester, 'How is the download of Charge going?');
      await settle(tester, const Duration(seconds: 4));
      final first = state(tester).current.turns.single.info!.info.percent!;
      await settle(tester, const Duration(seconds: 12));
      final later = state(tester).current.turns.single.info!.info.percent!;
      expect(later, greaterThan(first));
    });

    check('the owner decides with a tap', (tester) async {
      await write(tester, 'Is anyone waiting for me?');
      await settle(tester, const Duration(seconds: 4));
      await tapOn(tester, press('Not this one').first);
      await tapOn(tester, press('Not for our server'));
      await settle(tester, const Duration(seconds: 4));
      expect(says('Robin reads: “Not for our server”'), findsOneWidget);
      await tapOn(tester, press('1080p'));
      await tapOn(tester, press('Approve'));
      await settle(tester, const Duration(seconds: 4));
      expect(says('Approved “Night Ferry” for Kim in 1080p.'), findsOneWidget);
      expect(says('Nobody waits for you'), findsOneWidget);
      expect(server.calls, isEmpty);
    });
  });
}
