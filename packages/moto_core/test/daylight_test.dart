import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Ekran jazdy pyta o jedną rzecz: świeci słońce czy nie. Test pilnuje
/// przypadków, w których odpowiedź jest oczywista dla człowieka, a łatwa
/// do pomylenia dla kodu (strefy czasowe, południe zimą, koło podbiegunowe).
void main() {
  const krakow = LatLng(50.06, 19.94);

  test('czerwcowe południe w Krakowie to dzień', () {
    final poludnie = DateTime.utc(2025, 6, 21, 11);
    expect(SolarClock.isDaylight(krakow, poludnie), isTrue);
    expect(SolarClock.solarElevationDeg(krakow, poludnie), greaterThan(60));
  });

  test('czerwcowa północ w Krakowie to noc', () {
    expect(SolarClock.isDaylight(krakow, DateTime.utc(2025, 6, 21, 23)), isFalse);
  });

  test('grudniowe południe to nadal dzień, choć słońce nisko', () {
    final poludnie = DateTime.utc(2025, 12, 21, 11);
    expect(SolarClock.isDaylight(krakow, poludnie), isTrue);
    // Zimą w Krakowie Słońce nie wychodzi wysoko — i to też trzeba wiedzieć,
    // bo próg „jest dzień” nie może być ustawiony za wysoko.
    expect(SolarClock.solarElevationDeg(krakow, poludnie), lessThan(20));
  });

  test('grudniowe popołudnie po zachodzie to już noc', () {
    // Zachód w Krakowie 21 grudnia wypada około 15:30 czasu lokalnego
    // (14:30 UTC).
    expect(
      SolarClock.isDaylight(krakow, DateTime.utc(2025, 12, 21, 16)),
      isFalse,
    );
  });

  test('dzień polarny: północ za kołem podbiegunowym jest jasna', () {
    const nordkapp = LatLng(71.17, 25.78);
    expect(SolarClock.isDaylight(nordkapp, DateTime.utc(2025, 6, 21, 23)), isTrue);
  });

  test('czas lokalny i UTC dają tę samą odpowiedź', () {
    final utc = DateTime.utc(2025, 6, 21, 11);
    expect(
      SolarClock.isDaylight(krakow, utc),
      SolarClock.isDaylight(krakow, utc.toLocal()),
    );
  });
}
