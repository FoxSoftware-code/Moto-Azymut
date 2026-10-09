import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/l10n/app_localizations.dart';
import 'package:moto_azymut/main.dart';
import 'package:moto_azymut/src/data/settings_store.dart';
import 'package:moto_azymut/src/settings/appearance_page.dart';
import 'package:moto_azymut/src/text/en_phrases.dart';
import 'package:moto_azymut/src/text/phrases.dart';
import 'package:moto_azymut/src/text/pl_phrases.dart';
import 'package:moto_azymut/src/ui/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _arb(String lang) =>
    jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
        as Map<String, Object?>;

core.Instruction _i({required int sign, String? streetName, int? exitNumber}) =>
    core.Instruction(
      sign: sign,
      text: '',
      distanceM: 0,
      durationS: 0,
      pointIndex: 0,
      streetName: streetName,
      exitNumber: exitNumber,
    );

void main() {
  group('pliki ARB', () {
    final pl = _arb('pl');
    final en = _arb('en');
    final keys = pl.keys.where((k) => !k.startsWith('@')).toSet();

    test('angielski ma każdy klucz polskiego szablonu i nic ponad to', () {
      // gen-l10n przy brakującym kluczu tylko ostrzega i podstawia polski —
      // a angielski użytkownik dostałby wtedy pół ekranu po polsku.
      final enKeys = en.keys.where((k) => !k.startsWith('@')).toSet();
      expect(keys.difference(enKeys), isEmpty, reason: 'brak w app_en.arb');
      expect(enKeys.difference(keys), isEmpty, reason: 'nadmiar w app_en.arb');
    });

    test('te same placeholdery w obu językach', () {
      final placeholder = RegExp(r'\{(\w+)(?=[,}])');
      for (final k in keys) {
        Set<String> names(Map<String, Object?> arb) => {
              for (final m in placeholder.allMatches(arb[k]! as String))
                m.group(1)!,
            };
        expect(names(en), names(pl), reason: k);
      }
    });

    test('w angielskim nie zostało polskie zdanie', () {
      final polish = RegExp('[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]');
      for (final k in keys) {
        // Nazwy języków na liście wyboru są w nich samych, z definicji.
        expect(polish.hasMatch(en[k]! as String), isFalse,
            reason: '$k: ${en[k]}');
      }
    });
  });

  group('wybór języka', () {
    test('polski telefon dostaje polski', () {
      expect(resolveLocale(const [Locale('pl', 'PL')]), const Locale('pl'));
    });

    test('nieobsługiwany język dostaje angielski, nie polski', () {
      expect(resolveLocale(const [Locale('de', 'DE')]), const Locale('en'));
      expect(resolveLocale(null), const Locale('en'));
    });

    test('pierwszy obsługiwany z listy systemu wygrywa', () {
      expect(
        resolveLocale(const [Locale('de'), Locale('pl'), Locale('en')]),
        const Locale('pl'),
      );
    });

    test('zdania i głos idą za językiem', () {
      expect(phrasesFor(const Locale('pl')), same(plPhrases));
      expect(phrasesFor(const Locale('en', 'US')), same(enPhrases));
      expect(enPhrases.speechLocale, startsWith('en'));
      expect(plPhrases.speechLocale, 'pl-PL');
    });
  });

  group('EnManeuverPhrases', () {
    const t = EnManeuverPhrases();

    test('odległość z liczbą mnogą i tą samą siatką zaokrągleń', () {
      expect(t.distance(287), '300 meters');
      expect(t.distance(1000), '1 kilometer');
      expect(t.distance(1500), '1.5 kilometers');
      expect(t.distance(22000), '22 kilometers');
    });

    test('manewr z ulicą i rondo z liczebnikiem porządkowym', () {
      expect(
        t.maneuver(_i(sign: core.ManeuverSign.right, streetName: 'Kwiatowa')),
        'turn right onto Kwiatowa',
      );
      expect(
        t.maneuver(_i(sign: core.ManeuverSign.roundabout, exitNumber: 2)),
        'at the roundabout, take the 2nd exit',
      );
      expect(
        t.maneuver(_i(sign: core.ManeuverSign.roundabout, exitNumber: 11)),
        'at the roundabout, take the 11th exit',
      );
    });

    test('pełna zapowiedź', () {
      expect(
        t.maneuverAhead(_i(sign: core.ManeuverSign.left), 300),
        'in 300 meters, turn left',
      );
      expect(t.maneuverAhead(_i(sign: core.ManeuverSign.left), 10),
          'now turn left');
    });
  });

  group('komunikaty z rdzenia po angielsku', () {
    const m = EnMessagePhrases();

    test('numer punktu liczony od jedynki', () {
      expect(m.routing(const core.PointOutOfRegion(1)), contains('Point 2'));
    });

    test('rola punktu bez nazwy', () {
      expect(
        m.waypointLabel(
            const core.Waypoint(core.LatLng(50, 20),
                kind: core.WaypointKind.finish),
            3),
        'Finish',
      );
    });
  });

  group('cała aplikacja', () {
    testWidgets('telefon po niemiecku dostaje angielski interfejs',
        (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      SharedPreferences.setMockInitialValues({});
      final settings = await SettingsStore.open();

      await tester.pumpWidget(MotoAzymutApp(settings: settings));
      await tester.pumpAndSettle();

      expect(find.text('Instance address'), findsOneWidget);
      expect(find.text('Adres instancji'), findsNothing);
    });

    testWidgets('wymuszony polski wygrywa z językiem systemu', (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      SharedPreferences.setMockInitialValues({'language': 'pl'});
      final settings = await SettingsStore.open();

      await tester.pumpWidget(MotoAzymutApp(settings: settings));
      await tester.pumpAndSettle();

      expect(find.text('Adres instancji'), findsOneWidget);
    });
  });

  testWidgets('ekran wyglądu po angielsku i wybór języka', (tester) async {
    String? chosen = 'pl';
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AppearancePage(
        palette: MotoPalette.azymut,
        themeMode: ThemeMode.system,
        onPalette: (_) {},
        onThemeMode: (_) {},
        languageCode: 'pl',
        onLanguage: (code) => chosen = code,
      ),
    ));

    expect(find.text('Appearance'), findsWidgets);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Wygląd'), findsNothing);

    await tester.ensureVisible(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pump();
    expect(chosen, 'en');

    // „System” na liście języków to wyłączenie wymuszenia, a nie trzeci język.
    await tester.tap(find.text('System').last);
    expect(chosen, isNull);
  });
}
