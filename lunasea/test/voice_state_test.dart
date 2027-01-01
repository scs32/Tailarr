// What happens around a voice, whichever it is: the microphone, the speaker,
// the lines on the screen, a lost connection, another profile.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:lunasea/database/models/profile.dart';
import 'package:lunasea/modules/voice/core/find_voice.dart';
import 'package:lunasea/modules/voice/core/state.dart';
import 'package:lunasea/modules/voice/core/voice.dart';
import 'package:lunasea/modules/voice/core/voice_audio_io.dart';
import 'package:lunasea/modules/voice/widgets/assistant_view.dart';
import 'package:lunasea/modules/voice/widgets/voice_nebula.dart';
import 'package:lunasea/system/state.dart';
import 'package:provider/provider.dart';

import 'support/hum.dart';
import 'support/stand_in_server.dart' show openProfiles;

class _Voice implements Voice {
  final _events = StreamController<VoiceEvent>.broadcast(sync: true);
  final List<Uint8List> heard = [];
  final List<String> read = [];
  Completer<void>? opening;
  bool closed = false;

  @override
  int get hears => 24000;
  @override
  int get speaks => 48000;
  @override
  Future<void> open() async => opening?.future;
  @override
  Stream<VoiceEvent> get events => _events.stream;
  @override
  void hear(Uint8List sound) => heard.add(sound);
  @override
  void write(String text) => read.add(text);
  @override
  Future<void> close() async => closed = true;

  void says(VoiceEvent event) => _events.add(event);
}

class _Sound extends VoiceAudioIO {
  _Sound({super.hears, super.speaks});

  final List<int> played = [];
  void Function(Uint8List)? microphone;
  bool stopped = false;

  @override
  Future<bool> ensureMicPermission() async => true;
  @override
  Future<void> startPlayback() async {}
  @override
  Future<void> captureInto(void Function(Uint8List pcm16) onChunk) async =>
      microphone = onChunk;
  @override
  bool get isPlaybackReady => true;
  @override
  void toPlayer(Uint8List sound) => played.addAll(sound);
  @override
  Future<void> stop() async {
    flushPlayback();
    stopped = true;
  }

  @override
  Future<void> dispose() => stop();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Voice voice;
  late _Sound sound;
  late VoiceAssistantState state;
  late List<String?> keys;

  setUp(() async {
    await openProfiles({'Home': LunaProfile()});
    voice = _Voice();
    keys = [];
    state = VoiceAssistantState(
      find: ({toolsToken}) async {
        keys.add(toolsToken);
        return FoundVoice(voice, toolsToken: 'key');
      },
      sound: ({hears = 0, speaks = 0}) =>
          sound = _Sound(hears: hears, speaks: speaks),
    );
  });

  tearDown(() async {
    state.reset();
    await Hive.close();
  });

  Future<void> settled() => Future<void>.delayed(Duration.zero);

  test('the microphone and the speaker run as the voice wants them', () async {
    await state.startVoice();
    expect(state.activity, VoiceActivity.listening);
    expect((sound.hears, sound.speaks), (24000, 48000));
    // 24,000 samples a second, so 480 of them are 20 milliseconds.
    // One alone is no voice.
    sound.microphone!(hum(0.2));
    sound.microphone!(hum(0.2));
    expect(voice.heard.single, everyElement(0));
    for (var i = 0; i < 10; i++) {
      sound.microphone!(hum(0.2));
    }
    expect(voice.heard.expand((piece) => piece), contains(isNot(0)));
    expect(VoiceAudioIO.micConfigAt(24000).toMap(), {
      ...VoiceAudioIO.micConfig.toMap(),
      'sampleRate': 24000,
    });
  });

  test('it knows how loud the microphone and the answer are, and when it’s off',
      () async {
    await state.startVoice();
    expect(state.loudness.now, 0.0);
    sound.microphone!(hum(0.001));
    sound.microphone!(hum(0.1));
    expect(state.loudness.now, greaterThan(0.5));
    await state.stopVoice();
    expect(state.loudness.now, 0.0);

    await state.startVoice();
    voice.says(VoiceSound(Uint8List.fromList([
      for (var i = 0; i < 200; i++) ...hum(0.3),
    ])));
    expect(state.loudness.now, greaterThan(0.5));
    voice.says(const VoiceInterrupted());
    expect(state.loudness.now, 0.0);
    sound.microphone!(hum(0.1));
    state.reset();
    expect(state.loudness.now, 0.0);
  });

