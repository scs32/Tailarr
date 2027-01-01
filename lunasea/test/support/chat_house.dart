// A house with a conversation: the app on its own pages, and a server whose
// answers come line by line, as the test says them.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/router/router.dart';

import 'stand_in_server.dart' hide settle;
import 'stand_in_server.dart' as support show settle;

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

const folders = MethodChannel('plugins.flutter.io/path_provider');

/// Two profiles, each with its own server.
void setUpHouse() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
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
}

void check(String what, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(what, (tester) async {
      await start(tester);
      await body(tester);
      await leave(tester);
    });
