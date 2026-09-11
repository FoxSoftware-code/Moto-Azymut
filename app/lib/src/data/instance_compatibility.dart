import 'instance_config.dart';

/// Wersja API, z którą ta aplikacja potrafi rozmawiać.
const kClientApiVersion = 1;

enum ApiCompatibility {
  /// `api_version` instancji zgadza się z aplikacją.
  compatible,

  /// Instancja nie deklaruje wersji albo jest niższa niż aplikacja.
  serverTooOld,

  /// Instancja wymaga nowszej aplikacji.
  appTooOld,
}

/// Porównanie wersji API z handshake'u `instance.json`.
class InstanceCompatibility {
  const InstanceCompatibility(this.config);

  final InstanceConfig config;

  int get serverVersion => config.apiVersion ?? 0;

  ApiCompatibility get status {
    if (serverVersion < kClientApiVersion) return ApiCompatibility.serverTooOld;
    if (serverVersion > kClientApiVersion) return ApiCompatibility.appTooOld;
    return ApiCompatibility.compatible;
  }

  bool get isCompatible => status == ApiCompatibility.compatible;

  /// Planowanie zdaniem wymaga aktualnej wersji API oraz endpointów POI/AI.
  bool get supportsSentencePlanning =>
      isCompatible && config.can('ai') && config.can('poi');
}
