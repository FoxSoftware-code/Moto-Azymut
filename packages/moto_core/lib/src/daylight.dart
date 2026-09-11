import 'dart:math' as math;

import 'geo.dart';

/// Czy w tym miejscu i o tej porze jest jeszcze widno.
///
/// Ekran jazdy przełącza się na ciemny sam, bo nikt nie grzebie w
/// ustawieniach o zmierzchu, w kasku, na poboczu. Ustawienie systemowe
/// „ciemny motyw” tego nie załatwia: telefon w uchwycie w pełnym słońcu
/// ma świecić jasno **mimo** ciemnego motywu systemu, a o 22:00 zgasnąć,
/// nawet jeśli system stoi na jasnym.
///
/// Liczy wysokość Słońca nad horyzontem uproszczonym algorytmem
/// astronomicznym (NOAA, dokładność rzędu minut przy wschodzie i zachodzie
/// — dla decyzji „jasny czy ciemny ekran” to zapas o dwa rzędy wielkości
/// większy niż potrzeba). Bez zależności zewnętrznych i bez sieci: to musi
/// działać w tunelu, tam, gdzie i tak zapada zmrok.
abstract final class SolarClock {
  /// Próg przełączenia. Zero to geometryczny zachód; -6° to koniec zmierzchu
  /// cywilnego, czyli chwila, w której naprawdę robi się ciemno. Bierzemy
  /// wartość pośrednią: ekran ma zgasnąć razem z zapaleniem świateł, a nie
  /// pół godziny później.
  static const double _progWysokosciSt = -3;

  /// Czy jest dzień. [when] przyjmujemy w czasie lokalnym urządzenia —
  /// przeliczamy je na UTC same, więc strefa nie ma znaczenia.
  static bool isDaylight(LatLng at, DateTime when) =>
      solarElevationDeg(at, when) > _progWysokosciSt;

  /// Wysokość Słońca nad horyzontem w stopniach.
  static double solarElevationDeg(LatLng at, DateTime when) {
    final utc = when.toUtc();

    // Dni juliańskie od J2000.0.
    final jd = _julianDay(utc);
    final n = jd - 2451545.0;

    // Średnia długość i anomalia Słońca.
    final L = _norm360(280.460 + 0.9856474 * n);
    final g = _rad(_norm360(357.528 + 0.9856003 * n));

    // Długość ekliptyczna (równanie środka, dwa wyrazy — reszta jest
    // poniżej dokładności, której tu potrzebujemy).
    final lambda =
        _rad(L + 1.915 * math.sin(g) + 0.020 * math.sin(2 * g));

    // Nachylenie ekliptyki.
    final epsilon = _rad(23.439 - 0.0000004 * n);

    // Rektascensja i deklinacja.
    final alpha = math.atan2(
      math.cos(epsilon) * math.sin(lambda),
      math.cos(lambda),
    );
    final delta = math.asin(math.sin(epsilon) * math.sin(lambda));

    // Czas gwiazdowy Greenwich i kąt godzinny obserwatora.
    final gmst = _norm360(280.46061837 + 360.98564736629 * n);
    final lst = _rad(_norm360(gmst + at.lon));
    final h = lst - alpha;

    final lat = _rad(at.lat);
    final sinAlt = math.sin(lat) * math.sin(delta) +
        math.cos(lat) * math.cos(delta) * math.cos(h);
    return _deg(math.asin(sinAlt.clamp(-1.0, 1.0)));
  }

  /// Dzień juliański z daty UTC (algorytm Fliegela–Van Flandern).
  static double _julianDay(DateTime utc) {
    final a = (14 - utc.month) ~/ 12;
    final y = utc.year + 4800 - a;
    final m = utc.month + 12 * a - 3;
    final jdn = utc.day +
        (153 * m + 2) ~/ 5 +
        365 * y +
        y ~/ 4 -
        y ~/ 100 +
        y ~/ 400 -
        32045;
    final ulamekDnia = (utc.hour - 12) / 24 +
        utc.minute / 1440 +
        utc.second / 86400;
    return jdn + ulamekDnia;
  }

  static double _norm360(double deg) {
    final r = deg % 360;
    return r < 0 ? r + 360 : r;
  }

  static double _rad(double deg) => deg * math.pi / 180;
  static double _deg(double rad) => rad * 180 / math.pi;

  /// Przybliżony zachód słońca w czasie lokalnym [day] (dzień kalendarzowy).
  ///
  /// Szuka minuty, w której wysokość Słońca przechodzi przez próg nocny.
  /// Dokładność ~2 min — wystarczy na ostrzeżenie „dojedziesz po ciemku".
  static DateTime? sunsetLocal(LatLng at, DateTime day) {
    final base = DateTime(day.year, day.month, day.day);
    DateTime? lastDay;
    for (var m = 12 * 60; m < 24 * 60; m += 5) {
      final t = base.add(Duration(minutes: m));
      if (isDaylight(at, t)) {
        lastDay = t;
      } else if (lastDay != null) {
        return t;
      }
    }
    return null;
  }

  /// Czy ETA (sekundy od teraz) wypada po zmroku w [at].
  static bool arrivesAfterDark(LatLng at, DateTime now, int remainingS) {
    final eta = now.add(Duration(seconds: remainingS));
    return !isDaylight(at, eta);
  }

  /// Krótkie ostrzeżenie do UI albo `null`, gdy jest jasno.
  static String? darknessWarning(LatLng at, DateTime now, int remainingS) {
    if (!arrivesAfterDark(at, now, remainingS)) return null;
    final sunset = sunsetLocal(at, now);
    if (sunset == null) {
      return 'Przyjazd po zmroku — włącz światła.';
    }
    final hh = sunset.hour.toString().padLeft(2, '0');
    final mm = sunset.minute.toString().padLeft(2, '0');
    return 'Zmrok ok. $hh:$mm — dojedziesz po ciemku.';
  }
}
