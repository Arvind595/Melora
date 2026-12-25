import 'dart:math';
import 'dart:typed_data';

/// The two rising notes heard when something is saved, as a WAV file. Made here
/// rather than shipped, so there is no audio file or player to carry around.
final Uint8List saveChime = _render(const [(523.25, 0.0), (783.99, 0.06)], 0.34);

Uint8List _render(List<(double hertz, double start)> notes, double seconds) {
  const rate = 44100;
  final samples = Int16List((rate * seconds).round());
  for (var i = 0; i < samples.length; i++) {
    final t = i / rate;
    var value = 0.0;
    for (final (hertz, start) in notes) {
      final local = t - start;
      if (local < 0) continue;
      final attack = min(1.0, local / 0.006);
      final envelope = attack * exp(-local * 17);
      final phase = 2 * pi * hertz * local;
      value += envelope * (sin(phase) + 0.22 * sin(2 * phase) + 0.06 * sin(3 * phase));
    }
    // Fade the last few milliseconds to avoid a click.
    final tail = min(1.0, (seconds - t) / 0.02);
    samples[i] = (value * tail * 4200).round().clamp(-32768, 32767);
  }
  final data = samples.buffer.asUint8List();
  final header = ByteData(44)
    ..setUint32(0, 0x52494646) // RIFF
    ..setUint32(4, 36 + data.length, Endian.little)
    ..setUint32(8, 0x57415645) // WAVE
    ..setUint32(12, 0x666d7420) // fmt
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461) // data
    ..setUint32(40, data.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...data]);
}
