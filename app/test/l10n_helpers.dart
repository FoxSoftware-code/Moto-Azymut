import 'package:flutter/widgets.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';

/// Język testów widgetowych. Polski, bo to podstawowy język produktu
/// i asercje w testach szukają polskich napisów — angielski ma własne testy
/// (`l10n_test.dart`).
const testLocale = Locale('pl');

const testDelegates = AppLocalizations.localizationsDelegates;

const testLocales = AppLocalizations.supportedLocales;
