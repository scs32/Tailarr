import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/modules/voice/core/voice.dart';
import 'package:lunasea/system/network/tunnel_client.dart';

/// The line didn't open, or the server said no. [text] is for the person.
class LineRefused implements Exception {
  const LineRefused(this.text, {this.again = true});
  final String text;

  /// Trying again can help.
  final bool again;
}

/// The server's own voice: a WebSocket to the gateway with sound both ways, and
/// the events of the typed conversation beside it. The server talks to the AI,
/// so there is no key here.
///
/// ⚠️ An open line costs money, also in silence. The server closes it after a
/// pause, and the app whenever nobody can be talking any more.
class LineVoice implements Voice {
  LineVoice(this.url, {this.patience = const Duration(seconds: 15)});

  final String url;

  /// How long the opening may take.
  final Duration patience;

  /// What was said before, for the server. Set it before [open].
  Map<String, dynamic> before = const {'said': []};

  static const _closing = Duration(seconds: 5);

  final _events = StreamController<VoiceEvent>();
  final _ready = Completer<void>();
  final _gone = Completer<void>();
  WebSocket? _socket;

  /// ⚠️ A socket that was closed still calls itself open, and the next word to
  /// it throws. So this says whether anything can be sent.
  bool _open = false;
  bool _closed = false;

  @override
  int get hears => 24000;
  @override
  int get speaks => 24000;

  /// Everything from the opening on, also when nobody listens yet.
  @override
  Stream<VoiceEvent> get events => _events.stream;

  @override
  Future<void> open() async {
    final connecting = WebSocket.connect(url, customClient: tunnelClient());
    try {
      final socket = await connecting.timeout(patience);
      // Hung up meanwhile.
      if (_closed) throw const LineRefused('');
      _socket = socket;
      _open = true;
      // Without an answer to a ping the socket closes by itself.
      socket.pingInterval = const Duration(seconds: 5);
      socket.listen(_take, onDone: _done, onError: (_) {});
      _send({'do': 'start', 'version': 1, ...before});
      await _ready.future.timeout(patience);
    } catch (error) {
      _open = false;
      // Also one that comes too late is closed: it would cost money.
      unawaited(connecting.then((late) => late.close()).catchError((_) {}));
      if (error is LineRefused) rethrow;
      throw const LineRefused('The line to your server didn’t open.');
    }
  }

  void _send(Map<String, dynamic> message) => _add(jsonEncode(message));

  void _add(Object message) {
    if (_open) _socket!.add(message);
  }

  void _say(VoiceEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  void _take(dynamic message) {
    if (message is List<int>) {
      return _say(VoiceSound(Uint8List.fromList(message)));
    }
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(message as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    String text(String key) => json[key]?.toString() ?? '';
    switch (json['event']) {
      case 'ready':
        if (!_ready.isCompleted) _ready.complete();
      case 'heard':
        _say(VoiceHeard(text('text')));
      case 'says':
        _say(VoiceSays(text('text')));
      case 'hush':
        _say(const VoiceInterrupted());
      case 'quiet':
        final seconds = num.tryParse(text('closes_in'));
        _say(
          VoiceQuiet(seconds == null ? null : Duration(seconds: seconds.ceil())),
        );
      case 'asked':
        _say(VoiceAsked(text('text'), spoken: json['by'] == 'voice'));
      case 'closed':
        _end(text('why'), text('text'), again: json['again'] != false);
      default:
        final event = ChatEvent.fromJson(json);
        if (event != null) _say(VoiceAnswer(event));
    }
  }

  void _done() => _end('broke', 'The line broke off.', broke: true);

  void _end(
    String why,
    String text, {
    bool again = true,
    bool broke = false,
  }) {
    if (_gone.isCompleted) return;
    _gone.complete();
    _open = false;
    unawaited(_socket?.close());
    if (!_ready.isCompleted) {
      return _ready.completeError(LineRefused(text, again: again));
    }
    if (!_closed) {
      _say(VoiceClosed(why, text: text, again: again, broke: broke));
    }
  }

  @override
  void hear(Uint8List sound) => _add(sound);

  /// [after] names the answer whose questions the person sees. ⚠️ Without it a
  /// typed yes reaches none, so it must not name one that isn't on the page.
  @override
  void write(String text, {String? after}) =>
      _send({
        'do': 'write',
        'message': text,
        if (after != null) 'after': after,
      });

  /// A button of a question, as in the typed conversation.
  void tap(String question, {required bool yes}) =>
      _send({'do': 'tap', 'question': question, 'yes': yes});

  /// Nothing of it is heard any more from here on. The server gets a little
  /// time to say goodbye, so it knows that the line wasn't lost.
  @override
  Future<void> close() async {
    if (_closed) return;
    final goodbye = _open;
    _send({'do': 'close'});
    _closed = true;
    _open = false;
    if (goodbye) {
      await _gone.future.timeout(_closing, onTimeout: () {});
    }
    await _socket?.close().timeout(_closing, onTimeout: () {});
    if (!_events.isClosed) unawaited(_events.close());
  }
}
