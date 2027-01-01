// The requests of the Tailarr Server tab: what waits for an answer, and what
// became of the rest. A wrong quality or a second approval is a real download,
// and "nobody could look" must never read like "nothing is happening".
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/tailarr_server.dart';

import 'support/stand_in_server.dart';

Map<String, dynamic> waiting({
  String id = 'req_1',
  Map<String, dynamic> quality = const {},
  Map<String, dynamic> more = const {},
}) =>
    {
      'id': id,
      'status': 'pending_approval',
      'kind': 'movie',
      'title': 'The Example',
      'year': 1999,
      'artwork_url': null,
      'scope': {'level': 'movie', 'season': null, 'label': 'The whole movie'},
      'requester': {'uid': 'u1', 'display': 'Maya', 'resolved': true},
      'quality': {
        'options': [
          {'id': 4, 'name': 'Tailarr — HD Stream'},
          {'id': 7, 'name': 'Tailarr — 4K'},
        ],
        'options_ok': true,
        'source': 'person_policy',
        'source_label': '',
        'preselected_id': 7,
        'preselected_name': 'Tailarr — 4K',
        ...quality,
      },
      'requested_at': '2026-12-20T18:00:00Z',
      'hears_answer': true,
      'open': true,
      ...more,
    };

Map<String, dynamic> answered(Object? download, [Map? more]) => {
      ...waiting(),
      'status': 'requested',
      'applied_profile_name': 'Tailarr — 4K',
      if (download != null) 'download': download,
      ...?more?.cast<String, dynamic>(),
    };

