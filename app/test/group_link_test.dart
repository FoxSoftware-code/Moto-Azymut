import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/data/incoming_links.dart';

final _invite = GroupInvite(
  broker: Uri.parse('ws://192.168.1.10:8080/mqtt'),
  topicId: 'abc123',
  expiresAt: DateTime.utc(2026, 8, 12, 20),
);

void main() {
  test('zaproszenie do grupy jest rozpoznane', () {
    expect(isGroupLink(_invite.toUri().toString()), isTrue);
  });

  // Regresja na rozdzial, ktory latwo „uproscic" do samego parsera. Oba linki
  // maja ten sam schemat i oba wioza base64 we fragmencie; dzis parser grupy
  // odrzuca plan tylko dlatego, ze ladunek ma inny ksztalt - a to zbieg
  // okolicznosci, nie kontrakt.
  test('plan trasy nie jest zaproszeniem do grupy', () {
    final plan = const SharedPlan(
      waypoints: [
        LatLng(50.0, 20.0),
        LatLng(50.5, 20.5),
      ],
      profileId: 'curvy',
    ).toUri().toString();

    expect(isGroupLink(plan), isFalse);
    // Host jest jedyna rzecza, ktora te dwa linki rozroznia w sposob zamierzony.
    expect(Uri.parse(plan).host, isNot(GroupInvite.host));
  });

  test('spacje wokol linku nie psuja rozpoznania', () {
    expect(isGroupLink('  ${_invite.toUri()}  '), isTrue);
  });

  test('cudzy link nie jest zaproszeniem', () {
    expect(isGroupLink('https://example.org/cos#abc'), isFalse);
    expect(isGroupLink('nie-link'), isFalse);
  });
}