  test('it speaks, it’s interrupted, it’s done', () async {
    await state.startVoice();
    voice.says(const VoiceHeard('Do we '));
    voice.says(const VoiceHeard('have it?'));
    voice.says(const VoiceTool('search', {}));
    expect(state.activity, VoiceActivity.thinking);
    voice.says(const VoiceTool('search', {}, result: 'Found'));
    voice.says(VoiceSound(Uint8List.fromList([7])));
    voice.says(const VoiceSays('Yes.'));
    expect(state.activity, VoiceActivity.speaking);
    expect(sound.played, [7]);
    voice.says(const VoiceInterrupted());
    expect(state.activity, VoiceActivity.listening);
    expect(sound.flushesByCause, {VoiceFlushCause.bargeIn: 1});
    voice.says(VoiceSound(Uint8List.fromList([8])));
    voice.says(const VoiceDone());
    expect(state.activity, VoiceActivity.listening);
    expect([
      for (final m in state.messages.skip(2)) (m.role, m.text),
    ], [
      (VoiceRole.user, 'Do we have it?'),
      (VoiceRole.tool, 'search({}) → Found'),
      (VoiceRole.assistant, 'Yes.'),
    ]);
  });

  test('its own voice never goes out, and a tap ends the answer', () async {
    await state.startVoice();
    Uint8List loud(int ms) => Uint8List.sublistView(
      Int16List.fromList([
        for (var i = 0; i < 16 * ms; i++) (i % 107 - 53) * 60,
      ]),
    );
    sound.microphone!(loud(400));
    expect(voice.heard.expand((s) => s).any((byte) => byte != 0), isTrue);
    voice.heard.clear();
    voice.says(VoiceSound(loud(2000)));
    sound.microphone!(loud(1000));
    expect(voice.heard, isNotEmpty);
    expect(voice.heard.expand((s) => s).any((byte) => byte != 0), isFalse);

    final played = sound.played.length;
    state.hush();
    expect(state.activity, VoiceActivity.listening);
    voice.says(VoiceSound(loud(500)));
    expect(sound.played.length, played);
    expect(state.activity, VoiceActivity.listening);
    voice.says(const VoiceDone());
    voice.says(VoiceSound(loud(100)));
    expect(sound.played.length, greaterThan(played));
    await state.stopVoice();
  });

  test('without the microphone nothing is played', () async {
    await state.sendText('Hello');
    expect(voice.read, ['Hello']);
    voice.says(VoiceSound(Uint8List.fromList([7])));
    expect(state.activity, VoiceActivity.idle);
  });

  test('a line that closed by itself turns the microphone off', () async {
    await state.startVoice();
    voice.says(const VoiceClosed('gone'));
    await settled();
    await settled();
    expect(sound.stopped, isTrue);
    expect(state.voiceActive, isFalse);
    expect(state.status, VoiceConnectionStatus.idle);
    expect(state.messages.last.isError, isTrue);
    expect(voice.closed, isTrue);
  });

  test('the key for the tools is kept for the next time', () async {
    await state.ensureConnected();
    voice.says(const VoiceClosed('gone'));
    await settled();
    await settled();
    await state.ensureConnected();
    expect(keys, [null, 'key']);
  });

  test('a line that is still being opened at a reset is thrown away',
      () async {
    voice.opening = Completer<void>();
    final connecting = state.ensureConnected();
    await settled();
    state.reset();
    voice.opening!.complete();
    await connecting;
    expect(voice.closed, isTrue);
    expect(state.status, VoiceConnectionStatus.idle);
    expect(state.messages, isEmpty);
  });

  testWidgets('another profile begins anew, with a key of its own',
      (tester) async {
    await state.sendText('Something at home');
    await tester.pumpWidget(
      LunaState.providers(
        child: ChangeNotifierProvider<VoiceAssistantState>.value(
          value: state,
          child: const SizedBox(key: Key('here')),
        ),
      ),
    );
    LunaState.reset(tester.element(find.byKey(const Key('here'))));
    await tester.pump();
    expect(voice.closed, isTrue);
    expect(state.messages, isEmpty);
    await state.ensureConnected();
    expect(keys, [null, null]);
  });

  testWidgets('the page with this voice has the cloud while it’s on',
      (tester) async {
    // Made in here, so that it waits by the clock of this test.
    final state = VoiceAssistantState(
      find: ({toolsToken}) async => FoundVoice(voice),
      sound: ({hears = 0, speaks = 0}) => _Sound(),
    );
    await tester.pumpWidget(
      LunaState.providers(
        child: ChangeNotifierProvider<VoiceAssistantState>.value(
          value: state,
          child: MaterialApp(
            home: Scaffold(
              body: AssistantView(scrollController: ScrollController()),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(VoiceNebula), findsNothing);
    unawaited(state.startVoice());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(VoiceNebula), findsOneWidget);
    unawaited(state.stopVoice());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(VoiceNebula), findsNothing);
  });
}
