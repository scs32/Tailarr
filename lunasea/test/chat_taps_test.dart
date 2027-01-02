// A tap on a title opens exactly that one, and a card signs in a TV. What
// matters most: no AI chooses the title, and a code that is typed on the card
// goes to the server once and is kept nowhere.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/chat/widgets/info.dart';
import 'package:lunasea/modules/chat/widgets/turn.dart';

import 'chat_info_test.dart'
    show card, isOff, kept, pale, press, sent, shows, tapOn;
import 'support/chat_house.dart';

Map<String, dynamic> opens(int number) => {
  'tool': 'get_media_status',
  'args': {
    'external_id': {'source': 'tmdb', 'id': number},
  },
  'id': 'open-tmdb-$number',
};

Map<String, dynamic> which([Map<String, dynamic> more = const {}]) => card({
  'kind': 'which',
  'title': 'Which one do you mean?',
  'rows': [
    for (final (year, number) in [(2021, 438631), (1984, 841)])
      {
        'title': 'Dune',
        'sub': '$year, movie',
        'ask': 'Tell me about Dune ($year)',
        'look': opens(number),
      },
  ],
  ...more,
});

Map<String, dynamic> tv([String? value]) => card({
  'kind': 'sign_in',
  'title': 'Sign in a TV',
  'words': 'Type the code that it shows.',
  'enter': {
    'what': 'jellyfin_code',
    'name': 'Code',
    'digits': 6,
    'value': value,
    'text': 'Sign in',
  },
});

final box = find.descendant(
  of: find.byType(ChatInfoView),
  matching: find.byType(TextField),
);

Future<void> comes(WidgetTester tester, Map<String, dynamic> info) async {
  talks.last
    ..line({'event': 'info', 'info': info})
    ..end('opened');
  await settle(tester);
}

