// A stand-in for a Tailarr Server, one level below the app's own network code:
// every `HttpClient()` the app makes asks this instead of the network. So the
// whole way of a call is tested as it is (Dio, retries, sign-in, parsing), and
// nothing leaves the machine.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/core.dart';
import 'package:lunasea/database/models/external_module.dart';
import 'package:lunasea/database/models/indexer.dart';
import 'package:lunasea/database/models/log.dart';
import 'package:lunasea/database/models/notification.dart';
import 'package:lunasea/database/table.dart';
import 'package:lunasea/modules/tailarr_server.dart';
import 'package:lunasea/router/router.dart';

/// One call that reached the stand-in.
class Call {
  Call(this.method, this.uri);

  final String method;
  final Uri uri;
  final Map<String, String> headers = {};
  final List<int> _body = [];

  String get host => uri.host;
  String get path => uri.path;
  String get token => (headers['authorization'] ?? '').replaceFirst('Bearer ', '');
  Map<String, dynamic> get body =>
      json.decode(utf8.decode(_body)) as Map<String, dynamic>;

  @override
  String toString() => '$method $uri';
}

/// What the stand-in says to it.
class Answer {
  const Answer(this.status, this.body, {this.type = 'application/json'})
      : lines = null;

  Answer.json(Object body, [this.status = 200])
      : body = json.encode(body),
        type = 'application/json',
        lines = null;

  /// An answer that comes line by line, as the conversation's does.
  Answer.lines(Stream<Object> this.lines)
      : status = 200,
        body = '',
        type = 'application/x-ndjson';

  final Stream<Object>? lines;

  final int status;
  final String body;
  final String type;
}

class StandInServer extends HttpOverrides {
  StandInServer(this.answer);

  /// Throw a [SocketException] for a server that isn't there. A [Future] that
  /// never completes is a connection that hangs.
  FutureOr<Answer> Function(Call call) answer;

  final List<Call> calls = [];

  Iterable<Call> to(String path, [String method = 'GET']) =>
      calls.where((c) => c.path == path && c.method == method);

  @override
  HttpClient createHttpClient(SecurityContext? context) => _Client(this);
}

class _Client implements HttpClient {
  _Client(this.server);
  final StandInServer server;

  @override
  Duration idleTimeout = const Duration(seconds: 3);
  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _Request(server, Call(method, url));

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Headers implements HttpHeaders {
  _Headers(this.values);
  final Map<String, String> values;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name.toLowerCase()] = value.toString();

  @override
  void forEach(void Function(String name, List<String> values) action) =>
      values.forEach((key, value) => action(key, [value]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Request implements HttpClientRequest {
  _Request(this.server, this.call) : headers = _Headers(call.headers);
  final StandInServer server;
  final Call call;
  final _aborted = Completer<HttpClientResponse>();

  @override
  final HttpHeaders headers;
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.forEach(call._body.addAll);

  @override
  Future<HttpClientResponse> close() {
    server.calls.add(call);
    final answered = Future<Answer>.sync(() => server.answer(call))
        .then<HttpClientResponse>(_Response.new);
    return Future.any([answered, _aborted.future]);
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    if (!_aborted.isCompleted) {
      _aborted.completeError(const HttpException('aborted'));
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.answer);
  final Answer answer;

  @override
  int get statusCode => answer.status;
  @override
  String get reasonPhrase => '';
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  HttpHeaders get headers => _Headers({'content-type': answer.type});
  @override
  X509Certificate? get certificate => null;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      (answer.lines?.map(
                (line) => Uint8List.fromList(
                  utf8.encode(line is String ? line : '${json.encode(line)}\n'),
                ),
              ) ??
              Stream<List<int>>.value(
                Uint8List.fromList(utf8.encode(answer.body)),
              ))
          .listen(onData,
              onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

bool _registered = false;

/// The app's own database, in memory, with the profiles of this test. The first
/// one is switched on.
Future<void> openProfiles(Map<String, LunaProfile> profiles) async {
  if (!_registered) {
    LunaTable.register();
    _registered = true;
  }
  final none = Uint8List(0);
  await Hive.openBox<dynamic>('alerts', bytes: none);
  await Hive.openBox<dynamic>('chats', bytes: none);
  await Hive.openBox<LunaExternalModule>('external_modules', bytes: none);
  await Hive.openBox<LunaIndexer>('indexers', bytes: none);
  await Hive.openBox<LunaLog>('logs', bytes: none);
  await Hive.openBox<dynamic>('lunasea', bytes: none);
  await Hive.openBox<LunaNotification>('notifications', bytes: none);
  await Hive.openBox<LunaProfile>('profiles', bytes: none);
  for (final entry in profiles.entries) {
    await LunaBox.profiles.update(entry.key, entry.value);
  }
  await LunaSeaDatabase.ENABLED_PROFILE.update(profiles.keys.first);
}

LunaProfile serverProfile({
  String host = 'https://tailarr.example.ts.net',
  String token = '',
}) =>
    LunaProfile()
      ..tailarrServerEnabled = true
      ..tailarrServerHost = host
      ..serverAdminToken = token;

/// A page of the app in the frame it needs.
Widget appWith(TailarrServerState state, Widget page) =>
    ChangeNotifierProvider<TailarrServerState>.value(
      value: state,
      child: MaterialApp(navigatorKey: LunaRouter.navigator, home: page),
    );

/// Let answers arrive and pages be drawn. Not `pumpAndSettle`: the loader moves
/// for as long as it is there.
Future<void> settle(WidgetTester tester, [Duration time = Duration.zero]) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (time > Duration.zero) {
    for (var left = time.inMilliseconds; left > 0; left -= 250) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }
}

/// The app goes to the background, and comes back.
Future<void> awayAndBack(WidgetTester tester) async {
  final binding = tester.binding;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  await tester.pump();
  binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await settle(tester);
}
