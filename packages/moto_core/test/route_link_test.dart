import 'dart:convert';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  const plan = SharedPlan(
    waypoints: [LatLng(50.8661, 20.6286), LatLng(50.7, 20.4), LatLng(49.6, 22.05)],
    profileId: 'curvy_hills',
    tuning: ProfileTuning(curviness: 0.8, detourTolerance: 0.35),
    avoid: ['motorways', 'unpaved'],
    name: 'Bieszczady; dzień 2',
  );

  test('link wraca tym, czym był — punkty, profil, suwaki, zakazy', () {
    final back = SharedPlan.parse(plan.toUri().toString());

    expect(back.waypoints.length, 3);
    expect(back.waypoints.first.lat, closeTo(50.8661, 1e-5));
    expect(back.waypoints.last.lon, closeTo(22.05, 1e-5));
    expect(back.profileId, 'curvy_hills');
    expect(back.tuning.curviness, closeTo(0.8, 0.005));
    expect(back.tuning.detourTolerance, closeTo(0.35, 0.005));
    expect(back.avoid, ['motorways', 'unpaved']);
    // Średnik jest separatorem ładunku — nazwa z nim w środku nie może
    // rozjechać reszty pól.
    expect(back.name, 'Bieszczady; dzień 2');
    expect(back.isLoop, isFalse);
  });

  test('ładunek siedzi we fragmencie, nie w zapytaniu', () {
    final uri = plan.toUri(base: Uri.parse('https://moto.example/plan'));

    expect(uri.fragment, isNotEmpty);
    expect(uri.query, isEmpty);
    expect(uri.toString(), startsWith('https://moto.example/plan#'));
  });

  test('bez adresu instancji link ma własny schemat aplikacji', () {
    expect(plan.toUri().scheme, SharedPlan.scheme);
  });

  test('pętla zostaje pętlą po drugiej stronie', () {
    const loop = SharedPlan(
      waypoints: [LatLng(50.0, 20.0), LatLng(50.2, 20.3), LatLng(50.0, 20.0)],
      loopDistanceM: 180000,
    );

    final back = SharedPlan.parse(loop.toUri().toString());
    expect(back.isLoop, isTrue);
    expect(back.loopDistanceM, 180000);
  });

  test('link wyłuskuje się ze zdania, bo komunikatory doklejają tekst', () {
    final text = 'Jedziemy w sobotę: ${plan.toUri()} — start 8:00';
    expect(SharedPlan.parse(text).waypoints.length, 3);
  });

  test('sam ładunek, wklejony bez adresu, też się otwiera', () {
    expect(SharedPlan.parse(plan.encodePayload()).profileId, 'curvy_hills');
  });

  test('śmieci nie udają trasy', () {
    expect(SharedPlan.tryParse('https://example.com/blog'), isNull);
    expect(SharedPlan.tryParse(''), isNull);
    expect(SharedPlan.tryParse('motoazymut://plan#!!!!'), isNull);
  });

  test('nowszy format mówi wprost, że jest nowszy', () {
    final future = plan.toUri().toString().replaceFirst(
          plan.encodePayload(),
          _payloadWithVersion(9),
        );
    expect(
      () => SharedPlan.parse(future),
      throwsA(isA<FormatException>().having(
        (e) => e.message, 'message', contains('nowszej wersji'))),
    );
  });

  test('jeden punkt to nie trasa', () {
    const single = SharedPlan(waypoints: [LatLng(50.0, 20.0)]);
    expect(SharedPlan.tryParse(single.toUri().toString()), isNull);
  });

  test('plan wchodzi do planera jako start, przelot i meta', () {
    final points = plan.toWaypoints();
    expect(points.first.kind, WaypointKind.start);
    expect(points[1].kind, WaypointKind.via);
    expect(points.last.kind, WaypointKind.finish);
  });
}

/// Ten sam ładunek, ale z podbitym numerem wersji formatu.
String _payloadWithVersion(int version) {
  const plan = SharedPlan(
    waypoints: [LatLng(50.8661, 20.6286), LatLng(50.7, 20.4), LatLng(49.6, 22.05)],
    profileId: 'curvy_hills',
    tuning: ProfileTuning(curviness: 0.8, detourTolerance: 0.35),
    avoid: ['motorways', 'unpaved'],
    name: 'Bieszczady; dzień 2',
  );
  final fields = utf8
      .decode(base64Url.decode(base64Url.normalize(plan.encodePayload())))
      .split(';');
  fields[0] = '$version';
  return base64Url.encode(utf8.encode(fields.join(';'))).replaceAll('=', '');
}
