import 'dart:convert';
import 'dart:io';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Profile czytamy z katalogu `profiles/` w repo — testy pilnują tego
/// samego pliku, który dostaje serwer. Kopia w kodzie Darta rozjechałaby
/// się przy pierwszej kalibracji.
String _load(String id) =>
    File('../../profiles/$id.json').readAsStringSync();

void main() {
  group('RouteProfile', () {
    test('wczytuje wszystkie profile z repo', () {
      for (final id in ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel']) {
        final p = RouteProfile.fromJsonString(id, _load(id));
        expect(p.comment, isNotEmpty, reason: '$id bez _comment');
        expect(p.baseDistanceInfluence, greaterThan(0));
      }
    });

    test('gravel wymaga ostrzeżenia przed użyciem', () {
      // Rdzeń mówi TYLKO że ostrzec trzeba; zdanie („nawierzchnia
      // nieutwardzona…”) składa warstwa językowa aplikacji.
      expect(RouteProfile.fromJsonString('gravel', _load('gravel')).needsWarning,
          isTrue);
      expect(RouteProfile.fromJsonString('curvy', _load('curvy')).needsWarning,
          isFalse);
    });

    test('custom model nie zawiera _comment', () {
      final p = RouteProfile.fromJsonString('curvy', _load('curvy'));
      final model = p.customModel(ProfileTuning.neutral);
      // GraphHopper odrzuca nieznane klucze najwyższego poziomu.
      expect(model.containsKey('_comment'), isFalse);
      expect(model['priority'], isA<List<Object?>>());
    });

    test('neutralne ustawienie zostawia distance_influence z pliku', () {
      final p = RouteProfile.fromJsonString('curvy', _load('curvy'));
      final model = p.customModel(ProfileTuning.neutral);
      expect(model['distance_influence'], closeTo(p.baseDistanceInfluence, 0.001));
    });
  });

  group('ProfileTuning — suwak nadłożenia', () {
    test('większa tolerancja to niższe distance_influence', () {
      const base = 40.0;
      final low = const ProfileTuning(detourTolerance: 0).distanceInfluenceFor(base);
      final mid = const ProfileTuning(detourTolerance: 0.5).distanceInfluenceFor(base);
      final high = const ProfileTuning(detourTolerance: 1).distanceInfluenceFor(base);
      expect(low, greaterThan(mid));
      expect(mid, closeTo(base, 0.001));
      expect(high, lessThan(mid));
    });

    test('nie wychodzi poza zakres akceptowany przez silnik', () {
      for (final base in [1.0, 15.0, 90.0, 200.0]) {
        for (final t in [0.0, 0.25, 0.5, 0.75, 1.0]) {
          final v = ProfileTuning(detourTolerance: t).distanceInfluenceFor(base);
          expect(v, inInclusiveRange(1, 200));
        }
      }
    });
  });

  group('ProfileTuning — suwak krętości', () {
    final curvy = RouteProfile.fromJsonString('curvy', _load('curvy'));

    List<Map<String, Object?>> priority(ProfileTuning t) =>
        (curvy.customModel(t)['priority'] as List)
            .cast<Map<String, Object?>>();

    double multiplierFor(ProfileTuning t, String needle) {
      final st = priority(t).firstWhere(
          (s) => '${s['if']}'.contains(needle));
      return double.parse('${st['multiply_by']}');
    }

    test('neutralnie nie rusza mnożników', () {
      expect(multiplierFor(ProfileTuning.neutral, 'curvature >= 0.95'),
          closeTo(0.05, 0.0001));
    });

    test('agresywniej = mocniejsza kara dla dróg prostych', () {
      final soft = multiplierFor(const ProfileTuning(curviness: 0), 'curvature >= 0.95');
      final hard = multiplierFor(const ProfileTuning(curviness: 1), 'curvature >= 0.95');
      expect(hard, lessThan(0.05));
      expect(soft, greaterThan(0.05));
    });

    test('nie rusza reguł niezwiązanych z krętością', () {
      // Zakaz autostrady ma zostać zakazem niezależnie od suwaka.
      final st = priority(const ProfileTuning(curviness: 1))
          .firstWhere((s) => '${s['if']}'.contains('MOTORWAY'));
      expect(double.parse('${st['multiply_by']}'), closeTo(0.01, 0.0001));
    });

    test('nie generuje mnożnika 0 ani powyżej 1', () {
      for (final c in [0.0, 0.5, 1.0]) {
        for (final st in priority(ProfileTuning(curviness: c))) {
          final v = double.tryParse('${st['multiply_by']}');
          if (v == null) continue;
          expect(v, inInclusiveRange(0, 1));
        }
      }
    });

    test('wynik nadal jest poprawnym JSON-em', () {
      final encoded = jsonEncode(curvy.customModel(const ProfileTuning(curviness: 0.8)));
      expect(jsonDecode(encoded), isA<Map<String, Object?>>());
    });
  });
}
