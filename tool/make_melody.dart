import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _rate = 22050;
const _output = 'android/app/src/main/res/raw/melody.wav';

/// Удар на камбана: честотата в Hz и началото в секунди.
typedef _Strike = ({double hz, double at});

/// До, ми, сол, горно до и пауза. Повтаря се, докато напомнянето звъни.
const List<_Strike> _melody = [
  (hz: 523.25, at: 0),
  (hz: 659.25, at: 0.45),
  (hz: 783.99, at: 0.9),
  (hz: 1046.5, at: 1.35),
  (hz: 783.99, at: 2.25),
  (hz: 1046.5, at: 2.7),
];

const _seconds = 4.5;

/// Призвуците, от които тонът прилича на камбана: кратност, сила и затихване.
const _partials = [
  (ratio: 0.5, volume: 0.25, decay: 1.2),
  (ratio: 1.0, volume: 1.0, decay: 1.8),
  (ratio: 1.19, volume: 0.3, decay: 2.6),
  (ratio: 2.0, volume: 0.55, decay: 3.0),
  (ratio: 2.74, volume: 0.25, decay: 4.5),
  (ratio: 4.07, volume: 0.12, decay: 6.5),
];

/// Прави мелодията на напомнянето само със смятане, без чужд запис.
/// Пуска се от корена: `dart tool/make_melody.dart`.
void main() {
  final samples = Float64List((_rate * _seconds).round());
  for (final strike in _melody) {
    _addStrike(samples, strike);
  }
  final peak = samples.fold(0.0, (top, value) => max(top, value.abs()));
  File(_output)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(
      _wav([for (final value in samples) value / peak * 0.95]),
    );
  stdout.writeln('$_output: $_seconds секунди.');
}

/// Краят на удар продължава в началото, за да няма прекъсване при повторение.
void _addStrike(Float64List samples, _Strike strike) {
  final start = (strike.at * _rate).round();
  for (var i = 0; i < samples.length; i++) {
    final time = i / _rate;
    final attack = min(1.0, time / 0.004);
    var value = 0.0;
    for (final partial in _partials) {
      value +=
          partial.volume *
          exp(-partial.decay * time) *
          sin(2 * pi * strike.hz * partial.ratio * time);
    }
    samples[(start + i) % samples.length] += value * attack;
  }
}

/// Файл WAV: един канал, 16 бита.
Uint8List _wav(List<double> samples) {
  final dataSize = samples.length * 2;
  final bytes = ByteData(44 + dataSize);
  void text(int at, String value) {
    for (var i = 0; i < value.length; i++) {
      bytes.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  bytes.setUint32(4, 36 + dataSize, Endian.little);
  text(8, 'WAVEfmt ');
  bytes
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, _rate, Endian.little)
    ..setUint32(28, _rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  bytes.setUint32(40, dataSize, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    bytes.setInt16(44 + i * 2, (samples[i] * 32767).round(), Endian.little);
  }
  return bytes.buffer.asUint8List();
}
