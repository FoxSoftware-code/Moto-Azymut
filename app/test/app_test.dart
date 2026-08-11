import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_router/main.dart';
import 'package:moto_router/src/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Testy korzenia aplikacji. Krótkie, ale pilnują rzeczy, której nie widać
/// w żadnym teście pojedynczego ekranu.
void main() {
  testWidgets('ekrany otwierane z poziomu aplikacji idą przez navigatorKey',
      (tester) async {
    // `context` stanu [MotoRouterApp] siedzi NAD [MaterialApp], więc
    // `Navigator.of(context)` z tego miejsca wywala aplikację w chwili
    // otwarcia ekranu regionów („Navigator operation requested with
    // a context that does not include a Navigator"). Klucz jest jedynym
    // wyjściem i musi tam zostać.
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.open();

    await tester.pumpWidget(MotoRouterApp(settings: settings));

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.navigatorKey, isNotNull);
  });

  testWidgets('bez adresu instancji aplikacja pyta o adres', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await SettingsStore.open();

    await tester.pumpWidget(MotoRouterApp(settings: settings));
    await tester.pump();

    expect(find.byType(TextField), findsWidgets,
        reason: 'żadnego serwera nie ma wpisanego w kod');
  });
}
