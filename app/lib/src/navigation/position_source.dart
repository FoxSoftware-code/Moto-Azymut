import 'dart:async';

import 'package:flutter/services.dart';
import 'package:moto_core/moto_core.dart';

/// Pozycja z odbiornika.
class DevicePosition {
  const DevicePosition({
    required this.position,
    this.accuracyM,
    this.speedMps,
    this.headingDeg,
  });

  final LatLng position;
  final double? accuracyM;
  final double? speedMps;
  final double? headingDeg;
}

/// Źródło pozycji. Abstrakcja jest tu z tego samego powodu, co
/// `RoutingProvider`: nawigacja ma się dać przetestować bez GPS-u,
/// a implementacja platformowa ma być wymienna.
abstract class PositionSource {
  Stream<DevicePosition> positions();

  Future<bool> ensurePermission();
}

/// Czy pozycja ma iść także przy zgaszonym ekranie.
///
/// Osobny włącznik, a nie skutek uboczny subskrypcji pozycji: planer też
/// czyta pozycję (kropka „jesteś tu"), a od patrzenia na mapę w domu nie ma
/// prawa wstawać stałe powiadomienie i chodzić odbiornik.
abstract class BackgroundLocation {
  Future<void> setActive(bool active);
}

/// Usługa pierwszoplanowa na Androidzie, `allowsBackgroundLocationUpdates`
/// na iOS — obie za tym samym kanałem, co reszta lokalizacji.
class PlatformBackgroundLocation implements BackgroundLocation {
  const PlatformBackgroundLocation();

  static const _methods = MethodChannel('org.motorouter/location_control');

  @override
  Future<void> setActive(bool active) async {
    try {
      await _methods.invokeMethod<bool>(
        active ? 'startBackground' : 'stopBackground',
      );
    } on Object catch (_) {
      // Platforma bez tego kanału po prostu nie podaje pozycji w tle.
      // Grupa działa dalej, tyle że kolega ze schowanym telefonem wygasa —
      // i o tym mówi wprost ekran grupy.
    }
  }
}

/// Sterowane z kodu — testy nie mają startować usług systemowych.
class RecordingBackgroundLocation implements BackgroundLocation {
  final List<bool> calls = [];

  @override
  Future<void> setActive(bool active) async => calls.add(active);
}

/// Pozycja z `android.location.LocationManager` przez EventChannel.
///
/// **Świadomie bez `geolocator`.** Ta wtyczka ciągnie
/// `com.google.android.gms:play-services-location`, czyli zamkniętą
/// zależność, która zamyka drogę do F-Droida (ARCHITECTURE.md → „Gotowość
/// na F-Droid”). Kilkadziesiąt linii Kotlina jest tańsze niż utrata kanału
/// dystrybucji.
class LocationManagerPositionSource implements PositionSource {
  const LocationManagerPositionSource();

  static const _events = EventChannel('org.motorouter/location');
  static const _methods = MethodChannel('org.motorouter/location_control');

  @override
  Future<bool> ensurePermission() async {
    final granted = await _methods.invokeMethod<bool>('requestPermission');
    return granted ?? false;
  }

  /// **Jeden** strumień na cały proces, wspólny dla wszystkich słuchaczy.
  ///
  /// Po stronie natywnej jest jeden odbiorca kanału. Każde wołanie
  /// `receiveBroadcastStream()` to nowe „listen” do platformy, które
  /// podmienia odbiorcę, a jego „cancel” wyłącza GPS wszystkim. Złapane na
  /// symulatorze iOS: grupa przestawała dostawać pozycję w chwili wejścia
  /// w nawigację i nie odzyskiwała jej po wyjściu — kolega w grupie znikał
  /// reszcie, gdy tylko ruszył z nawigacją. Wspólny strumień broadcast
  /// startuje platformę przy pierwszym słuchaczu i zatrzymuje przy ostatnim.
  static final Stream<DevicePosition> _shared =
      _events.receiveBroadcastStream().map((event) {
    final map = (event as Map).cast<String, Object?>();
    return DevicePosition(
      position: LatLng(
        (map['lat']! as num).toDouble(),
        (map['lon']! as num).toDouble(),
      ),
      accuracyM: (map['accuracy'] as num?)?.toDouble(),
      speedMps: (map['speed'] as num?)?.toDouble(),
      headingDeg: (map['bearing'] as num?)?.toDouble(),
    );
  });

  @override
  Stream<DevicePosition> positions() => _shared;
}

/// Źródło sterowane z kodu — testy i podgląd trasy „na sucho”.
class StreamPositionSource implements PositionSource {
  StreamPositionSource(this._stream, {this.permission = true});

  final Stream<DevicePosition> _stream;
  final bool permission;

  @override
  Future<bool> ensurePermission() async => permission;

  @override
  Stream<DevicePosition> positions() => _stream;
}
