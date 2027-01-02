// A made-up line to the server and a made-up sound, for the tests on this
// machine and for the pictures in the simulator. No microphone, no server.
import 'dart:async';
import 'dart:typed_data';

import 'package:lunasea/api/chat/chat.dart';
import 'package:lunasea/modules/voice/core/line_voice.dart';
import 'package:lunasea/modules/voice/core/voice.dart';
import 'package:lunasea/modules/voice/core/voice_audio_io.dart';

class Line implements LineVoice {
  final _events = StreamController<VoiceEvent>();
  final List<String> sent = [];
  final List<Uint8List> heard = [];
  Completer<void>? opening;
  bool opened = false;
  bool closed = false;

  @override
  Map<String, dynamic> before = const {};
  @override
  String get url => '';
  @override
  Duration get patience => Duration.zero;
  @override
  int get hears => 24000;
  @override
  int get speaks => 24000;
  @override
  Stream<VoiceEvent> get events => _events.stream;
  @override
  Future<void> open() async {
    opened = true;
    await opening?.future;
  }

  @override
  void hear(Uint8List sound) => heard.add(sound);
  @override
  void write(String text, {String? after}) =>
      sent.add('write $text${after == null ? '' : ' after $after'}');
  @override
  void tap(String question, {required bool yes}) =>
      sent.add('tap $question $yes');
  @override
  Future<void> close() async => closed = true;

  void say(VoiceEvent event) => _events.add(event);
  void asked(String text) => say(VoiceAsked(text, spoken: true));
  void arrived() => say(const VoiceAsked('', spoken: false));
  void text(String text) => say(VoiceAnswer(ChatText(text)));
  void end(String id, {bool whole = true}) =>
      say(VoiceAnswer(ChatEnd(id, complete: whole)));
  void asks(String id, {bool onlyButton = false}) => say(
        VoiceAnswer(
          ChatAsks.fromJson({
            'id': id,
            'text': 'Ready to request $id. Shall I?',
            'expires_in': 300,
            'only_button': onlyButton,
            'buttons': [
              {'text': 'Yes', 'yes': true},
              {'text': 'No', 'yes': false},
            ],
          }),
        ),
      );
}

class Sound extends VoiceAudioIO {
  Sound({super.hears, super.speaks});

  static bool allowed = true;
  static Completer<void>? asking;
  static Completer<void>? starting;
  static Completer<void>? ending;

  /// What happened to the one sound of the phone, in this order.
  static final List<String> order = [];
  final List<Uint8List> played = [];
  void Function(Uint8List)? microphone;
  bool off = true;

  @override
  Future<bool> ensureMicPermission() async {
    await asking?.future;
    return allowed;
  }

  @override
  Future<void> startPlayback() async {
    order.add('starts');
    await starting?.future;
    off = false;
  }

  @override
  Future<void> captureInto(void Function(Uint8List pcm16) onChunk) async =>
      microphone = onChunk;
  @override
  bool get isPlaybackReady => true;
  @override
  bool feedPlayback(Uint8List pcm24) {
    final plays = super.feedPlayback(pcm24);
    if (plays) played.add(pcm24);
    return plays;
  }

  /// How much the player got, and whether the sound for the open line was played.
  int heard = 0;
  bool ignited = false;
  @override
  void toPlayer(Uint8List sound) => heard += sound.length;
  @override
  Uint8List ignite() {
    ignited = true;
    return super.ignite();
  }

  @override
  Future<void> dispose() async {
    off = true;
    flushPlayback();
    await ending?.future;
    order.add('off');
  }
}

/// [ms] milliseconds of a loud tone, or of silence.
Uint8List tone(int ms, {bool loud = true}) => Uint8List.sublistView(
      Int16List(24 * ms)..fillRange(0, 24 * ms, loud ? 9000 : 0),
    );
