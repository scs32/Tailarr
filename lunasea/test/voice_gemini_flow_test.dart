// Today's voice from end to end: the server's answer, the tools, and Gemini's
// socket, each a stand-in on this machine. It passed before the voice became
// one of several, word for word, and it has to go on passing.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/database/models/profile.dart';
import 'package:lunasea/modules/voice/core/gemini_live_client.dart';
import 'package:lunasea/modules/voice/core/state.dart';

import 'support/stand_in_server.dart' show openProfiles;

/// Every connection of the app ends here, whatever it was meant for.
class _Here extends HttpOverrides {
  _Here(this.port);
  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory =
            (_, __, ___) => Socket.startConnect('127.0.0.1', port);
}

class _House {
  late final HttpServer _server;

  /// Everything that was asked, in its order.
  final List<String> asked = [];
  Map<String, dynamic> session = {
    'ok': true,
    'model': 'gemini-test',
    'api_version': 'v1beta',
    'auth': {
      'type': 'ephemeral_token',
      'value': 'short-lived',
      'expires_at': '2027-01-01T00:00:00Z',
    },
    'mcp_url': 'http://tailarr-mcp.example.ts.net:8100/mcp',
  };

  /// What came over Gemini's socket, and the socket itself.
  final List<Map<String, dynamic>> heard = [];
  WebSocket? gemini;

  Future<int> open() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_serve);
    return _server.port;
  }

  Future<void> close() => _server.close(force: true);

  void says(Map<String, dynamic> message) => gemini!.add(jsonEncode(message));

  Future<void> _serve(HttpRequest request) async {
    final host = request.headers.host ?? '';
    final path = request.uri.path;
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = gemini = await WebSocketTransformer.upgrade(request);
      socket.listen((message) {
        final said = jsonDecode(message as String) as Map<String, dynamic>;
        heard.add(said);
        if (said.containsKey('setup')) says({'setupComplete': {}});
      });
      return;
    }
    final body = await utf8.decodeStream(request);
    final sent = body.isEmpty ? null : jsonDecode(body) as Map<String, dynamic>;
    final method = sent?['method'] ?? sent?['do'] ?? '';
    final tool = (sent?['params'] as Map?)?['name'] ?? '';
    asked.add('$host$path $method $tool'.trim());
    final answer = switch ('$path $method') {
      '/self/ai/session ' => session,
      '/self/ai token' => {'ok': true, 'token': 'tailarr-mcp-test'},
      '/mcp initialize' => {'result': <String, dynamic>{}},
      '/mcp tools/list' => {
          'result': {
            'tools': [
              {
                'name': 'search_library',
                'description': 'Search',
                'inputSchema': {
                  'type': 'object',
                  'additionalProperties': false,
                  'properties': {
                    'query': {'type': 'string'},
                  },
                },
              },
              {'name': 'submit_request', 'description': 'Changes something'},
            ],
          },
        },
      '/mcp tools/call' => {
          'result': {
            'content': [
              {
                'type': 'text',
                'text': tool == 'whoami' ? 'Alex' : 'Found The Example',
              },
            ],
            'structuredContent': {'titles': 1},
          },
        },
      _ => {'error': 'not found'},
    };
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(answer));
    await request.response.close();
  }
}

