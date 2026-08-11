import '../models.dart';

/// Warstwa językowa. Domyślnie wyłączona i domyślnie [NoopAiProvider].
///
/// Kontrakt jest celowo wąski: model **nie dostaje** zadania „podaj
/// współrzędne” i **nie opisuje** trasy, której nie policzył silnik.
/// Halucynacje eliminujemy strukturalnie, nie promptem.
abstract class AiProvider {
  Future<TripIntent> parseIntent(String prompt);

  Future<String> describeRoute(RouteSummary summary);

  bool get isEnabled;
}

class NoopAiProvider implements AiProvider {
  const NoopAiProvider();

  @override
  bool get isEnabled => false;

  @override
  Future<TripIntent> parseIntent(String prompt) async =>
      throw StateError('Warstwa AI jest wyłączona.');

  @override
  Future<String> describeRoute(RouteSummary summary) async =>
      throw StateError('Warstwa AI jest wyłączona.');
}
