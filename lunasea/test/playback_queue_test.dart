// An interruption really ends an answer, and the phone never answers itself.
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/modules/voice/core/playback_queue.dart';
import 'package:lunasea/modules/voice/core/voice_audio_io.dart';
import 'package:lunasea/modules/voice/core/voice_gate.dart';

const _rate = 24000;

/// The answer: a loud tone. Or nothing at all.
Uint8List _seconds(num s, {int loud = 9000}) => Uint8List.sublistView(
  Int16List((_rate * s).round())..fillRange(0, (_rate * s).round(), loud),
);

class _Audio extends VoiceAudioIO {
  int played = 0;

  @override
  bool get isPlaybackReady => true;
  @override
  void toPlayer(Uint8List sound) => played += sound.length;

  double get seconds => played / 2 / _rate;
}

void main() {
  test('the player gets the next moment, and in the end all of it', () {
    fakeAsync((async) {
      var out = 0;
      final queue = PlaybackQueue(rate: _rate, play: (s) => out += s.length);
      queue.add(_seconds(5)); // all at once, as it arrives
      expect(out / 2 / _rate, inInclusiveRange(0.3, 0.45));
      for (var i = 1; i <= 46; i++) {
        async.elapse(const Duration(milliseconds: 100));
        // Never late, or the voice stutters, and never far ahead.
        expect(out / 2 / _rate - i / 10, inInclusiveRange(0.2, 0.45));
      }
      async.elapse(const Duration(seconds: 1));
      expect(out, _seconds(5).length);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('somebody speaks over it: what waits is never heard', () {
    fakeAsync((async) {
      final audio = _Audio()..feedPlayback(_seconds(8));
      async.elapse(const Duration(seconds: 1));
      audio.flushPlayback();
      async.elapse(const Duration(seconds: 10));
      expect(audio.seconds, lessThan(1.5));
    });
  });

  test(
    'a tap ends this answer, also what still arrives, and not the next one',
    () {
      fakeAsync((async) {
        final audio = _Audio()..feedPlayback(_seconds(3));
        async.elapse(const Duration(seconds: 1));
        audio.hush();
        final before = audio.played;
        for (var i = 0; i < 20; i++) {
          async.elapse(const Duration(milliseconds: 200));
          expect(audio.feedPlayback(_seconds(0.5)), isFalse);
        }
        expect(audio.played, before);
        async.elapse(const Duration(milliseconds: 900));
        expect(audio.feedPlayback(_seconds(0.1)), isTrue);
        async.elapse(const Duration(seconds: 1));
      });
    },
  );

  group('the phone hears its own answer', () {
    /// What goes out while [audio] talks for three seconds, and its voice comes back
    /// into the microphone. [at]: what happens in which tenth of a second.
    int goesOut(_Audio audio, {void Function(int tenth)? at}) {
      var out = 0;
      fakeAsync((async) {
        final gate = VoiceGate(16000);
        audio.feedPlayback(_seconds(3));
        for (var tenth = 0; tenth < 50; tenth++) {
          at?.call(tenth);
          // A voice: 150 times a second. It sounds as long as the player has some of it.
          final heard = Int16List.fromList([
            for (var i = 0; i < 1600; i++)
              if (tenth / 10 < audio.seconds + 0.3)
                (i % 107 - 53) * 60
              else
                i % 7 - 3,
          ]);
          final sent = gate.pass(
            heard.buffer.asUint8List(),
            deaf: audio.hearsItself,
          );
          out += sent.where((byte) => byte != 0).length;
          async.elapse(const Duration(milliseconds: 100));
        }
      });
      return out;
    }

    test('nothing of it goes out', () => expect(goesOut(_Audio()), 0));

    test('nothing of it goes out after an interruption either', () {
      final audio = _Audio();
      expect(
        goesOut(audio, at: (t) => t == 10 ? audio.flushPlayback() : null),
        0,
      );
    });

    test('with headphones the person can talk over it', () {
      expect(goesOut(_Audio()..outLoud = false), greaterThan(0));
    });

    test(
      'a voice that sends silence between its answers doesn’t make it deaf',
      () {
        fakeAsync((async) {
          final audio = _Audio()..feedPlayback(_seconds(1));
          for (var i = 0; i < 30; i++) {
            async.elapse(const Duration(milliseconds: 100));
            audio.feedPlayback(_seconds(0.1, loud: 0));
          }
          expect(audio.hearsItself, isFalse);
          audio.hush(); // and the next answer after a tap is heard
          for (var i = 0; i < 9; i++) {
            async.elapse(const Duration(milliseconds: 100));
            audio.feedPlayback(_seconds(0.1, loud: 0));
          }
          expect(audio.feedPlayback(_seconds(0.1)), isTrue);
          expect(audio.hearsItself, isTrue);
          async.elapse(const Duration(seconds: 2));
        });
      },
    );

    test('it doesn’t hear its own start, and people are heard soon after', () {
      fakeAsync((async) {
        final audio = _Audio()..hum();
        async.elapse(const Duration(seconds: 2));
        final before = audio.seconds;
        final sound = audio.ignite();
        expect(sound.length / 2 / 24000, closeTo(1.15, 0.01));
        // What the player has already is the hum, and then it comes.
        final waits = before - 2;
        expect(waits, inInclusiveRange(0.2, 0.45));
        for (var i = 0; i < 9; i++) {
          expect(audio.hearsItself, isTrue, reason: '$i');
          async.elapse(const Duration(milliseconds: 100));
          audio.feedPlayback(_seconds(0.1, loud: 0));
        }
        async.elapse(const Duration(milliseconds: 250));
        expect(audio.hearsItself, isFalse);
        // An answer makes it deaf for as long as ever.
        audio.feedPlayback(_seconds(1));
        async.elapse(const Duration(milliseconds: 1400));
        expect(audio.hearsItself, isTrue);
        async.elapse(const Duration(seconds: 30));
        expect(audio.seconds, lessThan(7), reason: 'the hum goes on');
      });
    });

    test('afterwards the person is heard again', () {
      fakeAsync((async) {
        final audio = _Audio()..feedPlayback(_seconds(1));
        async.elapse(const Duration(milliseconds: 1500));
        expect(audio.hearsItself, isTrue);
        async.elapse(const Duration(milliseconds: 200));
        expect(audio.hearsItself, isFalse);
      });
    });
  });

  test('only what sits in the ears or at the ear isn’t loud', () {
    const loud = VoiceAudioIO.isLoud;
    expect(loud([AVAudioSessionPort.builtInSpeaker]), isTrue);
    expect(loud([AVAudioSessionPort.airPlay]), isTrue);
    expect(loud([AVAudioSessionPort.carAudio]), isTrue);
    expect(loud([]), isTrue);
    expect(loud([AVAudioSessionPort.headphones]), isFalse);
    expect(loud([AVAudioSessionPort.bluetoothHfp]), isFalse);
  });
}
