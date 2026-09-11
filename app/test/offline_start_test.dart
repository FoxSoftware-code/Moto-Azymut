import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_router/main.dart';
import 'package:moto_router/src/data/instance_config.dart';
import 'package:moto_router/src/data/settings_store.dart';
import 'package:moto_router/src/planner/planner_page.dart';
import 'package:moto_router/src/settings/instance_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Start bez zasięgu.
///
/// W teście widgetowym Flutter podstawia klienta HTTP, który na wszystko
/// odpowiada błędem — czyli sonda `instance.json` pada dokładnie tak, jak
/// pada w terenie. To jest ta ścieżka, którą tu sprawdzamy.
const _snapshot = '{"name":"Domowa","region":"Polska",'
    '"capabilities":{"tiles":true,"geocoding":true},'
    '"endpoints":{"tiles":"/tiles","geocode":"/geocode"},'
    '"profiles":["curvy"]}';

void main() {
  testWidgets('z zapamiętanym opisem aplikacja wstaje bez instancji',
      (tester) async {
    // Cały tryb offline leży na telefonie, ale wejście do niego prowadziło
    // przez jedno zapytanie HTTP. Bez tego testu regresja jest niewidoczna
    // wszędzie poza terenem bez zasięgu.
    SharedPreferences.setMockInitialValues({
      'instance_url': 'http://192.168.1.10:8080',
      'instance_json': _snapshot,
    });
    final settings = await SettingsStore.open();

    await tester.pumpWidget(MotoRouterApp(settings: settings));
    await tester.pumpAndSettle();

    expect(find.byType(PlannerPage), findsOneWidget);
    expect(find.byType(InstancePage), findsNothing);
    expect(find.text('Offline'), findsOneWidget,
        reason: 'użytkownik musi wiedzieć, że zdolności są z pamięci');
  });

  testWidgets('bez zapamiętanego opisu dalej pytamy o adres', (tester) async {
    SharedPreferences.setMockInitialValues({
      'instance_url': 'http://192.168.1.10:8080',
    });
    final settings = await SettingsStore.open();

    await tester.pumpWidget(MotoRouterApp(settings: settings));
    await tester.pumpAndSettle();

    expect(find.byType(InstancePage), findsOneWidget);
    expect(find.textContaining('Nie udało się połączyć'), findsWidgets,
        reason: 'w milczeniu wygląda to jak pierwsze uruchomienie');
  });

  test('opis instancji przeżywa zapis i odczyt', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.open();
    final url = Uri.parse('http://192.168.1.10:8080');

    await settings.rememberInstance(url, _snapshot);
    expect(settings.instanceUrl, url);
    expect(settings.instanceSnapshot, _snapshot);

    final restored = InstanceConfig.fromJson(url, settings.instanceSnapshot!);
    expect(restored.name, 'Domowa');
    expect(restored.can('tiles'), isTrue);
    expect(restored.profileIds, ['curvy']);
    expect(restored.raw, _snapshot,
        reason: 'ponowny zapis tego samego opisu musi być tożsamościowy');
  });

  test('zmiana instancji kasuje zapamiętany opis', () async {
    // Opis opisuje **ten** adres. Po przesiadce na inny serwer obiecywałby
    // zdolności, których nowy może nie mieć.
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.open();

    await settings.rememberInstance(
        Uri.parse('http://192.168.1.10:8080'), _snapshot);
    await settings.setInstanceUrl(null);

    expect(settings.instanceUrl, isNull);
    expect(settings.instanceSnapshot, isNull);
  });
}
