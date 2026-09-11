/// Kody manewrów wg GraphHoppera.
///
/// To są **dane**, nie tekst: aplikacja mapuje je na ikony
/// (`navigation_page.dart`), a `valhalla_maneuvers.dart` tłumaczy na nie
/// własną numerację Valhalli. Zdania powstają dopiero w warstwie, która zna
/// język użytkownika — patrz `ManeuverPhrases` po stronie aplikacji.
abstract final class ManeuverSign {
  static const sharpLeft = -3;
  static const left = -2;
  static const slightLeft = -1;
  static const straight = 0;
  static const slightRight = 1;
  static const right = 2;
  static const sharpRight = 3;
  static const finish = 4;
  static const via = 5;
  static const roundabout = 6;
  static const keepLeft = -7;
  static const keepRight = 7;
  static const uturn = -98;
}
