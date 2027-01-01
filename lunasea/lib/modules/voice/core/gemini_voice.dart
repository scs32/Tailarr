/// Gemini's voice: Gemini Live <-> Tailarr MCP.
///
///   text/mic -> Gemini Live -> function_call -> Tailarr MCP (funnel, as person)
///                    ^                                    |
///                    +----------- FunctionResponse <------+
///                    +-> 24kHz PCM audio -> speaker
///
/// Pure Dart (no Flutter) so the standalone proof harness exercises the exact
/// shipped orchestration. The Flutter screen wraps this in a ChangeNotifier.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:lunasea/modules/voice/core/gemini_live_client.dart';
import 'package:lunasea/modules/voice/core/mcp_tool_proxy.dart';
import 'package:lunasea/modules/voice/core/voice.dart';

export 'package:lunasea/modules/voice/core/gemini_live_client.dart'
    show kDefaultLiveModel;

const String kVoiceSystemInstruction =
    'You are the voice of a household media server (Tailarr). Answer spoken '
    'questions about the server by calling the provided tools, then speak a '
    'short, natural summary of the result. Call `whoami` if you are unsure what '
    'you may do. Keep replies to one or two sentences. Never claim to have '
    'changed anything — these tools are read-only status/search tools.';

class GeminiVoice implements Voice {
  GeminiVoice({
    required this.apiKey,
    required this.mcpUrl,
    required this.mcpToken,
    this.model = kDefaultLiveModel,
    this.systemInstruction = kVoiceSystemInstruction,
    this.ephemeralToken,
  });

  final String apiKey;
  final String? ephemeralToken;
  final String mcpUrl;
  final String mcpToken;
  final String model;
  final String systemInstruction;

  late final TailarrMcp _mcp = TailarrMcp(url: mcpUrl, token: mcpToken);
  GeminiLiveClient? _client;
  List<McpTool> _tools = const [];

  final _events = StreamController<VoiceEvent>.broadcast();

  @override
  Stream<VoiceEvent> get events => _events.stream;

  @override
  int get hears => kMicSampleRate;
  @override
  int get speaks => kOutputSampleRate;

  /// Who the server says this person is. Known once it's open.
  String whoami = '';

  List<String> get exposedTools => [for (final t in _tools) t.name];

  /// Connect the MCP + open the Live session.
  @override
  Future<void> open() async {
    await _mcp.initialize();
    whoami = (await _mcp.callTool('whoami', {})).summary;
    _tools = await _mcp.listTools(readonlyOnly: true);
    final decls = [for (final t in _tools) toFunctionDeclaration(t)];

    final client = _client = GeminiLiveClient(
      apiKey: apiKey,
      ephemeralToken: ephemeralToken,
      model: model,
      systemInstruction: systemInstruction,
      functionDeclarations: decls,
      onToolCall: _handleToolCalls,
    );
    await client.connect();
    _pass(client.outputTranscript, VoiceSays.new);
    _pass(client.inputTranscript, VoiceHeard.new);
    _pass(client.turnComplete, (_) => const VoiceDone());
    _pass(client.audio, VoiceSound.new);
    _pass(client.interrupted, (_) => const VoiceInterrupted());
    _pass(client.errors, VoiceTrouble.new);
    _pass(client.closed, VoiceClosed.new);
  }

  void _pass<T>(Stream<T> from, VoiceEvent Function(T) as) =>
      from.listen((one) => _say(as(one)));

  void _say(VoiceEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  Future<List<LiveFunctionResponse>> _handleToolCalls(List<LiveFunctionCall> calls) async {
    final responses = <LiveFunctionResponse>[];
    for (final fc in calls) {
      _say(VoiceTool(fc.name, fc.args));
      final result = await _mcp.callTool(fc.name, fc.args);
      _say(
        VoiceTool(
          fc.name,
          fc.args,
          result: result.summary,
          isError: result.isError,
        ),
      );
      responses.add(LiveFunctionResponse(
        id: fc.id,
        name: fc.name,
        // Return BOTH the one-line summary and the full structured envelope —
        // Gemini reads titles/detail from `structured`, not just `result`.
        response: {'result': result.summary, 'structured': result.structured},
      ));
    }
    return responses;
  }

  /// Send a text turn and resolve with the full spoken answer once the turn
  /// completes. Used by the text lane and the proof harness.
  Future<String> driveTextTurn(String text, {Duration timeout = const Duration(seconds: 45)}) {
    final client = _client!;
    final buffer = StringBuffer();
    final completer = Completer<String>();
    late final StreamSubscription outSub;
    late final StreamSubscription doneSub;
    late final StreamSubscription errSub;
    void finish([Object? error]) {
      if (completer.isCompleted) return;
      outSub.cancel();
      doneSub.cancel();
      errSub.cancel();
      if (error != null) {
        completer.completeError(error);
      } else {
        completer.complete(buffer.toString().trim());
      }
    }

    outSub = client.outputTranscript.listen(buffer.write);
    doneSub = client.turnComplete.listen((_) => finish());
    errSub = client.errors.listen(finish);
    client.sendText(text);
    return completer.future.timeout(timeout, onTimeout: () {
      finish();
      return buffer.toString().trim();
    });
  }

  /// The answer arrives with the [events].
  @override
  void write(String text) => _client!.sendText(text);

  @override
  void hear(Uint8List sound) => _client!.sendAudioChunk(sound);

  @override
  Future<void> close() async {
    try {
      await _client?.close();
    } catch (_) {}
    _mcp.close();
    if (!_events.isClosed) await _events.close();
  }
}
