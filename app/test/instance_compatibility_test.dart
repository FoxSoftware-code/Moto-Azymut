import 'package:flutter_test/flutter_test.dart';
import 'package:moto_router/src/data/instance_compatibility.dart';
import 'package:moto_router/src/data/instance_config.dart';

void main() {
  group('InstanceConfig.fromJson', () {
    test('parsuje api_version i privacy.model', () {
      final config = InstanceConfig.fromJson(
        Uri.parse('https://example.org'),
        '''
        {
          "name": "Test",
          "api_version": 1,
          "privacy": { "model": "reference_ephemeral" }
        }
        ''',
      );
      expect(config.apiVersion, 1);
      expect(config.privacyModel, PrivacyModel.referenceEphemeral);
    });

    test('brak pól → operator_ephemeral i brak wersji', () {
      final config = InstanceConfig.fromJson(
        Uri.parse('https://example.org'),
        '{"name": "Stara"}',
      );
      expect(config.apiVersion, isNull);
      expect(config.privacyModel, PrivacyModel.operatorEphemeral);
    });

    test('nieznany privacy.model → operator_ephemeral', () {
      final config = InstanceConfig.fromJson(
        Uri.parse('https://example.org'),
        '{"privacy": {"model": "cos_innego"}}',
      );
      expect(config.privacyModel, PrivacyModel.operatorEphemeral);
    });
  });

  group('InstanceCompatibility', () {
    test('zgodna wersja', () {
      final compat = InstanceCompatibility(
        InstanceConfig(
          baseUrl: Uri.parse('http://localhost'),
          apiVersion: kClientApiVersion,
          capabilities: {'ai': true, 'poi': true},
        ),
      );
      expect(compat.status, ApiCompatibility.compatible);
      expect(compat.supportsSentencePlanning, isTrue);
    });

    test('brak api_version → starsza instancja', () {
      final compat = InstanceCompatibility(
        InstanceConfig(baseUrl: Uri.parse('http://localhost')),
      );
      expect(compat.status, ApiCompatibility.serverTooOld);
      expect(compat.supportsSentencePlanning, isFalse);
    });

    test('wyższa wersja serwera → zaktualizuj aplikację', () {
      final compat = InstanceCompatibility(
        InstanceConfig(
          baseUrl: Uri.parse('http://localhost'),
          apiVersion: kClientApiVersion + 1,
        ),
      );
      expect(compat.status, ApiCompatibility.appTooOld);
    });
  });
}
