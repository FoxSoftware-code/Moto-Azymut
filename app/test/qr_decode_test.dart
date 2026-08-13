import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/group/qr_decode.dart';
import 'package:qr/qr.dart';

final _invite = GroupInvite(
  broker: Uri.parse('wss://moto.example.org/mqtt'),
  topicId: 'l4k2m9x1p0q7r3t6',
  expiresAt: DateTime.utc(2026, 8, 12, 20),
  name: 'Wyjazd w Świętokrzyskie',
);

/// Rysuje kod QR do bufora jasności — tak, jak zobaczyłaby go kamera
/// wycelowana w cudzy ekran. Bez obrazków w repozytorium i bez telefonu.
({Int8List data, int width, int height}) _render(
  String text, {
  int modulePx = 6,
  int quietModules = 4,
  int frame = 640,
}) {
  final code = QrCode.fromData(
    data: text,
    errorCorrectLevel: QrErrorCorrectLevel.M,
  );
  final matrix = QrImage(code);
  final side = (matrix.moduleCount + 2 * quietModules) * modulePx;

  // Kod ląduje na środku klatki - tam, gdzie celownik każe go trzymać.
  final data = Int8List(frame * frame);
  for (var i = 0; i < data.length; i++) {
    data[i] = 0xFF.toSigned(8); // białe tło
  }
  final offset = (frame - side) ~/ 2;
  for (var y = 0; y < matrix.moduleCount; y++) {
    for (var x = 0; x < matrix.moduleCount; x++) {
      if (!matrix.isDark(y, x)) continue;
      final px = offset + (x + quietModules) * modulePx;
      final py = offset + (y + quietModules) * modulePx;
      for (var dy = 0; dy < modulePx; dy++) {
        for (var dx = 0; dx < modulePx; dx++) {
          data[(py + dy) * frame + px + dx] = 0;
        }
      }
    }
  }
  return (data: data, width: frame, height: frame);
}

void main() {
  test('zaproszenie przechodzi przez kod QR bez zmiany', () {
    final link = _invite.toUri().toString();
    final frame = _render(link);

    final odczytane = decodeQr(frame.data, frame.width, frame.height);
    expect(odczytane, link);
    // I nadal jest zaproszeniem, a nie samym napisem.
    expect(GroupInvite.parse(odczytane!).topicId, _invite.topicId);
  });

  test('pusta klatka nie jest awarią, tylko brakiem kodu', () {
    final pusta = Int8List(640 * 640)..fillRange(0, 640 * 640, 0x7F);
    expect(decodeQr(pusta, 640, 640), isNull);
  });

  test('uszkodzona klatka nie wywraca dekodera', () {
    // Za krótki bufor: klatka przycięta w połowie przez sterownik kamery.
    expect(decodeQr(Int8List(100), 640, 640), isNull);
    expect(decodeQr(Int8List(0), 0, 0), isNull);
  });

  test('kod poza kadrem nie jest czytany', () {
    final link = _invite.toUri().toString();
    final frame = _render(link);
    // Przesuwamy kod do rogu klatki, poza kwadrat kadru.
    final przesunieta = Int8List(frame.data.length)
      ..fillRange(0, frame.data.length, 0xFF.toSigned(8));
    for (var y = 0; y < 200; y++) {
      przesunieta.setRange(
        y * frame.width,
        y * frame.width + 200,
        frame.data,
        (y + 220) * frame.width + 220,
      );
    }
    expect(decodeQr(przesunieta, frame.width, frame.height), isNull);
  });

  test('klatka z iOS (BGRA) daje ten sam odczyt', () {
    final link = _invite.toUri().toString();
    final frame = _render(link);
    final bgra = Uint8List(frame.width * frame.height * 4);
    for (var i = 0; i < frame.data.length; i++) {
      final v = frame.data[i] & 0xFF;
      bgra[i * 4] = v;
      bgra[i * 4 + 1] = v;
      bgra[i * 4 + 2] = v;
      bgra[i * 4 + 3] = 0xFF;
    }
    final jasnosc = luminanceFromBgra(bgra, frame.width, frame.height);
    expect(decodeQr(jasnosc, frame.width, frame.height), link);
  });
}
