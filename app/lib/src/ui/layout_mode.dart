import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Układ ekranu: pionowy (telefon w ręce) albo poziomy (telefon na uchwycie,
/// nawigacja motocyklowa z Androidem).
///
/// Poziomy to nie „pionowy obrócony o 90°”: nawigacje standalone mają
/// 800×480 albo pasek 1280×480, czyli **320–480 dp wysokości**. Karta
/// manewru nad mapą i pasek pod nią zjadają wtedy cały ekran, więc dane
/// przechodzą do panelu z boku, a mapa dostaje resztę szerokości.
///
/// Decyduje sam rozmiar, nie `Orientation` z systemu — testy ustawiają go
/// przez `tester.view.physicalSize`, a urządzenia standalone bywają
/// „naturalnie” poziome i system nie zawsze mówi o nich prawdę.
enum MotoLayout {
  portrait,
  landscape;

  /// Powyżej tej wysokości jest tablet albo duży ekran: obecny układ ma
  /// tam dość miejsca i zostaje.
  static const double maxLandscapeHeight = 600;

  static MotoLayout fromSize(Size size) =>
      size.width > size.height && size.height < maxLandscapeHeight
          ? MotoLayout.landscape
          : MotoLayout.portrait;

  static MotoLayout of(BuildContext context) =>
      fromSize(MediaQuery.sizeOf(context));

  bool get isLandscape => this == MotoLayout.landscape;

  /// Pasek 1280×480 i podobne (~2,67:1). Panel może być tam węższy
  /// procentowo, bo bezwzględnie i tak jest szeroki.
  static bool isUltraWide(Size size) => size.width / size.height >= 2.2;

  /// Szerokość panelu bocznego w układzie poziomym.
  ///
  /// Dolna granica to karta manewru z ikoną i dwoma liniami tekstu oraz
  /// trzy statystyki obok siebie; górna — żeby na szerokim pasku panel nie
  /// rozlewał się kosztem mapy.
  static double panelWidth(Size size) {
    final fraction = isUltraWide(size) ? 0.30 : 0.36;
    return (size.width * fraction).clamp(260.0, 380.0);
  }

  /// Ile panel zajmuje na ekranie: [panelWidth] **plus** lewe wcięcie
  /// systemowe. Telefon bokiem ma z lewej wyspę albo wycięcie (~60 dp na
  /// iPhonie) — bez doliczenia `SafeArea` zjadała je z szerokości treści
  /// i podsumowanie trasy kurczyło się do nieczytelnego paska.
  static double panelExtent(BuildContext context) =>
      panelWidth(MediaQuery.sizeOf(context)) +
      MediaQuery.paddingOf(context).left;
}

/// Wybrana przez użytkownika orientacja ekranu.
///
/// Domyślnie za czujnikiem. Wymuszenie poziomu jest dla nawigacji
/// motocyklowych i uchwytów, w których ekran stoi na stałe bokiem —
/// przypadkowy obrót do pionu na wyboju to zmiana całego układu w ruchu.
enum ScreenOrientation {
  auto,
  landscape,
  portrait;

  static ScreenOrientation byName(String name) => values.firstWhere(
        (o) => o.name == name,
        orElse: () => ScreenOrientation.auto,
      );

  /// Lista dla `SystemChrome.setPreferredOrientations`. Pusta znaczy
  /// „za systemem” — tak to definiuje Flutter.
  List<DeviceOrientation> get preferred => switch (this) {
        ScreenOrientation.auto => const [],
        ScreenOrientation.landscape => const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
        ScreenOrientation.portrait => const [DeviceOrientation.portraitUp],
      };

  Future<void> apply() => SystemChrome.setPreferredOrientations(preferred);
}