const libraries = {
  'library': {
    'options': [
      {'id': 1, 'name': 'Movies', 'usable': true},
      {'id': 2, 'name': 'Kids', 'usable': true},
    ],
    'preselected_id': 1,
    'note': '',
  },
};

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late StandInServer server;
  late List<Map<String, dynamic>> queue;
  late List<Map<String, dynamic>> rest;
  late Map<String, dynamic> activity;
  late FutureOr<Answer> Function(Call call) decide;

  setUp(() async {
    queue = [];
    rest = [];
    activity = {
      'libraries': {
        'movie': {'ok': true},
        'series': {'ok': true},
      },
    };
    decide = (_) => Answer.json({'ok': true, 'status': 'requested'});
    server = StandInServer((call) {
      if (call.path == '/api/pods') {
        return Answer.json({
          'pods': [
            {'name': 'radarr', 'state': 'running', 'image': 'example'},
          ],
        });
      }
      if (call.path == '/api/requests') {
        final answeredOnes = call.uri.queryParameters['status'] == 'activity' &&
            call.uri.queryParameters['progress'] == '1';
        return Answer.json({
          'requests': answeredOnes ? rest : queue,
          if (answeredOnes) 'activity': activity,
        });
      }
      if (call.method == 'POST') return decide(call);
      return const Answer(404, '{"ok": false, "error": "not found"}');
    });
    HttpOverrides.global = server;
    await openProfiles({'home': serverProfile(token: 'token')});
  });
  tearDown(() async {
    HttpOverrides.global = null;
    binding.resetInternalState();
    await Hive.close();
  });

  Finder says(String words) => find.textContaining(words, findRichText: true);
  Iterable<Call> sent() => server.calls.where((c) => c.method == 'POST');

  Future<TailarrServerState> open(
    WidgetTester tester, [
    Widget page = const RequestDetailsRoute(id: 'req_1'),
    TailarrServerState? old,
  ]) async {
    tester.view.physicalSize = const Size(1200, 3000);
    addTearDown(tester.view.reset);
    final state = old ?? TailarrServerState();
    if (old == null) addTearDown(state.dispose);
    await tester.pumpWidget(appWith(state, page));
    await settle(tester);
    return state;
  }

  Future<void> tap(WidgetTester tester, String words) async {
    await tester.tap(says(words).last);
    await settle(tester);
  }

  /// The messages at the edge of the screen have a time of their own.
  Future<void> end(WidgetTester tester) async {
    await settle(tester, const Duration(seconds: 10));
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  group('the list', () {
    testWidgets('the tab says how many wait', (tester) async {
      queue = [
        waiting(),
        waiting(id: 'req_2'),
        waiting(id: 'req_3', more: {
          'going_on': {'said': 'It is being added.', 'ended': false},
        }),
      ];
      await open(tester, const TailarrServerRoute());
      expect(says('2 wait for your answer'), findsOneWidget);
      await end(tester);
    });

    testWidgets('a server without requests has no entry', (tester) async {
      final all = server.answer;
      server.answer = (call) => call.path == '/api/requests'
          ? const Answer(404, '{"ok": false, "error": "not found"}')
          : all(call);
      await open(tester, const TailarrServerRoute());
      expect(says('radarr'), findsOneWidget);
      expect(says('Requests'), findsNothing);
      await end(tester);
    });

    testWidgets('who, what and the picture', (tester) async {
      queue = [
        waiting(more: {'artwork_url': 'https://image.example.com/p.jpg'}),
        waiting(id: 'req_2', more: {
          'title': 'A Show',
          'kind': 'series',
          'scope': {'level': 'season', 'season': 2, 'label': 'Season 2'},
          'requester': {'display': 'u_9f3', 'resolved': false},
        }),
      ];
      await open(tester, const RequestsRoute());
      expect(says('The Example (1999)'), findsOneWidget);
      expect(says('Maya'), findsOneWidget);
      expect(says('Season 2'), findsOneWidget);
      expect(says("Somebody who isn't on the People page"), findsOneWidget);
      expect(says('u_9f3'), findsNothing);
      expect(
        tester.widgetList<LunaBlock>(find.byType(LunaBlock)).first.posterUrl,
        'https://image.example.com/p.jpg',
      );
      await end(tester);
    });
  });

  group('the quality', () {
    LunaBlock choice(WidgetTester tester, String title) => tester
        .widgetList<LunaBlock>(find.byType(LunaBlock))
        .firstWhere((one) => one.title == title);
    String chosen(WidgetTester tester, [String title = 'Quality']) =>
        choice(tester, title).body!.first.toPlainText();

    testWidgets("the person's default is chosen", (tester) async {
      queue = [waiting()];
      await open(tester);
      expect(chosen(tester), '4K');
      expect(says("From Maya's settings"), findsOneWidget);
      await tap(tester, 'Approve');
      expect(sent().single.path, '/api/requests/req_1/approve');
      expect(sent().single.body, {'quality_profile_id': 7});
      await end(tester);
    });

    testWidgets('a default that nobody could look up is not chosen',
        (tester) async {
      queue = [
        waiting(quality: {'source': 'unknown', 'preselected_id': 4}),
      ];
      await open(tester);
      expect(chosen(tester), 'Choose a quality');
      await tap(tester, 'Approve');
      expect(sent(), isEmpty);

      // The first one. The banner below says it too.
      await tester.tap(says('Choose a quality').first);
      await settle(tester);
      await tap(tester, 'HD Stream');
      await tap(tester, 'Approve');
      expect(sent().single.body, {'quality_profile_id': 4});
      await end(tester);
    });

    testWidgets('a list that could not be read can not be approved',
        (tester) async {
      queue = [
        waiting(quality: {'options': [], 'options_ok': false}),
      ];
      await open(tester);
      expect(says("can't read the qualities in Radarr"), findsOneWidget);
      await tap(tester, 'Approve');
      expect(sent(), isEmpty);
      await end(tester);
    });

    testWidgets('a chosen one that is gone is not replaced by the default',
        (tester) async {
      queue = [waiting()];
      await open(tester);
      await tap(tester, '4K');
      await tap(tester, 'HD Stream');
      expect(chosen(tester), 'HD Stream');
      queue = [
        waiting(quality: {
          'options': [
            {'id': 7, 'name': 'Tailarr — 4K'},
          ],
        }),
      ];
      await settle(tester, const Duration(seconds: 11));
      expect(chosen(tester), 'Choose a quality');
      await end(tester);
    });

    testWidgets('the library goes with it', (tester) async {
      queue = [waiting(more: libraries)];
      await open(tester);
      expect(chosen(tester, 'Library'), 'Movies');
      await tap(tester, 'Movies');
      await tap(tester, 'Kids');
      await tap(tester, 'Approve');
      expect(sent().single.body, {'quality_profile_id': 7, 'library': 2});
      await end(tester);
    });
  });

  group('the library', () {
    testWidgets('a chosen one that is gone is not replaced by the default',
        (tester) async {
      queue = [waiting(more: libraries)];
      await open(tester);
      await tap(tester, 'Movies');
      await tap(tester, 'Kids');
      queue = [
        waiting(more: {
          'library': {
            'options': [
              {'id': 1, 'name': 'Movies', 'usable': true},
            ],
            'preselected_id': 1,
            'note': '',
          },
        }),
      ];
      await settle(tester, const Duration(seconds: 11));
      await tap(tester, 'Approve');
      expect(sent(), isEmpty);
      expect(says('Choose a library'), findsWidgets);
      await end(tester);
    });
  });

  group('the answer', () {
    testWidgets('an approval may take long, and is sent once', (tester) async {
      queue = [waiting()];
      decide = (_) => Future.delayed(
            const Duration(seconds: 75),
            () => Answer.json({
              'ok': true,
              'library_note': 'It was there already, in Movies.',
            }),
          );
      final state = await open(tester);
      // Twice, faster than the page is drawn.
      await tester.tap(says('Approve').last);
      await tap(tester, 'Approve');
      expect(says('Sending Your Answer'), findsOneWidget);

      // Somebody leaves the page and comes back to it.
      await tester.pumpWidget(const SizedBox());
      await open(tester, const RequestDetailsRoute(id: 'req_1'), state);
      expect(says('Sending Your Answer'), findsOneWidget);
      expect(says('Approve'), findsNothing);

      await settle(tester, const Duration(seconds: 76));
      expect(says('It was there already, in Movies.'), findsOneWidget);
      expect(sent(), hasLength(1));
      await end(tester);
    });

    testWidgets('a 504 after two minutes shows its sentence', (tester) async {
      queue = [waiting()];
      decide = (_) => Future.delayed(
            const Duration(seconds: 121),
            () => Answer.json({
              'ok': false,
              'error': 'It may still go through. Look again in a few minutes.',
            }, 504),
          );
      await open(tester);
      await tap(tester, 'Approve');
      await settle(tester, const Duration(seconds: 122));
      expect(says('It may still go through.'), findsOneWidget);
      expect(says('No Answer Yet'), findsOneWidget);
      expect(sent(), hasLength(1));
      await end(tester);
    });

    testWidgets('a lost connection is no failure, and nothing is sent again',
        (tester) async {
      queue = [waiting()];
      decide = (_) => throw const SocketException('Connection reset by peer');
      await open(tester);
      await tap(tester, 'Approve');
      await settle(tester, const Duration(seconds: 30));
      expect(says("we can't tell if it worked"), findsOneWidget);
      expect(sent(), hasLength(1));
      await end(tester);
    });

    testWidgets('a refusal stays there in the words of the server',
        (tester) async {
      queue = [waiting()];
      decide = (_) => Answer.json(
            {'ok': false, 'error': 'Radarr said no.'},
            400,
          );
      await open(tester);
      await tap(tester, 'Approve');
      await settle(tester, const Duration(seconds: 12));
      expect(says("That Didn't Work"), findsOneWidget);
      expect(says('Radarr said no.'), findsOneWidget);
      await end(tester);
    });

    testWidgets('one that goes on by itself is no failure', (tester) async {
      queue = [waiting()];
      decide = (_) {
        queue = [
          waiting(more: {
            'going_on': {'said': 'Radarr is still adding it.', 'ended': false},
          }),
        ];
        return Answer.json({
          'ok': false,
          'going_on': true,
          'error': 'Radarr is still adding it.',
        }, 400);
      };
      await open(tester);
      await tap(tester, 'Approve');
      await settle(tester, const Duration(seconds: 8));
      expect(says("That Didn't Work"), findsNothing);
      expect(says('Radarr is still adding it.'), findsOneWidget);
      expect(says('Approve'), findsNothing);
      await end(tester);
    });

    testWidgets('a decline needs a reason', (tester) async {
      queue = [waiting()];
      await open(tester);
      await tap(tester, 'Decline');
      expect(says('Maya gets your reason in a message.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Decline'));
      await settle(tester);
      expect(sent(), isEmpty);
      expect(says('Write a few words first'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), ' We have it. ');
      await tester.tap(find.widgetWithText(TextButton, 'Decline'));
      await settle(tester);
      expect(sent().single.path, '/api/requests/req_1/decline');
      expect(sent().single.body, {'reason': 'We have it.'});
      await end(tester);
    });

    testWidgets('nothing is answered from a page that is not up to date',
        (tester) async {
      queue = [waiting()];
      await open(tester);
      final all = server.answer;
      server.answer = (call) =>
          call.method == 'GET' ? const Answer(503, '{}') : all(call);
      await settle(tester, const Duration(seconds: 11));
      expect(says('Not up to date'), findsOneWidget);
      await tap(tester, 'Approve');
      await tap(tester, 'Decline');
      expect(sent(), isEmpty);
      expect(find.byType(TextFormField), findsNothing);
      await end(tester);
    });
  });

  group('what became of it', () {
    Future<void> openAnswered(WidgetTester tester) async {
      await open(tester, const RequestsRoute());
      await tester.tap(find.byIcon(Icons.downloading_rounded).first);
      await settle(tester, const Duration(seconds: 1));
    }

    Map<String, dynamic> download(String state, String label, [num? progress]) =>
        {'state': state, 'label': label, 'detail': '', 'progress': progress};

    testWidgets('how far it is', (tester) async {
      rest = [answered(download('downloading', 'Downloading', 0.424))];
      await openAnswered(tester);
      expect(says('On the Way'), findsOneWidget);
      expect(says('Downloading, 42%'), findsOneWidget);
      expect(
        tester
            .widget<LunaLinearPercentIndicator>(
              find.byType(LunaLinearPercentIndicator),
            )
            .percent,
        0.42,
      );
      await end(tester);
    });

    testWidgets('a percentage that nobody knows is not 0', (tester) async {
      rest = [answered(download('downloading', 'Downloading'))];
      await openAnswered(tester);
      expect(says('Downloading'), findsOneWidget);
      expect(says('%'), findsNothing);
      expect(find.byType(LunaLinearPercentIndicator), findsNothing);
      await end(tester);
    });

    final unknown = <String, Object?>{
      'the server could not look': download('unknown', "We can't tell"),
      'the server says nothing about it': null,
      'a word this app does not know': download('teleporting', 'Teleporting'),
    };
    for (final one in unknown.entries) {
      testWidgets("can't tell: ${one.key}", (tester) async {
        rest = [answered(one.value)];
        await openAnswered(tester);
        expect(says("Tailarr Can't Tell"), findsOneWidget);
        expect(says("We can't tell"), findsOneWidget);
        await end(tester);
      });
    }

    testWidgets('no download means "not found" only if the library answered',
        (tester) async {
      rest = [answered(download('absent', 'Not in the download queue'))];
      await openAnswered(tester);
      expect(says('Not Found Yet'), findsOneWidget);

      activity = {
        'libraries': {
          'movie': {'ok': false},
        },
        'arrs': {
          'radarr': {'ok': false, 'media': 'movie', 'error': 'Radarr is away.'},
        },
      };
      await settle(tester, const Duration(seconds: 11));
      expect(says('Not Found Yet'), findsNothing);
      expect(says("Tailarr Can't Tell"), findsOneWidget);
      expect(says('Radarr is away.'), findsOneWidget);
      await end(tester);
    });

    testWidgets('an old answer is not what happens now', (tester) async {
      rest = [answered(download('downloading', 'Downloading', 0.42))];
      await openAnswered(tester);
      server.answer = (_) => const Answer(502, '');
      await settle(tester, const Duration(seconds: 11));
      expect(says('The Example'), findsOneWidget);
      expect(says('42%'), findsNothing);
      expect(says("We can't tell"), findsOneWidget);
      await end(tester);
    });

    testWidgets('only a few of the finished ones, until somebody asks',
        (tester) async {
      rest = [
        for (var i = 1; i <= 5; i++)
          answered(null, {
            'id': 'req_$i',
            'title': 'Title $i',
            'status': 'available',
            'open': false,
          }),
      ];
      await openAnswered(tester);
      expect(says('Title 3'), findsOneWidget);
      expect(says('Title 4'), findsNothing);
      await tap(tester, 'Show All 5');
      expect(says('Title 5'), findsOneWidget);
      await end(tester);
    });
  });
}
