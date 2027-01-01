// An answer in pieces, and a WebSocket, through the embedded node's proxy.
// The proxy here does what the real one does (tailscale_embed, go/main.go): a
// tunnel passes on every byte, and a plain request's answer is collected.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:tailscale_embed/tailscale_embed.dart';
import 'package:tailscale_embed/tailscale_embed_io.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/database/models/profile.dart';
import 'package:lunasea/system/network/tailscale_retry.dart';
import 'package:lunasea/system/network/tunnel_client.dart';

import 'support/stand_in_server.dart' show openProfiles;

class _Proxy {
  _Proxy(this._server, this._target) {
    _server.listen(_serve);
  }

  static Future<_Proxy> start(int target) async =>
      _Proxy(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), target);

  final ServerSocket _server;
  final int _target;
  final List<String> asked = [];
  bool refuses = false;
  int get port => _server.port;

  void _serve(Socket client) {
    Socket? there;
    client.listen((bytes) async {
      if (there != null) return there!.add(bytes);
      final first = latin1.decode(bytes).split('\r\n').first;
      asked.add(first);
      if (refuses) {
        client.write('HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n');
        await client.close();
        return;
      }
      there = await Socket.connect(InternetAddress.loopbackIPv4, _target);
      if (!first.startsWith('CONNECT ')) {
        there!.add(bytes);
        final answer = await there!.expand((b) => b).toList();
        client.add(answer);
        await client.close();
        return;
      }
      client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      there!.listen(
        client.add,
        onDone: client.destroy,
        onError: (_) => client.destroy(),
      );
    }, onDone: () => there?.destroy(), onError: (_) => there?.destroy());
  }

  Future<void> close() => _server.close();
}

void main() {
  late HttpServer server;
  late _Proxy proxy;
  late HttpClient client;
  late StreamController<String> lines;
  final closed = <String>[];

  setUp(() async {
    await openProfiles({'Home': LunaProfile()});
    lines = StreamController<String>();
    closed.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        final line = await WebSocketTransformer.upgrade(request);
        line.listen((message) => line.add('You said $message'));
        return;
      }
      await request.drain<void>();
      final response = request.response
        ..bufferOutput = false
        ..headers.contentType = ContentType('application', 'x-ndjson');
      unawaited(
        response.done.then((_) {}, onError: (_) {}).whenComplete(
              () => closed.add(request.uri.path),
            ),
      );
      await response.addStream(lines.stream.map((l) => utf8.encode('$l\n')));
      await response.close();
    });
    proxy = await _Proxy.start(server.port);
    TailscaleEmbed.instance.configure(
      config: () => const TailscaleConfig(enabled: true, authKey: ''),
      backend: FakeTailscaleBackend(port: proxy.port),
    );
    await TailscaleEmbed.instance.start();
    TailscaleHttpOverrides.install();
    client = tunnelClient();
  });

  tearDown(() async {
    HttpOverrides.global = null;
    await Hive.close();
    client.close(force: true);
    unawaited(lines.close());
    await proxy.close();
    await server.close(force: true);
  });

  test('each line comes at once, before the answer is complete', () async {
    final chat = ChatClient.at('tailarr-gate');
    final events = StreamIterator(chat.send({'message': 'Hi'}));
    lines.add('{"event": "looking", "text": "Looking in the library"}');
    expect(await events.moveNext(), isTrue);
    expect((events.current as ChatLooking).text, 'Looking in the library');

    lines.add('{"event": "text", "text": "Hello."}');
    expect(await events.moveNext(), isTrue);
    expect((events.current as ChatText).text, 'Hello.');
    expect(proxy.asked, ['CONNECT tailarr-gate:80 HTTP/1.1']);
    await events.cancel();
  });

  test('a stopped answer closes the tunnel, too', () async {
    final chat = ChatClient.at('tailarr-gate');
    final events = StreamIterator(chat.send({'message': 'Hi'}));
    lines.add('{"event": "looking", "text": "Looking"}');
    await events.moveNext();
    await events.cancel();
    // It notices when it says the next thing.
    for (var i = 0; i < 40 && closed.isEmpty; i++) {
      lines.add('{"event": "wait"}');
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(closed, ['/self/ai/chat']);
  });

  test('a WebSocket opens and talks', () async {
    final line = await WebSocket.connect(
      'ws://tailarr-gate/self/ai/voice',
      customClient: client,
    );
    line.add('hello');
    expect(await line.first, 'You said hello');
    await line.close();
    expect(proxy.asked, ['CONNECT tailarr-gate:80 HTTP/1.1']);
  });

  test('a tunnel that doesn’t come up: nothing was sent', () async {
    proxy.refuses = true;
    final chat = ChatClient.at('tailarr-gate');
    await expectLater(
      chat.send({'message': 'Hi'}).toList(),
      throwsA(isA<ChatNotSent>()),
    );
    expect(
      neverReachedTheServer(
        DioException(
          requestOptions: RequestOptions(),
          error: 'Proxy failed to establish tunnel (HTTP/1.1 502 Bad Gateway)',
        ),
      ),
      isTrue,
    );
  });

  test('a server outside of the tailnet is asked directly', () async {
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:${server.port}/'),
    );
    lines.add('hello');
    final answer = await request.close();
    expect(await answer.transform(utf8.decoder).first, 'hello\n');
    expect(proxy.asked, isEmpty);
  });
}
