import 'dart:io';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Jak `profiles_test.dart`: czytamy te same pliki, które trafiają do
/// assetów aplikacji. Kopia w kodzie rozjechałaby się przy pierwszej
/// kalibracji, a kalibracja tych profili to robota na kilka wyjazdów.
String _load(String id) =>
    File('../../profiles/offline/$id.json').readAsStringSync();

OfflineProfile _profile(String id) =>
    OfflineProfile.fromJsonString(id, _load(id));

const _wszystkie = ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'];

void main() {
  group('OfflineProfile', () {
    test('wczytuje wszystkie profile offline z repo', () {
      for (final id in _wszystkie) {
        final p = _profile(id);
        expect(p.costing, 'motorcycle', reason: id);
        expect(p.baseCostingOptions, isNotEmpty, reason: id);
        // To zdanie jest jedynym, co użytkownik przeczyta o różnicy wobec
        // trasy z instancji. Cicha degradacja jest gorsza od gorszej trasy.
        expect(p.difference.length, greaterThan(10), reason: '$id bez difference');
      }
    });

    test('każdy profil online ma parę offline', () {
      // Ten sam warunek pilnuje validate_offline_profiles.py w CI — tutaj
      // po to, żeby `dart test` też nie przepuścił dodanego profilu bez pary.
      final online = Directory('../../profiles')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .map((f) => f.uri.pathSegments.last.replaceAll('.json', ''))
          .toSet();
      final offline = Directory('../../profiles/offline')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .map((f) => f.uri.pathSegments.last.replaceAll('.json', ''))
          .toSet();

      expect(offline, online);
    });

    test('curvy_hills schodzi do curvy, bo offline nie zna nachyleń', () {
      final p = _profile('curvy_hills');

      expect(p.isDegraded, isTrue);
      expect(p.degradedTo, 'curvy');
      expect(p.difference, contains('nachyle'));
    });

    test('direct w ogóle nie wstrzykuje korytarzy', () {
      final p = _profile('direct');

      expect(p.baseCorridors.enabled, isFalse);
      expect(p.corridors(ProfileTuning.neutral).enabled, isFalse);
    });

    test('gravel filtruje korytarze po nawierzchni', () {
      final p = _profile('gravel');

      expect(p.baseCorridors.surfaces, contains('gravel'));
      expect(p.corridors(ProfileTuning.neutral).surfaces, contains('dirt'));
    });
  });

  group('suwaki', () {
    test('neutralne ustawienie nie rusza pokręteł z pliku', () {
      final p = _profile('curvy');
      final opts = p.costingOptions(ProfileTuning.neutral);

      for (final entry in p.baseCostingOptions.entries) {
        expect(opts[entry.key], closeTo(entry.value, 1e-9), reason: entry.key);
      }
      expect(opts.containsKey('shortest'), isFalse);
    });

    test('wyższa krętość mocniej ucieka od dróg głównych', () {
      final p = _profile('curvy');

      double highways(double curviness) =>
          p.costingOptions(ProfileTuning(curviness: curviness))['use_highways']
              as double;

      // Monotonicznie w dół: im bardziej kręto, tym mniej chętnie na główne.
      expect(highways(0.9), lessThan(highways(0.5)));
      expect(highways(0.5), lessThan(highways(0.1)));
    });

    test('wyższa krętość chętniej schodzi na boczne', () {
      final p = _profile('curvy');

      double trails(double curviness) =>
          p.costingOptions(ProfileTuning(curviness: curviness))['use_trails']
              as double;

      expect(trails(0.9), greaterThan(trails(0.5)));
      expect(trails(0.5), greaterThan(trails(0.1)));
    });

    test('pokrętła zostają w zakresie <0,1> na krańcach skali', () {
      for (final id in _wszystkie) {
        final p = _profile(id);
        for (final curviness in [0.0, 0.25, 0.5, 0.75, 1.0]) {
          final opts = p.costingOptions(ProfileTuning(curviness: curviness));
          for (final entry in opts.entries) {
            if (entry.key == 'top_speed' || entry.key == 'shortest') continue;
            final value = entry.value as double;
            expect(value, inInclusiveRange(0.0, 1.0),
                reason: '$id / ${entry.key} przy curviness=$curviness');
          }
        }
      }
    });

    test('sufit prędkości nie zależy od suwaka krętości', () {
      final p = _profile('curvy');

      expect(p.costingOptions(const ProfileTuning(curviness: 0))['top_speed'],
          p.costingOptions(const ProfileTuning(curviness: 1))['top_speed']);
    });

    test('wyższa krętość zagęszcza korytarze i zaostrza próg', () {
      final p = _profile('curvy');

      final luzno = p.corridors(const ProfileTuning(curviness: 0.1));
      final ostro = p.corridors(const ProfileTuning(curviness: 0.9));

      // Gęściej po korytarzach = więcej zakrętów. To jest właściwy nośnik
      // krętości offline, bo pokrętła Valhalli nie mają czym.
      expect(ostro.spacingM, lessThan(luzno.spacingM));
      expect(ostro.maxCurvature, lessThan(luzno.maxCurvature));
    });

    test('większe nadłożenie szuka korytarzy dalej', () {
      final p = _profile('curvy');

      expect(
        p.corridors(const ProfileTuning(detourTolerance: 0.9)).radiusM,
        greaterThan(p.corridors(const ProfileTuning(detourTolerance: 0.5)).radiusM),
      );
    });

    test('promień nie przekracza sufitu z corridor_server.py', () {
      for (final id in _wszystkie) {
        final p = _profile(id);
        expect(
          p.corridors(const ProfileTuning(detourTolerance: 1.0)).radiusM,
          lessThanOrEqualTo(50000.0),
          reason: id,
        );
      }
    });

    test('suwak nadłożenia na zerze prosi o najkrótszą i gasi korytarze', () {
      final p = _profile('curvy');
      const skrot = ProfileTuning(detourTolerance: 0.0);

      // Nadkładanie drogi za zakrętami jest dokładnie tym, czego użytkownik
      // odmówił, przesuwając suwak do zera.
      expect(p.costingOptions(skrot)['shortest'], isTrue);
      expect(p.corridors(skrot).enabled, isFalse);
      expect(p.corridors(skrot).maxVia, 0);
    });

    test('środek skali nie prosi o najkrótszą', () {
      final p = _profile('curvy');

      expect(
        p.costingOptions(ProfileTuning.neutral).containsKey('shortest'),
        isFalse,
      );
      expect(p.corridors(ProfileTuning.neutral).enabled, isTrue);
    });
  });
}
