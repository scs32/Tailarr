// The tab of the Tailarr Server has to survive what no other tab meets: its
// server restarts itself and every app in an update, it signs in by itself, and
// it belongs to one profile of several.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/tailarr_server.dart';

import 'support/stand_in_server.dart';

Map<String, dynamic> pod(String name) =>
    {'name': name, 'state': 'running', 'image': 'example/$name:latest'};

Answer pods(List<String> names) =>
    Answer.json({'pods': names.map(pod).toList()});

const refused =
    Answer(401, '{"ok": false, "error": "authentication required"}');
const away = Answer(502, '', type: 'text/plain');

/// What a server says to everything that a test isn't about.
Answer other(Call call) {
  switch (call.path) {
    case '/api/network':
      return Answer.json({'network': []});
    case '/api/updates':
      return Answer.json({'checking': false, 'checked': 0, 'images': {}});
  }
  return const Answer(404, '{"ok": false, "error": "not found"}');
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late StandInServer server;

  setUp(() {
    server = StandInServer(other);
    HttpOverrides.global = server;
  });
  tearDown(() async {
    HttpOverrides.global = null;
    binding.resetInternalState();
    await Hive.close();
  });

  Finder app(String name) => find.text(name, findRichText: true);
  Finder says(String words) => find.textContaining(words, findRichText: true);

  /// The tab, as it is when somebody opens it.
  Future<TailarrServerState> open(
    WidgetTester tester, [
    Widget page = const TailarrServerRoute(),
  ]) async {
    final state = TailarrServerState();
    addTearDown(state.dispose);
    await tester.pumpWidget(appWith(state, page));
    await settle(tester);
    return state;
  }

  Future<void> refresh(WidgetTester tester) async {
    unawaited(tester
        .state<RefreshIndicatorState>(find.byType(LunaRefreshIndicator))
        .show());
    await settle(tester, const Duration(seconds: 1));
  }

  group('signing in', () {
    /// A server that knows one token, and gives it to whoever connects.
    Answer withSignIn(Call call) {
      switch (call.path) {
        case '/api/pair/start':
          return Answer.json({'ok': true, 'code': 'ABCD-1234', 'poll_id': 'p'});
        case '/pair/approve':
          return Answer.json({'ok': true, 'person': 'Alex'});
        case '/api/pair/status':
          return Answer.json({'status': 'approved', 'token': 'new-token'});
      }
      if (call.token != 'new-token') return refused;
      return call.path == '/api/pods' ? pods(['sonarr']) : other(call);
    }

    testWidgets('a device that was just connected stays connected',
        (tester) async {
      await openProfiles({'Home': serverProfile()});
      server.answer = withSignIn;
      await open(tester);
      await settle(tester, const Duration(seconds: 8));
      await tester.tap(find.text('Connect This Device'));
      await settle(tester);
      expect(app('sonarr'), findsOneWidget);
      expect(LunaProfile.current.serverAdminToken, 'new-token');

      await refresh(tester);
      expect(app('sonarr'), findsOneWidget);
      expect(server.to('/api/pair/start', 'POST'), hasLength(1));
    });

    testWidgets('a refusal of one server never signs out of another',
        (tester) async {
      await openProfiles({
        'Home': serverProfile(token: 'old'),
        'Cabin': serverProfile(
          host: 'https://cabin.example.ts.net',
          token: 'cabin-token',
        ),
      });
      server.answer = (call) {
        if (call.host == 'tailarr.example.ts.net') return refused;
        return call.path == '/api/pods' ? pods(['radarr']) : other(call);
      };
      final state = await open(tester);
      await settle(tester, const Duration(seconds: 8));
      expect(find.text('Connect This Device'), findsOneWidget);

      await LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      state.reset();
      await settle(tester);
      expect(app('radarr'), findsOneWidget);
      expect(LunaProfile.current.serverAdminToken, 'cabin-token');
    });
  });

  testWidgets('a late refusal never ends a newer sign-in', (tester) async {
    await openProfiles({'Home': serverProfile(token: 'old')});
    server.answer = (_) => refused;
    await open(tester);
    LunaProfile.current.serverAdminToken = 'new';
    await settle(tester, const Duration(seconds: 8));
    expect(find.text('Connect This Device'), findsOneWidget);
    expect(LunaProfile.current.serverAdminToken, 'new');
  });

  for (final status in [401, 403]) {
    testWidgets('$status: offers to connect, and only 401 ends the sign-in',
        (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer = (_) => Answer.json({'ok': false, 'error': 'no'}, status);
      await open(tester);
      await settle(tester, const Duration(seconds: 8));
      expect(find.text('Connect This Device'), findsOneWidget);
      expect(LunaProfile.current.serverAdminToken, status == 401 ? '' : 't');
    });
  }

  group('a server that is away', () {
    Answer answered(Call call) =>
        call.path == '/api/pods' ? pods(['sonarr']) : other(call);

    final faults = <String, FutureOr<Answer> Function(Call)>{
      'no connection': (_) => throw const SocketException('Connection refused'),
      '500': (_) =>
          const Answer(500, 'Internal Server Error', type: 'text/plain'),
      '502': (_) => away,
      '503 with a sentence': (_) => Answer.json(
          {'ok': false, 'error': 'The list of apps could not be read.'}, 503),
      '504': (_) => const Answer(504, '', type: 'text/plain'),
      'a web page': (_) =>
          const Answer(200, '<html>Starting</html>', type: 'text/html'),
      'half an answer': (_) => const Answer(200, '{"pods": [{"na'),
      'nothing in it': (_) => const Answer(200, 'null'),
      'an answer without the list': (_) => Answer.json({'ok': true}),
      '404': (_) => Answer.json({'ok': false, 'error': 'not found'}, 404),
    };

    for (final fault in faults.entries) {
      testWidgets('${fault.key}: the apps stay on the page, and come back',
          (tester) async {
        await openProfiles({'Home': serverProfile(token: 't')});
        server.answer = answered;
        await open(tester);
        expect(app('sonarr'), findsOneWidget);

        server.answer = fault.value;
        await refresh(tester);
        await settle(tester, const Duration(seconds: 12));
        expect(app('sonarr'), findsOneWidget);

        server.answer = (call) =>
            call.path == '/api/pods' ? pods(['sonarr', 'radarr']) : other(call);
        await settle(tester, const Duration(seconds: 40));
        expect(app('radarr'), findsOneWidget, reason: 'nobody had to tap');
      });

      testWidgets('${fault.key}: says so when there is nothing to show yet',
          (tester) async {
        await openProfiles({'Home': serverProfile(token: 't')});
        server.answer = fault.value;
        await open(tester);
        await settle(tester, const Duration(seconds: 12));
        expect(find.text('No Pods Found'), findsNothing);
        expect(find.byType(LunaMessage), findsOneWidget);

        server.answer = answered;
        await settle(tester, const Duration(seconds: 40));
        expect(app('sonarr'), findsOneWidget, reason: 'nobody had to tap');
      });
    }

    testWidgets("the server's own sentence is shown", (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer = faults['503 with a sentence']!;
      await open(tester);
      expect(says('The list of apps could not be read.'), findsOneWidget);
    });

    testWidgets('the list of people survives an update too', (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer = (call) => call.path == '/api/users'
          ? Answer.json({
              'configured': true,
              'people': [
                {'id': 'p1', 'name': 'Maya', 'devices': [], 'services': []},
              ],
              'users': [],
              'services': [],
            })
          : answered(call);
      await open(tester, const UsersRoute());
      expect(app('Maya'), findsOneWidget);

      server.answer = (_) => away;
      await settle(tester, const Duration(seconds: 16));
      expect(app('Maya'), findsOneWidget);
    });

    testWidgets('a connection that died in the background is not waited for',
        (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer = answered;
      await open(tester);

      server.answer = (_) => Completer<Answer>().future;
      await refresh(tester);
      await settle(tester);
      server.answer = (call) =>
          call.path == '/api/pods' ? pods(['sonarr', 'radarr']) : other(call);
      await awayAndBack(tester);
      expect(app('radarr'), findsOneWidget);
    });
  });

  group('which server', () {
    testWidgets('a profile without an address says so', (tester) async {
      await openProfiles({'Home': serverProfile(host: '')});
      await open(tester);
      expect(find.byType(LunaLoader), findsNothing);
      expect(find.byType(LunaMessage), findsOneWidget);
      expect(server.calls, isEmpty);
    });

    testWidgets("the apps of one server never stand under another's name",
        (tester) async {
      await openProfiles({
        'Home': serverProfile(token: 't'),
        'Cabin':
            serverProfile(host: 'https://cabin.example.ts.net', token: 'c'),
      });
      server.answer =
          (call) => call.path == '/api/pods' ? pods(['sonarr']) : other(call);
      final state = await open(tester);
      expect(app('sonarr'), findsOneWidget);

      server.answer = (_) => Completer<Answer>().future;
      await LunaSeaDatabase.ENABLED_PROFILE.update('Cabin');
      state.reset();
      await settle(tester);
      expect(app('sonarr'), findsNothing);
      await settle(tester, const Duration(seconds: 31)); // the calls give up
    });

    testWidgets('an address that the gateway changed is used at once',
        (tester) async {
      final profile = serverProfile(token: 't');
      await openProfiles({'Home': profile});
      server.answer = (call) => call.path == '/api/pods'
          ? pods([call.host == 'new.example.ts.net' ? 'radarr' : 'sonarr'])
          : other(call);
      await open(tester);

      LunaProfile.current.tailarrServerHost = 'https://new.example.ts.net';
      await LunaProfile.current.save();
      await refresh(tester);
      expect(app('radarr'), findsOneWidget);
    });
  });

  group('what the server of today does differently', () {
    Map<String, dynamic> people() => {
          'configured': true,
          'people': [
            {'id': 'p1', 'name': 'Maya', 'badges': [], 'devices': []},
          ],
          'users': [],
          'services': ['sonarr'],
        };

    testWidgets('a part of Tailarr itself has no Stop and no Update',
        (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer = (call) => call.path == '/api/pods'
          ? Answer.json({
              'pods': [
                pod('sonarr'),
                {...pod('tailarr-gate'), 'system': true},
              ]
            })
          : other(call);
      await open(tester, const PodDetailsRoute(pod: 'sonarr'));
      expect(app('Stop'), findsOneWidget);
      expect(app('Update'), findsOneWidget);

      await open(
        tester,
        const PodDetailsRoute(key: Key('system'), pod: 'tailarr-gate'),
      );
      expect(app('Logs'), findsOneWidget);
      expect(app('Stop'), findsNothing);
      expect(app('Update'), findsNothing);
    });

    testWidgets("a person's notifications can be set up", (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer = (call) =>
          call.path == '/api/users' ? Answer.json(people()) : other(call);
      await open(tester, const PersonDetailsRoute(id: 'p1'));
      expect(app('Notifications'), findsOneWidget);
    });

    testWidgets('what is left over after a deletion is said', (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer = (call) => switch (call.path) {
            '/api/users' => Answer.json(people()),
            '/api/people' => Answer.json(
                {'ok': true, 'error': 'One device could not be removed.'}),
            _ => other(call),
          };
      await open(tester, const PersonDetailsRoute(id: 'p1'));
      await tester.tap(find.text('Delete'));
      await settle(tester, const Duration(seconds: 1));
      await tester.tap(find.text('Delete').last);
      await settle(tester, const Duration(seconds: 1));
      expect(server.to('/api/people', 'POST').single.body['do'], 'delete');
      expect(says('One device could not be removed.'), findsOneWidget);
      await settle(tester, const Duration(seconds: 8));
    });

    testWidgets('an app page survives without the addresses', (tester) async {
      await openProfiles({'Home': serverProfile(token: 't')});
      server.answer =
          (call) => call.path == '/api/pods' ? pods(['sonarr']) : away;
      await open(tester, const PodDetailsRoute(pod: 'sonarr'));
      expect(app('Logs'), findsOneWidget);
      expect(app('Open Service'), findsNothing);
    });
  });
}
