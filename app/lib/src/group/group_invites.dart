import 'package:moto_core/moto_core.dart';
import 'package:share_plus/share_plus.dart';

/// Podanie zaproszenia do grupy dalej.
///
/// Osobna klasa z tego samego powodu, co [RouteExport] przy trasach: test
/// ekranu nie ma otwierać systemowego okna udostępniania. Leci **tekst**,
/// nie plik — zaproszenie ma się dać wkleić na czacie i w SMS-ie.
class GroupInvites {
  const GroupInvites();

  /// Link nie wskazuje na żaden serwer: adres brokera i identyfikator tematu
  /// siedzą we fragmencie (`#`), więc nie trafiają ani do logu, ani do
  /// nagłówka `Referer`. Kto zna link, ten jest w grupie — i dlatego link ma
  /// termin ważności.
  /// [subject] — temat wiadomości, gdy zaproszenie nie niesie nazwy.
  Future<void> share(GroupInvite invite, {String subject = 'moto-router'}) async {
    await Share.share(
      invite.toUri().toString(),
      subject: invite.name ?? subject,
    );
  }
}
