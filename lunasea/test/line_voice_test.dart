// The line to the server's own voice, against a small server on this machine
// that speaks as the real one does: messages, sound, and how it ends.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/modules/voice/core/line_voice.dart';
import 'package:lunasea/modules/voice/core/voice.dart';

void main() {
  late HttpServer server;
  late LineVoice voice;
  late List<dynamic> got;
  late Completer<WebSocket> connected;
  late Completer<int?> gone;

  /// What the server does with the first message.
  late void Function(WebSocket line) greet;

  void say(WebSocket line, Map<String, dynamic> event) =>
      line.add(jsonEncode(event));

  setUp(() async {
    got = [];
    connected = Completer();
    gone = Completer();
    greet = (line) => say(line, {'event': 'ready', 'quiet': 30, 'most': 600});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((call) async {
      if (call.uri.path != '/self/ai/voice') {
        call.response.statusCode = 404;
        return call.response.close();
      }
      final line = await WebSocketTransformer.upgrade(call);
      connected.complete(line);
      line.listen((message) {
        got.add(message is String ? jsonDecode(message) : message);
        if (got.length == 1) greet(line);
        if (message == '{"do":"close"}') {
          say(line, {'event': 'closed', 'why': 'asked', 'text': ''});
          line.close(1000);
        }
      }, onDone: () => gone.complete(line.closeCode));
    });
    voice = LineVoice(
      'ws://127.0.0.1:${server.port}/self/ai/voice',
      patience: const Duration(seconds: 2),
    );
  });

  tearDown(() async {
    await voice.close();
    await server.close(force: true);
  });

  /// Everything that the voice says while [what] happens.
  Future<List<VoiceEvent>> during(FutureOr<void> Function() what) async {
    final said = <VoiceEvent>[];
    final listening = voice.events.listen(said.add);
    await what();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await listening.cancel();
    return said;
  }

  test('begins with what was said before', () async {
    voice.before = {
      'said': [
        {'who': 'you', 'text': 'Hello'},
      ],
      'after': 'a1',
    };
    await voice.open();
    expect(got.single, {
      'do': 'start',
      'version': 1,
      'said': [
        {'who': 'you', 'text': 'Hello'},
      ],
      'after': 'a1',
    });
  });

  test('carries sound both ways', () async {
    await voice.open();
    final said = await during(() async {
      voice.hear(Uint8List.fromList([1, 2, 3, 4]));
      (await connected.future).add([5, 6]);
    });
    expect(got.last, [1, 2, 3, 4]);
    expect((said.single as VoiceSound).sound, [5, 6]);
  });

  test('a tap names its question, and a message is sent as it is', () async {
    await voice.open();
    await during(() {
      voice.tap('yes-1', yes: true);
      voice.write('Sintel, please');
      voice.write('Yes', after: 'a1');
    });
    expect(got.skip(1), [
      {'do': 'tap', 'question': 'yes-1', 'yes': true},
      {'do': 'write', 'message': 'Sintel, please'},
      {'do': 'write', 'message': 'Yes', 'after': 'a1'},
    ]);
  });

  test('tells everything that the server says', () async {
    await voice.open();
    final line = await connected.future;
    final said = await during(() {
      say(line, {'event': 'heard', 'text': 'Can we'});
      say(line, {'event': 'asked', 'text': 'Can we?', 'by': 'voice'});
      say(line, {'event': 'text', 'text': 'Yes'});
      say(line, {'event': 'something-new'});
      line.add('not even a message');
      say(line, {'event': 'done', 'text': 'Requested it.'});
      say(line, {'event': 'end', 'answer': 'a1', 'complete': true});
      say(line, {'event': 'asked', 'by': 'tap', 'question': 'q', 'yes': true});
      say(line, {'event': 'says', 'text': 'Sure'});
      say(line, {'event': 'hush'});
      say(line, {'event': 'quiet', 'closes_in': 10});
      say(line, {'event': 'quiet', 'closes_in': null});
    });
    expect(
      [
        for (final one in said)
          switch (one) {
            VoiceHeard() => 'heard ${one.text}',
            VoiceSays() => 'says ${one.text}',
            VoiceAsked() => 'asked ${one.text} ${one.spoken}',
            VoiceAnswer(event: ChatText(:final text)) => 'text $text',
            VoiceAnswer(event: ChatDone(:final text)) => 'done $text',
            VoiceAnswer(event: ChatEnd(:final answer)) => 'end $answer',
            VoiceInterrupted() => 'hush',
            VoiceQuiet() => 'quiet ${one.closesIn?.inSeconds}',
            _ => '$one',
          },
      ],
      [
        'heard Can we',
        'asked Can we? true',
        'text Yes',
        'done Requested it.',
        'end a1',
        'asked  false',
        'says Sure',
        'hush',
        'quiet 10',
        'quiet null',
      ],
    );
  });

  test('says why the server closed it, and nothing after that', () async {
    await voice.open();
    final line = await connected.future;
    final said = await during(() {
      say(line, {
        'event': 'closed',
        'why': 'money',
        'text': 'This month’s money is used up.',
        'again': false,
      });
      line.close(1000);
    });
    final closed = said.single as VoiceClosed;
    expect(closed.why, 'money');
    expect(closed.text, 'This month’s money is used up.');
    expect(closed.again, isFalse);
    expect(closed.broke, isFalse);
  });

  test('a line that is only gone broke off', () async {
    await voice.open();
    final line = await connected.future;
    final said = await during(line.close);
    final closed = said.single as VoiceClosed;
    expect(closed.broke, isTrue);
    expect(closed.again, isTrue);
  });

  Future<LineRefused> refused() async {
    try {
      await voice.open();
    } on LineRefused catch (no) {
      return no;
    }
    fail('it opened');
  }

  test('a no at the beginning has the server’s words', () async {
    greet = (line) {
      say(line, {
        'event': 'closed',
        'why': 'not_allowed',
        'text': 'Ask Alex for AI access.',
        'again': false,
      });
      line.close(1000);
    };
    final no = await refused();
    expect(no.text, 'Ask Alex for AI access.');
    expect(no.again, isFalse);
  });

  test('an older gateway has no line', () async {
    voice = LineVoice('ws://127.0.0.1:${server.port}/elsewhere');
    expect((await refused()).text, 'The line to your server didn’t open.');
  });

  test('a server that says nothing is hung up', () async {
    greet = (_) {};
    expect((await refused()).again, isTrue);
    await gone.future.timeout(const Duration(seconds: 2));
  });

  test('hanging up tells the server, and waits for its goodbye', () async {
    await voice.open();
    final said = await during(voice.close);
    expect(got.last, {'do': 'close'});
    expect(await gone.future, 1000);
    expect(said, isEmpty, reason: 'who hangs up needs no message');
    voice.hear(Uint8List(2));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(got.last, {'do': 'close'});
  });

  test('hanging up while it still opens leaves no line open', () async {
    final opening = refused();
    await voice.close();
    await opening;
    await gone.future.timeout(const Duration(seconds: 2));
    expect(got, isEmpty);
  });
}
