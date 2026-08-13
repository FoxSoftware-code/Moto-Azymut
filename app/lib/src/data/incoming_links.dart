import 'package:flutter/services.dart';
import 'package:moto_core/moto_core.dart';

/// Czy ten link jest zaproszeniem do grupy, a nie planem trasy.
///
/// Oba rodzaje linków mają ten sam schemat (`motorouter://`) i oba wożą
/// base64 we fragmencie — różni je **wyłącznie host**. Rozstrzygamy więc po
/// nim, a nie po tym, który parser się zgodzi: `GroupInvite._extractPayload`
/// przyjmuje dowolny `schemat://…#ładunek` i dziś odrzuca plan trasy tylko
/// dlatego, że ładunek ma inny kształt. To zbieg okoliczności, nie kontrakt —
/// wystarczy zmiana formatu po jednej stronie, żeby trasa z czatu zaczęła
/// otwierać pustą grupę.
bool isGroupLink(String link) =>
    Uri.tryParse(link.trim())?.host == GroupInvite.host;

/// Linki przychodzące z systemu — trasa, którą ktoś przysłał na czacie.
///
/// Abstrakcja z tego samego powodu, co [PositionSource]: otwieranie linku
/// ma się dać przetestować bez Androida, a implementacja platformowa ma
/// być wymienna.
abstract class IncomingLinks {
  /// Link, którym aplikację uruchomiono. Konsumowany raz — inaczej ta sama
  /// trasa wskakiwałaby po każdym obrocie ekranu.
  Future<String?> takeInitial();

  /// Linki dochodzące do już działającej aplikacji.
  Stream<String> links();
}

/// Własny kanał do intentu `ACTION_VIEW`.
///
/// **Świadomie bez wtyczki** (`uni_links`, `app_links`): to kilkanaście
/// linii Kotlina, a każda kolejna zależność to kolejna rzecz do
/// audytu przed F-Droidem (ARCHITECTURE.md → „Gotowość na F-Droid”).
/// Ta sama decyzja, co przy lokalizacji.
class PlatformIncomingLinks implements IncomingLinks {
  const PlatformIncomingLinks();

  static const _methods = MethodChannel('org.motorouter/links');
  static const _events = EventChannel('org.motorouter/links_events');

  @override
  Future<String?> takeInitial() async {
    try {
      return await _methods.invokeMethod<String>('takeInitialLink');
    } on Object catch (_) {
      // Platforma bez tego kanału (iOS w fazie 5, testy) po prostu nie ma
      // linku startowego. To nie jest awaria aplikacji.
      return null;
    }
  }

  @override
  Stream<String> links() => _events
      .receiveBroadcastStream()
      .where((event) => event is String)
      .cast<String>()
      .handleError((Object _) {});
}

/// Źródło sterowane z kodu — testy i podgląd „na sucho”.
class StreamIncomingLinks implements IncomingLinks {
  StreamIncomingLinks(this._stream, {String? initial}) : _initial = initial;

  final Stream<String> _stream;
  String? _initial;

  @override
  Future<String?> takeInitial() async {
    final link = _initial;
    _initial = null;
    return link;
  }

  @override
  Stream<String> links() => _stream;
}
