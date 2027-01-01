// The one who answers hears a voice, and nothing else of the room.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:lunasea/modules/voice/core/voice_gate.dart';

const _rate = 16000;
const _step = _rate ~/ 50;

/// [ms] of a sound whose samples [of] says, with a little hiss of the room.
Uint8List _sound(int ms, double Function(int i) of, {double room = 20}) {
  final chance = math.Random(3);
  final data = ByteData(_rate * ms ~/ 1000 * 2);
  for (var i = 0; i < data.lengthInBytes ~/ 2; i++) {
    final hiss = (chance.nextDouble() - 0.5) * 2 * room;
    data.setInt16(
      i * 2,
      (of(i) + hiss).clamp(-32768, 32767).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

Uint8List _quiet(int ms) => _sound(ms, (_) => 0);

/// Something with the pitch of a voice: 150 times a second, with overtones.
Uint8List _voice(int ms, {double loud = 3000}) => _sound(ms, (i) {
  final t = 2 * math.pi * 150 * i / _rate;
  return loud * (math.sin(t) + 0.5 * math.sin(2 * t) + 0.3 * math.sin(3 * t));
});

bool _silent(Uint8List sound) => sound.every((byte) => byte == 0);

void main() {
  final chance = math.Random(7);
  double hiss() => chance.nextDouble() * 2 - 1;

  test('a quiet room is silence, and just as long', () {
    final gate = VoiceGate(_rate);
    final out = gate.pass(_quiet(500));
    expect(out.length, _quiet(500).length);
    expect(_silent(out), isTrue);
  });

  test('a voice goes through unchanged, with the second before it', () {
    final gate = VoiceGate(_rate);
    final before = _quiet(2000);
    final voice = _voice(600);
    expect(_silent(gate.pass(before)), isTrue);
    final out = gate.pass(voice);
    expect(gate.open, isTrue);
    // Silence until it was sure, then all of it from a second before.
    final real = out.sublist(out.indexWhere((byte) => byte != 0) & ~1);
    final all = Uint8List.fromList([...before, ...voice]);
    expect(real.length, greaterThan(voice.length + _step * 2 * 40));
    expect(real, all.sublist(all.length - real.length));
  });

  test('a pause between two words stays open, and then it’s silence again', () {
    final gate = VoiceGate(_rate);
    gate.pass(_quiet(500));
    gate.pass(_voice(400));
    expect(_silent(gate.pass(_quiet(600))), isFalse);
    expect(gate.open, isTrue);
    gate.pass(_quiet(600));
    expect(gate.open, isFalse);
    expect(_silent(gate.pass(_quiet(200))), isTrue);
  });

  final noises = <String, double Function(int i)>{
    'a hiss': (i) => hiss() * 3000,
    'a knock every second': (i) =>
        12000 *
        math.exp(-(i % _rate) / 260) *
        math.sin(2 * math.pi * 140 * i / _rate),
    'a keyboard': (i) => hiss() * 9000 * math.exp(-(i % 2400) / 70),
    'a breath': (i) =>
        hiss() * 1500 * math.max(0, math.sin(2 * math.pi * i / _rate / 3)),
  };
  noises.forEach((name, of) {
    test('$name isn’t a voice', () {
      final gate = VoiceGate(_rate);
      gate.pass(_quiet(300));
      expect(_silent(gate.pass(_sound(6000, of))), isTrue);
    });
  });

  test('a whisper has no pitch, but syllables', () {
    final gate = VoiceGate(_rate);
    gate.pass(_quiet(500));
    gate.pass(
      _sound(
        1200,
        (i) =>
            hiss() *
            2500 *
            (0.03 + math.max(0, math.sin(i * 2 * math.pi * 4 / _rate))),
      ),
    );
    expect(gate.open, isTrue);
  });

  test('a quiet voice is enough, but not over the answer', () {
    bool opens({required bool answering, required double loud}) {
      final gate = VoiceGate(_rate);
      gate.pass(_quiet(500), answering: answering);
      gate.pass(_voice(400, loud: loud), answering: answering);
      return gate.open;
    }

    expect(opens(answering: false, loud: 60), isTrue);
    expect(opens(answering: true, loud: 60), isFalse);
    expect(opens(answering: true, loud: 3000), isTrue);
  });

  test('pieces of any size give the same as one', () {
    final all = Uint8List.fromList([
      ..._quiet(500),
      ..._voice(400),
      ..._quiet(1500),
    ]);
    final whole = VoiceGate(_rate).pass(all);
    final gate = VoiceGate(_rate);
    final parts = <int>[];
    for (
      var from = 0, n = 2;
      from < all.length;
      from += n, n = n % 1000 + 334
    ) {
      parts.addAll(
        gate.pass(
          Uint8List.sublistView(all, from, math.min(from + n, all.length)),
        ),
      );
    }
    expect(parts, whole);
  });
}
