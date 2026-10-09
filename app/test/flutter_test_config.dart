import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// Wspólna konfiguracja testów: telefon „po polsku”.
///
/// Aplikacja bierze język z systemu, a środowisko testowe udaje `en_US` —
/// bez tego każdy test całej aplikacji dostawałby angielski interfejs,
/// a asercje szukają polskich napisów. Angielski sprawdza `l10n_test.dart`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher
      .localesTestValue = const [Locale('pl', 'PL')];
  await testMain();
}
