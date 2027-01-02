import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

import 'package:lunasea/modules/chat/core/conversation.dart';
import 'package:lunasea/modules/chat/core/speaking.dart';
import 'package:lunasea/modules/chat/core/state.dart';
import 'package:lunasea/modules/voice/core/find_voice.dart';
import 'package:lunasea/modules/voice/core/loudness.dart';
import 'package:lunasea/modules/voice/core/voice_gate.dart';
import 'package:lunasea/modules/voice/core/line_voice.dart';
import 'package:lunasea/modules/voice/core/voice.dart';
import 'package:lunasea/modules/voice/core/voice_audio_io.dart';
import 'package:lunasea/modules/voice/core/voice_audio_probe.dart';
import 'package:lunasea/modules/voice/core/voice_credentials.dart';
import 'package:lunasea/system/logger.dart';
import 'package:lunasea/system/state.dart';

enum TalkPhase { off, opening, open }

/// Talking with Tailarr inside of the conversation: the microphone, the
/// speaker and the line between them. What is said there goes to [ChatState].
///
/// ⚠️ An open line costs money, also in silence. It's closed when the server
/// says so, when the person hangs up, when they leave the page, when another
/// conversation or profile comes, and when the app goes to the background.
class TalkState extends LunaModuleState implements ChatLine {
  TalkState(
    this._chat, {
    this.find = findLine,
    this.sound = VoiceAudioIO.new,
  });

  final ChatState _chat;

  /// Tests put their own in.
  Future<FoundVoice?> Function() find;
  VoiceAudioIO Function({int hears, int speaks}) sound;

  TalkPhase _phase = TalkPhase.off;
  TalkPhase get phase => _phase;

  /// What was understood last, or what the voice says right now. Not kept.
  String caption = '';
  bool captionIsMine = false;
  bool speaking = false;

  /// Of the person, or of the voice that answers.
  final Loudness loudness = Loudness();

  /// Nobody speaks, and then the line closes.
  DateTime? closesAt;

  /// Why there is no line any more, and whether opening it again can help.
  ({String text, bool again})? ended;

  LineVoice? _voice;
  VoiceAudioIO? _audio;
  Speaking? _speaking;
  StreamSubscription<VoiceEvent>? _listening;
  AppLifecycleListener? _lifecycle;
  DateTime? _openSince;

  /// After a break the line may open once by itself, and once more only after
  /// somebody spoke. Otherwise a phone on a table opens one after the other.
  bool _mayReopen = false;

  /// ⚠️ The phone has one sound for the whole app. An old one that is switched off
  /// after the new one began takes it away from that one, without any error. So
  /// switching on and off happens one after the other.
  Future<void> _sound = Future.value();

  Future<void> _inTurn(Future<void> Function() act) {
    final done = _sound.then(
      (_) => act().timeout(const Duration(seconds: 10)),
    );
    _sound = done.catchError((_) {});
    return done;
  }

  /// Counts up with every end, so what was still being opened is thrown away.
  int _life = 0;