void main() {
  late _House house;
  late VoiceAssistantState state;

  setUp(() async {
    await openProfiles({'Home': LunaProfile()});
    house = _House();
    final port = await house.open();
    HttpOverrides.global = _Here(port);
    openGeminiSocket = (url) {
      house.asked.add(url);
      return WebSocket.connect('ws://127.0.0.1:$port/gemini');
    };
    state = VoiceAssistantState();
  });

  tearDown(() async {
    state.reset();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await house.close();
    HttpOverrides.global = null;
    openGeminiSocket = WebSocket.connect;
    await Hive.close();
  });

  Future<void> until(bool Function() there) async {
    for (var i = 0; i < 200 && !there(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(there(), isTrue, reason: 'it never came: ${house.asked}');
  }

  List<(VoiceRole, String, bool)> lines() =>
      [for (final m in state.messages) (m.role, m.text, m.isError)];

  test('a question, a tool, and the answer', () async {
    await state.sendText(' Do we have The Example? ');
    expect(house.asked, [
      'tailarr-gate/self/ai/session',
      'tailarr-gate/self/ai token',
      'tailarr-mcp.example.ts.net/mcp initialize',
      'tailarr-mcp.example.ts.net/mcp tools/call whoami',
      'tailarr-mcp.example.ts.net/mcp tools/list',
      'wss://generativelanguage.googleapis.com/ws/'
          'google.ai.generativelanguage.v1beta.GenerativeService.'
          'BidiGenerateContentConstrained?access_token=short-lived',
    ]);
    await until(() => house.heard.length == 2);
    final setup = house.heard.first['setup'] as Map;
    expect(setup['model'], 'models/gemini-test');
    expect(setup['tools'], [
      {
        'functionDeclarations': [
          {
            'name': 'search_library',
            'description': 'Search',
            'parameters': {
              'type': 'object',
              'properties': {
                'query': {'type': 'string'},
              },
            },
          },
        ],
      },
    ]);
    expect(house.heard.last, {
      'clientContent': {
        'turns': [
          {
            'role': 'user',
            'parts': [
              {'text': 'Do we have The Example?'},
            ],
          },
        ],
        'turnComplete': true,
      },
    });
    expect(state.turnInProgress, isTrue);

    house.says({
      'toolCall': {
        'functionCalls': [
          {
            'id': 'c1',
            'name': 'search_library',
            'args': {'query': 'The Example'},
          },
        ],
      },
    });
    await until(() => house.heard.length == 3);
    expect(house.heard.last, {
      'toolResponse': {
        'functionResponses': [
          {
            'id': 'c1',
            'name': 'search_library',
            'response': {
              'result': 'Found The Example',
              'structured': {'titles': 1},
            },
          },
        ],
      },
    });

    for (final text in ['Yes, ', 'it’s here.']) {
      house.says({
        'serverContent': {
          'outputTranscription': {'text': text},
        },
      });
    }
    house.says({
      'serverContent': {'turnComplete': true},
    });
    await until(() => !state.turnInProgress);
    expect(lines(), [
      (
        VoiceRole.system,
        'Connecting to Gemini Live and the Tailarr MCP…',
        false,
      ),
      (VoiceRole.system, 'Connected as: Alex', false),
      (VoiceRole.system, 'Tools available: search_library', false),
      (VoiceRole.user, 'Do we have The Example?', false),
      (VoiceRole.assistant, '', false),
      (
        VoiceRole.tool,
        'search_library({query: The Example}) → Found The Example',
        false,
      ),
      (VoiceRole.assistant, 'Yes, it’s here.', false),
    ]);
    expect(state.status, VoiceConnectionStatus.ready);
    expect(state.exposedTools, ['search_library']);
  });

  test('a lost connection is said, and the next question opens a new one',
      () async {
    await state.sendText('Hello');
    await until(() => house.heard.length == 2);
    await house.gemini!.close();
    await until(() => state.status == VoiceConnectionStatus.idle);
    expect(lines().last, (
      VoiceRole.system,
      'The assistant connection dropped. Tap the mic to reconnect.',
      true,
    ));
    expect(state.turnInProgress, isFalse);

    house.asked.clear();
    await state.sendText('Hello again');
    expect(state.status, VoiceConnectionStatus.ready);
    expect(house.asked.take(2), [
      'tailarr-gate/self/ai/session',
      // The key for the tools is kept, so none is made for each connection.
      'tailarr-mcp.example.ts.net/mcp initialize',
    ]);
  });

  test('a person without AI reads whom to ask', () async {
    house.session = {
      'ok': false,
      'error': 'Ask your admin to enable AI access for you.',
    };
    await state.sendText('Hello');
    expect(state.status, VoiceConnectionStatus.error);
    expect(lines(), [
      (
        VoiceRole.system,
        'AI access isn\'t enabled for you. Ask your admin to turn on AI access '
            '(the AI badge) for this device.',
        true,
      ),
    ]);
    expect(house.asked, ['tailarr-gate/self/ai/session']);
  });
}
