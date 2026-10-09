import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/src/data/instance_config.dart';
import 'package:moto_azymut/src/group/group_controller.dart';
import 'package:moto_azymut/src/group/group_invites.dart';
import 'package:moto_azymut/src/group/group_page.dart';
import 'package:moto_azymut/src/text/pl_phrases.dart';
import 'package:moto_azymut/src/navigation/position_source.dart';
import 'package:moto_azymut/src/ui/ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'l10n_helpers.dart';

class _Transport implements GroupTransport {
  final _incoming = StreamController<GroupMessage>.broadcast();
  bool up = true;

  @override
  bool get connected => up;

  @override
  Future<void> connect({
    required Uri broker,
    required String clientId,
    required String topicFilter,
  }) async {}

  @override
  Future<void> publish(String topic, String payload) async {}

  @override
  Stream<GroupMessage> messages() => _incoming.stream;

  @override
  Future<void> disconnect() async => up = false;

  void deliver(GroupMessage message) => _incoming.add(message);
}

class _Positions implements PositionSource {
  final controller = StreamController<DevicePosition>.broadcast();

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Stream<DevicePosition> positions() => controller.stream;
}

/// Podstawione udostępnianie — test nie ma otwierać systemowego okna.
class _Invites implements GroupInvites {
  final List<GroupInvite> shared = [];

  @override
  Future<void> share(GroupInvite invite, {String subject = ''}) async =>
      shared.add(invite);
}

final _invite = GroupInvite(
  broker: Uri.parse('ws://192.168.1.10:8080/mqtt'),
  topicId: 'abc123',
  expiresAt: DateTime.utc(2026, 8, 12, 20),
);

Future<(GroupController, _Transport, _Positions)> _pump(
  WidgetTester tester, {
  _Invites? invites,
  Future<void> Function()? onLeave,
  PrivacyModel privacyModel = PrivacyModel.operatorEphemeral,
}) async {
  final transport = _Transport();
  final positions = _Positions();
  final controller = GroupController(
    transport: transport,
    positions: positions,
    invite: _invite,
    riderId: 'ja',
    label: 'JA',
    tick: const Duration(seconds: 30),
  );
  await controller.join();
  await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
    theme: motoTheme(MotoPalette.ziemia, Brightness.light),
    home: GroupPage(
      controller: controller,
      invite: _invite,
      privacyModel: privacyModel,
      invites: invites ?? const GroupInvites(),
      onLeave: onLeave,
    ),
  ));
  await tester.pump();
  return (controller, transport, positions);
}

void main() {
  testWidgets('sam w grupie widzi, jak kogoś wpuścić', (tester) async {
    final (controller, _, _) = await _pump(tester);
    expect(find.text('Jesteś sam w grupie'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    controller.dispose();
  });

  testWidgets('uczestnicy stoją w kolejności kolumny', (tester) async {
    final (controller, transport, positions) = await _pump(tester);
    positions.controller.add(const DevicePosition(position: LatLng(50.0, 20.0)));
    await tester.pump();

    transport.deliver(GroupMessage(
      riderId: 'daleki',
      position: const LatLng(50.02, 20.0),
      at: DateTime.now(),
      label: 'DA',
    ));
    transport.deliver(GroupMessage(
      riderId: 'bliski',
      position: const LatLng(50.001, 20.0),
      at: DateTime.now(),
      label: 'BL',
    ));
    await tester.pump();
    await tester.pump();

    expect(controller.riderCount, 2);
    // „DA" pojawia sie tez w podsumowaniu „zamyka kolumne", wiec porownujemy
    // wylacznie wiersze listy.
    final bliski = tester.getTopLeft(find.text('BL').first).dy;
    final daleki = tester.getTopLeft(find.text('DA').first).dy;
    expect(bliski, lessThan(daleki));
    // Bez policzonej trasy kolejność jest przybliżeniem i ekran ma o tym mówić.
    expect(find.textContaining('kolejność jest przybliżona'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('stara pozycja jest wyszarzona, nie znika', (tester) async {
    final (controller, transport, positions) = await _pump(tester);
    positions.controller.add(const DevicePosition(position: LatLng(50.0, 20.0)));
    await tester.pump();

    transport.deliver(GroupMessage(
      riderId: 'kuba',
      position: const LatLng(50.001, 20.0),
      at: DateTime.now().subtract(const Duration(minutes: 2)),
      label: 'KU',
    ));
    await tester.pump();
    await tester.pump();

    expect(find.text('KU'), findsOneWidget);
    expect(find.textContaining('ostatnio widziany'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('wysłanie linku idzie przez wstrzyknięte udostępnianie',
      (tester) async {
    final invites = _Invites();
    final (controller, _, _) = await _pump(tester, invites: invites);
    // Zaproszenie siedzi pod uczestnikami, wiec na telefonie trzeba do niego
    // dojechac - test robi to samo, co palec.
    await tester.ensureVisible(find.text('Wyślij link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wyślij link'));
    await tester.pump();
    expect(invites.shared.single.topicId, 'abc123');
    controller.dispose();
  });

  testWidgets('wyjście z grupy melduje się na zewnątrz', (tester) async {
    var wyszedl = false;
    final (controller, _, _) =
        await _pump(tester, onLeave: () async => wyszedl = true);
    await tester.tap(find.text('Wyjdź z grupy'));
    await tester.pump();
    expect(wyszedl, isTrue);
    controller.dispose();
  });

  // Bez tego zdania funkcja wygląda na zepsutą dokładnie wtedy, gdy działa.
  testWidgets('ekran mówi wprost o pozycji przy zgaszonym ekranie',
      (tester) async {
    final (controller, _, _) = await _pump(tester);
    expect(find.textContaining('przy zgaszonym ekranie'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('referencyjna instancja — stanowcze copy prywatności',
      (tester) async {
    final (controller, _, _) = await _pump(
      tester,
      privacyModel: PrivacyModel.referenceEphemeral,
    );
    expect(
        find.text(const PlStatusPhrases()
            .groupPrivacySubtitle(PrivacyModel.referenceEphemeral)),
        findsOneWidget);
    controller.dispose();
  });

  testWidgets('instancja operatora — deklaratywne copy prywatności',
      (tester) async {
    final (controller, _, _) = await _pump(tester);
    expect(
        find.text(const PlStatusPhrases()
            .groupPrivacySubtitle(PrivacyModel.operatorEphemeral)),
        findsOneWidget);
    controller.dispose();
  });
}
