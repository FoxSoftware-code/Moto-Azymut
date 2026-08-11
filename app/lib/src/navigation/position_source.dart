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

  @override
  Stream<DevicePosition> positions() =>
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