ChatState state(WidgetTester tester) =>
    tester.element(find.byType(ChatTurnView).first).read<ChatState>();

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  setUpHouse();

  group('A title', () {
    check('opens by its number, without the AI', (tester) async {
      await shows(tester, which());
      await tapOn(tester, find.text('1984, movie'));
      expect(talks.last.body, {'look': opens(841)});
      expect(says('Tell me about Dune (1984)'), findsOneWidget);
      await comes(tester, card({'title': 'Dune', 'words': 'The old one.'}));
      expect(says('The old one.'), findsOneWidget);
      expect(
        state(tester).current.after,
        'a1',
        reason: 'no answer to a message',
      );

      await write(tester, 'How long is it?');
      expect(talks.last.body['after'], 'a1');
      expect(
        talks.last.body['said'],
        contains(equals({'who': 'you', 'text': 'Tell me about Dune (1984)'})),
      );
      talks.last.end('a2');
    });

    check('leaves the list as it is, for the next one', (tester) async {
      await shows(tester, which({'look': opens(1)}));
      await tapOn(tester, find.text('1984, movie'));
      await comes(tester, card({'title': 'Dune'}));
      expect(pale, findsNothing);
      await tapOn(tester, find.text('2021, movie'));
      expect(talks.last.body, {'look': opens(438631)});
      await comes(tester, card({'title': 'Dune'}));
      expect(sent('message'), hasLength(1));
      await write(tester, 'Hello');
      talks.last.end('a2');
      await settle(tester);
      expect(pale, findsOneWidget, reason: 'now there is a newer answer');
    });

    check('comes once for two quick taps', (tester) async {
      await shows(tester, which());
      await tester.tap(find.text('1984, movie'));
      await tester.tap(find.text('1984, movie'));
      await settle(tester);
      expect(sent('look'), hasLength(1));
      await comes(tester, card({'title': 'Dune'}));
    });

    check('can be opened while an answer is coming', (tester) async {
      await shows(tester, which());
      await write(tester, 'And what else?');
      final answer = talks.last;
      await tapOn(tester, find.text('1984, movie'));
      expect(talks.last.body, {'look': opens(841)});
      await comes(tester, card({'title': 'Dune', 'words': 'The old one.'}));
      answer
        ..text('Nothing else.')
        ..end('a2');
      await settle(tester);
      expect(says('Nothing else.'), findsOneWidget);
      expect(says('The old one.'), findsOneWidget);
      expect(state(tester).current.after, 'a2');
    });

    check('that doesn’t come is asked for again, as itself', (tester) async {
      await shows(tester, which());
      await tapOn(tester, find.text('1984, movie'));
      talks.last.breakOff();
      await settle(tester);
      expect(state(tester).current.after, 'a1');
      await tapOn(tester, says('Try Again'));
      expect(talks.last.body, {'look': opens(841)});
      await comes(tester, card({'title': 'Dune', 'words': 'The old one.'}));
      final again = ChatTurn.fromJson(
        json.decode(json.encode(kept().turns.last.toJson())),
      );
      expect(again.look, opens(841));
      expect(again.you, 'Tell me about Dune (1984)');
    });

    check('below an answer opens, too, and says that it can', (tester) async {
      final reader = tester.ensureSemantics();
      await write(tester, 'Is Dune here?');
      talks.last
        ..text('Dune is here.')
        ..line({
          'event': 'cards',
          'cards': [
            {
              'title': 'Dune',
              'year': 2021,
              'media_type': 'movie',
              'look': opens(438631),
            },
            {'title': 'Charge', 'year': 2022},
          ],
        })
        ..end('a1');
      await settle(tester);
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^Dune\\s+2021'))),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tapOn(tester, find.byType(ChatPoster).last);
      expect(talks, hasLength(1), reason: 'from a server before this');
      await tapOn(tester, find.byType(ChatPoster).first);
      expect(talks.last.body, {'look': opens(438631)});
      expect(says('Tell me about Dune (2021)'), findsOneWidget);
      await comes(tester, card({'title': 'Dune'}));
      reader.dispose();
    });
  });

  group('To sign in a TV', () {
    check('the code goes to the server, and is kept nowhere', (tester) async {
      await shows(tester, tv());
      expect(isOff(tester, 'Sign in'), isTrue);
      await tester.enterText(box, '482 9');
      await tester.pump();
      expect(isOff(tester, 'Sign in'), isTrue);
      await tester.enterText(box, '482 913 7');
      await tester.pump();
      expect(tester.widget<TextField>(box).controller!.text, '482913');
      expect(tester.widget<TextField>(box).keyboardType, TextInputType.number);
      await tapOn(tester, press('Sign in'));
      expect(talks.last.body, {
        'enter': {'what': 'jellyfin_code', 'text': '482913'},
      });
      expect(json.encode(kept().toJson()), isNot(contains('482913')));

      talks.last
        ..text('That code wasn’t found.')
        ..end('x');
      await settle(tester);
      expect(says('That code wasn’t found.'), findsOneWidget);
      await tester.enterText(box, '111222');
      await tester.pump();
      await tapOn(tester, press('Sign in'));
      expect((talks.last.body['enter'] as Map)['text'], '111222');
      talks.last
        ..done('Signed in.')
        ..text('Signed in.')
        ..end('y');
      await settle(tester);
      expect(find.byType(ChatDoneLine), findsOneWidget);
      expect(box, findsNothing, reason: 'it’s done');
      expect(sent('enter'), hasLength(2));
      expect(state(tester).current.after, 'a1');

      await write(tester, 'Thanks');
      final all = json.encode([talks.last.body, kept().toJson()]);
      expect(all, contains('They tapped Sign in. Signed in.'));
      expect(all, isNot(anyOf(contains('482913'), contains('111222'))));
      talks.last.end('a2');
    });

    check('a code that was said is there, and waits for the tap', (
      tester,
    ) async {
      await shows(tester, tv('482913'));
      expect(sent('enter'), isEmpty);
      expect(isOff(tester, 'Sign in'), isFalse);
      await tapOn(tester, press('Sign in'));
      expect(isOff(tester, 'Sign in'), isTrue, reason: 'it’s on its way');
      talks.last.breakOff();
      await settle(tester);
      expect(says(ChatMade.unclear), findsOneWidget);
      expect(isOff(tester, 'Sign in'), isFalse);
      expect(sent('enter'), hasLength(1), reason: 'never by itself');
    });

    check('the box has a name', (tester) async {
      final reader = tester.ensureSemantics();
      await shows(tester, tv());
      expect(find.bySemanticsLabel(RegExp('Code, 6 digits')), findsOneWidget);
      reader.dispose();
    });

    check('a box for something unknown isn’t shown', (tester) async {
      await shows(tester, {
        ...tv(),
        'enter': {'what': 'something_else', 'digits': 4},
      });
      expect(says('Type the code that it shows.'), findsOneWidget);
      expect(box, findsNothing);
    });

    check('works where the app is only the conversation', (tester) async {
      final profile = LunaProfile.current
        ..uiBasic = true
        ..serverOwned = true;
      await profile.save();
      await shows(tester, tv());
      await settle(tester);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).first).drawer,
        isNull,
      );
      await tester.enterText(box, '482913');
      await tester.pump();
      await tapOn(tester, press('Sign in'));
      expect(sent('enter'), hasLength(1));
      talks.last
        ..done('Signed in.')
        ..end('x');
      await settle(tester);
      expect(says('Signed in.'), findsOneWidget);
    });

    for (final large in [1.0, 2.0]) {
      testWidgets('fits a small phone with letters of $large', (tester) async {
        tester.view
          ..physicalSize = const Size(320, 1200)
          ..devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = large;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await start(tester);
        await shows(tester, tv('482913'));
        expect(tester.takeException(), isNull);
        await leave(tester);
      });
    }
  });
}
