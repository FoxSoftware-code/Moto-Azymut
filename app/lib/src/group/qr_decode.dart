import 'dart:typed_data';

import 'package:zxing2/qrcode.dart';

/// Odczyt kodu QR z klatki kamery. Czysty Dart — bez MLKit i bez ZBara.
///
/// Świadomie **nie** `mobile_scanner`: ta wtyczka ciągnie
/// `com.google.mlkit:barcode-scanning`, czyli zamkniętą bibliotekę
/// z repozytorium Google, a to koniec drogi do F-Droida
/// (ARCHITECTURE.md → „Gotowość na F-Droid"). Ta sama decyzja, co przy
/// lokalizacji i mapach.
///
/// Cały tor — od macierzy kodu po odczytany tekst — testuje się bez kamery.

/// Bok kwadratu, do którego kadrujemy klatkę przed dekodowaniem.
///
/// Dekoder chodzi po całej powierzchni, więc koszt rośnie z kwadratem boku,
/// a klatka z kamery to 1280×720. Kadr ze środka jest tańszy **i lepszy**:
/// celownik na ekranie i tak każe wycelować kod na środek, a tło po bokach
/// to dla dekodera same fałszywe tropy.
const qrCropPx = 480;

/// Dekoduje kod QR z **kanału jasności** klatki.
///
/// Na Androidzie (`yuv420`) to gotowa płaszczyzna Y z kamery — nie ma żadnej
/// konwersji kolorów. Na iOS przechodzi przez [luminanceFromBgra].
///
/// Zwraca `null`, gdy w kadrze nie ma kodu. To **normalny** wynik, a nie
/// awaria: taka jest większość klatek, dopóki ktoś nie wyceluje.
String? decodeQr(Int8List luminance, int width, int height, {int? stride}) {
  if (width <= 0 || height <= 0) return null;
  // Kamera potrafi dosypać wyrównanie na końcu wiersza, więc krok wiersza
  // bywa większy niż szerokość obrazu (`Plane.bytesPerRow`). Bez tego kadr
  // przesuwa się z każdym wierszem i kod nigdy się nie odczyta.
  final krok = stride ?? width;
  if (luminance.length < krok * height) return null;

  final side = [qrCropPx, width, height].reduce((a, b) => a < b ? a : b);
  final left = (width - side) ~/ 2;
  final top = (height - side) ~/ 2;

  try {
    final source = _CroppedLuminance(luminance, krok, left, top, side, side);
    final bitmap = BinaryBitmap(HybridBinarizer(source));
    return QRCodeReader().decode(bitmap).text;
  } on Object catch (_) {
    // Brak kodu w kadrze leci z zxinga wyjątkiem (`NotFoundException`,
    // `FormatException`, `ChecksumException`). Trzy razy na sekundę to
    // stan normalny, a nie zdarzenie warte logowania.
    return null;
  }
}

/// Wycinek klatki widziany przez dekoder — **bez kopiowania** klatki.
///
/// `zxing2` wystawia publicznie tylko `RGBLuminanceSource`, który chce
/// `Int32List` z pikselami ARGB. Przepuszczenie klatki 1280×720 tą drogą to
/// ~3,7 MB alokacji **na każdą próbę**, trzy razy na sekundę, po to żeby
/// zaraz zamienić kolory z powrotem na jasność. Kamera daje jasność wprost
/// (płaszczyzna Y na Androidzie), więc czytamy ją tak, jak leży, a kadr
/// załatwiamy przesunięciem indeksu.
class _CroppedLuminance extends LuminanceSource {
  _CroppedLuminance(
    this._data,
    this._stride,
    this._left,
    this._top,
    int width,
    int height,
  ) : super(width, height);

  final Int8List _data;

  /// Szerokość **oryginalnej** klatki: o tyle przeskakuje wiersz.
  final int _stride;
  final int _left;
  final int _top;

  @override
  Int8List getRow(int y, Int8List? row) {
    final out = (row == null || row.length < width) ? Int8List(width) : row;
    final start = (y + _top) * _stride + _left;
    out.setRange(0, width, _data, start);
    return out;
  }

  @override
  Int8List getMatrix() {
    final out = Int8List(width * height);
    for (var y = 0; y < height; y++) {
      out.setRange(
        y * width,
        (y + 1) * width,
        _data,
        (y + _top) * _stride + _left,
      );
    }
    return out;
  }
}

/// Klatka w drodze do izolaty. `compute` bierze jeden argument, a typowane
/// bufory przechodzą przez granicę izolat bez ręcznego pakowania.
class QrFrame {
  const QrFrame(this.luminance, this.width, this.height, {this.stride});

  final Int8List luminance;
  final int width;
  final int height;
  final int? stride;
}

/// Wejście dla `compute` — dekodowanie w izolacie UI widać jako zacinanie
/// podglądu z kamery.
String? decodeQrFrame(QrFrame frame) =>
    decodeQr(frame.luminance, frame.width, frame.height, stride: frame.stride);

/// Kanał jasności z klatki BGRA (iOS, `ImageFormatGroup.bgra8888`).
///
/// Ta sama wagowa średnia, której używa zxing przy RGB — chodzi o to, żeby
/// obie platformy trafiały w ten sam próg binaryzacji, a nie o wierność barw.
Int8List luminanceFromBgra(Uint8List bytes, int width, int height) {
  final out = Int8List(width * height);
  for (var i = 0, p = 0; i < out.length; i++, p += 4) {
    final b = bytes[p];
    final g = bytes[p + 1];
    final r = bytes[p + 2];
    out[i] = ((r + 2 * g + b) ~/ 4);
  }
  return out;
}
