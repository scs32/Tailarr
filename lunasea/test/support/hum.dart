import 'dart:math' as math;
import 'dart:typed_data';

/// A hum as the microphone gives it, this loud (1 is the loudest that fits).
Uint8List hum(double loud) {
  final sound = ByteData(640);
  for (var i = 0; i < 320; i++) {
    sound.setInt16(
      i * 2,
      (32767 * loud * math.sin(i * math.pi / 16)).round(),
      Endian.little,
    );
  }
  return sound.buffer.asUint8List();
}