  @override
  void reset() {
    _close();
    ended = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void forget() {
    ended = null;
    notifyListeners();
  }

  /// Open the line. False when this server has the voice of before instead,
  /// which has its own page.
  Future<bool> start() {
    _mayReopen = true;
    return _start();
  }

  Future<bool> _start() async {
    if (_phase != TalkPhase.off || !_chat.lineOpens(this)) return true;
    final life = ++_life;
    _phase = TalkPhase.opening;
    ended = null;
    caption = '';
    unawaited(_keepScreenOn(true));
    _lifecycle = AppLifecycleListener(
      onHide: () => _over('You left the app, so the line was closed.'),
    );
    notifyListeners();

    final found = await find();
    if (life != _life) return true;
    if (found == null) {
      _close();
      notifyListeners();
      return false;
    }
    final voice = found.voice;
    if (voice is! LineVoice) {
      _over(
        found.message,
        again: found.reason == VoiceUnavailableReason.unreachable ||
            found.reason == VoiceUnavailableReason.providerError,
      );
      return true;
    }
    final audio = _audio = sound(hears: voice.hears, speaks: voice.speaks);
    try {
      // Before the line: while the phone asks, nothing should cost money.
      if (!await audio.ensureMicPermission()) {
        if (life == _life) {
          _over('Tailarr may not use the microphone. Allow it in Settings.');
        }
        return true;
      }
      await _inTurn(() async {
        if (life == _life) await audio.startPlayback();
      });
      if (life != _life) return true;
      _voice = voice..before = _chat.before;
      audio.hum();
      await voice.open();
      if (life != _life) return true;
      // While the microphone starts, which takes a moment, too
      loudness.says(audio.ignite(), voice.speaks);
      _speaking = Speaking(rate: voice.speaks, onChange: _onSpeaking);
      _chat.lineOpened(this);
      _listening = voice.events.listen(_on);
      await _inTurn(() async {
        if (life == _life) {
          final gate = VoiceGate(voice.hears);
          await audio.captureInto((sound) {
            if (life == _life) loudness.hears(sound, voice.hears);
            final said = gate.pass(
              sound,
              answering: loudness.answers,
              deaf: audio.hearsItself,
            );
            if (said.isNotEmpty) voice.hear(said);
          });
        }
      });
      if (life != _life) return true;
    } on LineRefused catch (no) {
      if (life == _life) _over(no.text, again: no.again);
      return true;
    } catch (error, stack) {
      LunaLogger().error('The voice didn’t start', error, stack);
      if (life == _life) _over('The microphone or the speaker didn’t start.');
      return true;
    }
    _openSince = clock.now();
    _phase = TalkPhase.open;
    notifyListeners();
    return true;
  }

  /// The conversation isn't on the screen any more. Then nobody would see that
  /// the microphone is on, and nobody could hang up.
  void leave() {
    if (_phase == TalkPhase.off) return;
    _over('You left the conversation, so the line was closed.');
  }

  @override
  void hangUp() {
    _close();
    notifyListeners();
  }

  @override
  void write(String text, {String? after}) =>
      _voice?.write(text, after: after);

  @override
  void tap(String question, {required bool yes}) =>
      _voice?.tap(question, yes: yes);

  /// The person tapped while it talks: the rest of this answer isn't heard.
  void hush() {
    if (!speaking) return;
    _audio?.hush();
    _speaking?.hush();
    loudness.interrupted();
  }

  void _over(String text, {bool again = true}) {
    _close();
    ended = (text: text, again: again);
    notifyListeners();
  }

  /// Everything off. Safe to call at any time.
  void _close({ChatTurnState how = ChatTurnState.stopped}) {
    _life += 1;
    if (_phase != TalkPhase.off) unawaited(_keepScreenOn(false));
    _phase = TalkPhase.off;
    speaking = false;
    loudness.silence();
    caption = '';
    closesAt = null;
    _openSince = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    _speaking?.stop();
    _speaking = null;
    unawaited(_listening?.cancel());
    _listening = null;
    final audio = _audio;
    if (audio != null) _inTurn(audio.dispose).ignore();
    _audio = null;
    unawaited(_voice?.close());
    _voice = null;
    _chat.lineClosed(this, how);
  }

  /// Nobody touches a phone that they talk to. Without this it locks after half
  /// a minute, and that closes the line.
  static Future<void> _keepScreenOn(bool on) async {
    try {
      await kVoiceAudioChannel.invokeMethod<void>('keepScreenOn', on);
    } catch (_) {
      // Only the iPhone has it so far.
    }
  }

  void _on(VoiceEvent event) {
    switch (event) {
      case VoiceSound(:final sound):
        if (!(_audio?.feedPlayback(sound) ?? false)) return;
        _speaking?.played(sound);
        loudness.says(sound, _voice?.speaks ?? 24000);
      case VoiceHeard(:final text):
        _mayReopen = true;
        _caption(text, mine: true);
      case VoiceSays(:final text):
        _caption(text, mine: false);
      case VoiceQuiet(:final closesIn):
        closesAt = closesIn == null ? null : clock.now().add(closesIn);
        notifyListeners();
      case VoiceAsked():
        _chat.lineAsked(this, event.text, spoken: event.spoken);
      case VoiceAnswer(:final event):
        _chat.lineAnswered(this, event);
      case VoiceClosed():
        _onClosed(event);
      // Only the voice of before has them. This one just stops when somebody
      // speaks over it, and what was changed comes in the conversation.
      case VoiceInterrupted():
      case VoiceDone():
      case VoiceTool():
      case VoiceTrouble():
        break;
    }
  }

  void _caption(String text, {required bool mine}) {
    caption = captionIsMine == mine ? caption + text : text.trimLeft();
    captionIsMine = mine;
    closesAt = null;
    notifyListeners();
  }

  void _onSpeaking(bool now) {
    speaking = now;
    notifyListeners();
  }

  void _onClosed(VoiceClosed event) {
    // A phone that changes its network loses the line in the middle of a talk.
    // Then it opens a new one by itself. One that didn't last is no help.
    final lasted = clock.now().difference(_openSince ?? clock.now());
    final again = event.broke && _mayReopen && closesAt == null;
    _close(how: ChatTurnState.broke);
    if (again && lasted > const Duration(seconds: 10)) {
      _mayReopen = false;
      unawaited(_start());
      return;
    }
    ended = (text: event.text, again: event.again);
    notifyListeners();
  }
}
