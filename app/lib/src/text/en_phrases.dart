import 'package:moto_core/moto_core.dart' as core;

import '../data/instance_compatibility.dart';
import '../data/instance_config.dart';
import '../data/region_store.dart';
import '../group/mqtt_group_transport.dart';
import 'phrases.dart';

/// Angielskie zapowiedzi nawigacji.
///
/// Jednostki zostają metryczne: aplikacja jeździ po Europie, a mila
/// w zapowiedzi przy znakach w kilometrach tylko by myliła.
class EnManeuverPhrases extends ManeuverPhrases {
  const EnManeuverPhrases();

  @override
  String get offRoute => 'You are off route';

  @override
  String get arrived => 'You have arrived';

  @override
  String maneuver(core.Instruction instruction) {
    final street = instruction.streetName;
    final hasStreet = street != null && street.trim().isNotEmpty;

    final base = switch (instruction.sign) {
      core.ManeuverSign.sharpLeft => 'turn sharp left',
      core.ManeuverSign.left => 'turn left',
      core.ManeuverSign.slightLeft => 'bear left',
      core.ManeuverSign.straight => 'continue straight',
      core.ManeuverSign.slightRight => 'bear right',
      core.ManeuverSign.right => 'turn right',
      core.ManeuverSign.sharpRight => 'turn sharp right',
      core.ManeuverSign.keepLeft => 'keep left',
      core.ManeuverSign.keepRight => 'keep right',
      core.ManeuverSign.uturn => 'make a U-turn',
      core.ManeuverSign.finish => 'you have arrived',
      core.ManeuverSign.via => 'waypoint',
      core.ManeuverSign.roundabout => _roundabout(instruction.exitNumber),
      // Tekst silnika jest w języku instancji — lepszy niż nic, ale tylko
      // gdy nie ma znaku, który umiemy powiedzieć sami.
      _ => instruction.text.isEmpty ? 'continue' : instruction.text,
    };

    if (!hasStreet ||
        instruction.sign == core.ManeuverSign.finish ||
        instruction.sign == core.ManeuverSign.via) {
      return base;
    }
    if (instruction.sign == core.ManeuverSign.straight) return '$base on $street';
    if (instruction.sign == core.ManeuverSign.roundabout) return '$base onto $street';
    return '$base onto $street';
  }

  String _roundabout(int? exit) {
    if (exit == null || exit <= 0) return 'at the roundabout, exit';
    return 'at the roundabout, take the ${_ordinal(exit)} exit';
  }

  static String _ordinal(int n) {
    final lastTwo = n % 100;
    if (lastTwo >= 11 && lastTwo <= 13) return '${n}th';
    return switch (n % 10) {
      1 => '${n}st',
      2 => '${n}nd',
      3 => '${n}rd',
      _ => '${n}th',
    };
  }

  @override
  String maneuverAhead(core.Instruction instruction, double distanceM) {
    final what = maneuver(instruction);
    if (distanceM < 30) {
      return instruction.sign == core.ManeuverSign.finish ? what : 'now $what';
    }
    return 'in ${distance(distanceM)}, $what';
  }

  /// Ta sama siatka zaokrągleń co po polsku — kierowca i tak nie odróżni
  /// 280 od 300 metrów.
  @override
  String distance(double meters) {
    if (meters >= 1000) {
      final km = meters / 1000;
      if (km >= 10) return _unit(km.round(), 'kilometer');
      final rounded = (km * 2).round() / 2;
      if (rounded == rounded.roundToDouble()) {
        return _unit(rounded.round(), 'kilometer');
      }
      return '${rounded.toStringAsFixed(1)} kilometers';
    }
    final step = meters >= 300 ? 100.0 : (meters >= 100 ? 50.0 : 10.0);
    return _unit(((meters / step).round() * step).round(), 'meter');
  }

  static String _unit(int n, String unit) => n == 1 ? '1 $unit' : '$n ${unit}s';
}

/// Angielskie nazwy i zapowiedzi ostrzeżeń.
class EnHazardPhrases extends HazardPhrases {
  const EnHazardPhrases();

  @override
  String label(core.HazardKind kind) => switch (kind) {
        core.HazardKind.speedCamera => 'Speed camera',
        core.HazardKind.sectionControl => 'Average speed check',
        core.HazardKind.redLight => 'Red light camera',
        core.HazardKind.levelCrossing => 'Level crossing',
        core.HazardKind.sharpCurve => 'Sharp bend',
        core.HazardKind.dangerousJunction => 'Dangerous junction',
        core.HazardKind.animalCrossing => 'Animal crossing',
        core.HazardKind.looseGravel => 'Loose gravel',
        core.HazardKind.slippery => 'Slippery surface',
        core.HazardKind.unknown => 'Caution',
      };

  @override
  String hazardAhead(core.Hazard hazard, double distanceM) {
    const maneuvers = EnManeuverPhrases();
    final base = 'In ${maneuvers.distance(distanceM)}, '
        '${label(hazard.kind).toLowerCase()}';
    if (hazard.kind == core.HazardKind.sectionControl && hazard.lengthM != null) {
      final km = (hazard.lengthM! / 1000).toStringAsFixed(1);
      return '$base, $km kilometers';
    }
    if (hazard.maxspeedKmh != null) {
      return '$base, limit ${hazard.maxspeedKmh}';
    }
    return base;
  }
}

/// Komplet angielskich zdań.
const enPhrases = Phrases(
  speechLocale: 'en-GB',
  modelLanguage: 'English',
  maneuvers: EnManeuverPhrases(),
  hazards: EnHazardPhrases(),
  status: EnStatusPhrases(),
  messages: EnMessagePhrases(),
);

/// Angielskie zdania dla stanu grupy i pokrycia regionami.
class EnStatusPhrases extends StatusPhrases {
  const EnStatusPhrases();

  @override
  String groupAlert(core.GroupAlert alert) => switch (alert.kind) {
        core.GroupAlertKind.dropped =>
          '${alert.who} fell behind — ${_km(alert.distanceM)} back',
        core.GroupAlertKind.stopped =>
          '${alert.who} has been stopped for ${_min(alert.forS)}',
        core.GroupAlertKind.silent =>
          'No signal from ${alert.who} for ${_min(alert.forS)}',
      };

  @override
  String? coverage(core.CoverageResult result) {
    if (result.covered) return null;
    if (result.usedRegions.isEmpty) {
      return 'This route lies outside your downloaded regions. '
          'Download a region covering this area.';
    }
    final names = result.usedRegions.map((r) => r.name).join(', ');
    return 'The route leaves your downloaded regions ($names). '
        'Download the neighbouring region to ride on without signal.';
  }

  String _km(double? m) {
    if (m == null) return 'far';
    if (m < 1000) return '${(m / 100).round() * 100} m';
    return '${(m / 1000).toStringAsFixed(1)} km';
  }

  String _min(int? s) {
    if (s == null) return 'a while';
    final minutes = s ~/ 60;
    if (minutes < 1) return 'a moment';
    return minutes == 1 ? 'a minute' : '$minutes minutes';
  }

  @override
  String groupPrivacySubtitle(PrivacyModel model) => switch (model) {
        PrivacyModel.referenceEphemeral =>
          'Positions are visible only for the duration of the ride. '
              'Nothing is stored anywhere, there are no accounts and no history.',
        PrivacyModel.operatorEphemeral =>
          'Positions are visible only for the duration of the ride. '
              'This instance declares that it stores no data. '
              'The operator sees your requests and position while you ride. '
              'There are no accounts and no history.',
      };

  @override
  String privacyModelLabel(PrivacyModel model) => switch (model) {
        PrivacyModel.referenceEphemeral => 'reference (stack from the repository)',
        PrivacyModel.operatorEphemeral => 'operator (public instance)',
      };

  @override
  String apiVersionLine(int? serverVersion, int clientVersion) {
    final server = serverVersion?.toString() ?? 'none';
    return 'API version: $server (app: $clientVersion)';
  }

  @override
  String groupLink(GroupLinkProblem problem) => switch (problem) {
        GroupLinkProblem.disconnected =>
          'No connection to the group — others cannot see your position.',
        GroupLinkProblem.unreachable =>
          'Could not connect to the group broker. Still trying.',
      };

  @override
  String groupPositionUnavailable(Object error) =>
      'This device does not provide a position ($error).';

  @override
  String get groupPositionDenied =>
      'Without location access your friends will not see where you are.';

  @override
  String? compatibility(ApiCompatibility status) => switch (status) {
        ApiCompatibility.serverTooOld =>
          'This instance is older than the app — planning by sentence will not work.',
        ApiCompatibility.appTooOld =>
          'This instance needs a newer app — update to use all features.',
        ApiCompatibility.compatible => null,
      };
}

/// Angielskie komunikaty z typów rdzenia.
class EnMessagePhrases extends MessagePhrases {
  const EnMessagePhrases();

  @override
  String routing(core.RoutingReason reason) => switch (reason) {
        core.TooFewPoints() => 'A route needs at least two points.',
        core.PointOutOfRegion(:final pointIndex) => pointIndex == null
            ? 'A point lies outside the downloaded region.'
            : 'Point ${pointIndex + 1} lies outside the downloaded region — '
                'download the neighbouring region and try again.',
        core.PointOffRoad(:final pointIndex) => pointIndex == null
            ? 'No road found near the point.'
            : 'Point ${pointIndex + 1} has no road nearby that this profile '
                'can use.',
        core.NoConnectionForProfile() =>
          'There is no connection between the points with this profile. '
              'Loosen the profile or move a point.',
        core.NoRouteReturned() => 'The engine returned no route.',
        core.ResponseWithoutGeometry() => 'The response has no route geometry.',
        core.GeometryUnreadable() =>
          'The route geometry from the engine cannot be read.',
        core.ElevationMismatch() =>
          'The route geometry from the instance cannot be read. Check that '
              'the instance has elevation data matching the app setting.',
        core.MalformedResponse() =>
          'The engine answered with something that is not a route.',
        core.NotRoutingResponse(:final statusCode) =>
          'The instance answered with something that is not a routing '
              'response (HTTP $statusCode).',
        core.InstanceUnreachable(:final url) =>
          'Cannot connect to the instance ($url).',
        core.EngineRejected(:final engineMessage) => engineMessage == null
            ? 'The engine did not compute a route.'
            : 'Engine: $engineMessage',
        core.PhoneEngineNotStarted() =>
          'The on-phone engine did not start. Check that a region with '
              'a routing file is downloaded.',
        core.PhoneEngineStopped() => 'The on-phone engine stopped responding.',
        core.NoEngineAvailable() =>
          'Nothing can compute the route: the instance is unreachable and no '
              'region with a routing file is downloaded.',
        core.OnlineOnlyButOffline() =>
          '“Instance only” mode, but the instance is not connected.',
        core.RoundTripNeedsInstance() =>
          'The built-in loop generator works only with an instance. Without '
              'signal the planner builds loops from ordinary routes.',
        core.RoundTripNotSupportedByPhone() =>
          'The on-phone engine cannot build loops by itself. The generator '
              'builds them from ordinary routes — this path is only a fallback.',
        core.RoundTripFailed() => 'Could not build a loop from here.',
        core.NoLoopFound() => 'Could not build any loop from here. '
            'Try a different distance or a looser profile.',
        core.UnknownOfflineProfile(:final profileId) =>
          'The on-phone engine does not know the profile “$profileId”.',
        core.SearchFailed(:final statusCode) =>
          'Search answered with error $statusCode.',
        core.PlacesFailed(:final statusCode) =>
          'Place lookup answered with error $statusCode.',
        core.PoiUnreachable() =>
          'Could not ask the instance about places nearby.',
        core.PoiFailed(:final statusCode) =>
          'The places database answered with error $statusCode.',
      };

  @override
  String routeNote(core.RouteNote note) => switch (note) {
        core.RouteNote.outOfGraphUsedInstance =>
          'The route leaves the downloaded graph — the instance computed it.',
        core.RouteNote.instanceUnreachableUsedPhone =>
          'Instance unreachable — the phone computed the route.',
      };

  @override
  String profileLabel(String id) => switch (id) {
        'direct' => 'Fast transit',
        'backroads' => 'Back roads',
        'curvy' => 'Maximum curves',
        'curvy_hills' => 'Mountain hairpins',
        'gravel' => 'Gravel',
        _ => id,
      };

  @override
  String? profileDescription(String id) => switch (id) {
        'direct' => 'Shortest way there — getting to the hills or back home.',
        'backroads' =>
          'Avoids main roads. Not chasing curves — it is about a calm ride.',
        'curvy' => 'As many curves as possible, even at the cost of long detours.',
        'curvy_hills' =>
          'Curvy and hilly, favours gradients. For mountain ranges.',
        'gravel' => 'Gravel wherever possible.',
        _ => null,
      };

  @override
  String? profileWarning(core.RouteProfile profile) => profile.needsWarning
      ? 'The route will use unpaved surfaces. '
          'Not every motorcycle and not every tyre will cope.'
      : null;

  @override
  String ai(core.AiReason reason) => switch (reason) {
        core.EmptyPrompt() => 'The trip description is empty.',
        core.NoDescription() => 'The model returned no description.',
        core.MalformedAiResponse() => 'The model answered in an unexpected format.',
        core.AiUnreachable() => 'Cannot connect to the AI layer.',
        core.AiKeyRejected() => 'The AI layer rejected the key.',
        core.AiEndpointNotFound() =>
          'There is no OpenAI-compatible endpoint at this address.',
        core.AiRateLimited() => 'The AI layer refuses — too many requests.',
        core.AiHttpError(:final statusCode) =>
          'The AI layer answered with error $statusCode.',
        core.AiProviderMessage(:final text) => 'AI layer: $text',
        core.NoPlacesNearby() =>
          'There are no places nearby in the instance database — nothing to '
              'build a route from.',
      };

  @override
  String tripNote(core.TripNote note) => switch (note) {
        core.NoPoiOfKind(:final tags) =>
          'Nothing in these categories around here: ${tags.join(', ')}.',
        core.DescriptionUnavailable() =>
          'The route is computed, but the description could not be fetched.',
        core.LongerThanAsked(:final askedKm, :final actualKm) =>
          'The route came out longer than the requested $askedKm km '
              '($actualKm km) — that is what these places add up to.',
        core.NoGeocoderForStart(:final query) =>
          'The instance has no place search — starting from your current '
              'position, not from “$query”.',
        core.StartNotFound(:final query) =>
          'Could not find “$query” — starting from your current position.',
        core.GeocoderUnavailable(:final query) =>
          'Place search did not respond — starting from your current '
              'position, not from “$query”.',
      };

  @override
  String loopRepeats(double share) =>
      'The route retraces itself for ${(share * 100).round()}% of its length. '
      'Try a different distance or start from another point.';

  @override
  String get loopWithoutCorridors =>
      'The loop was built without the curvy-roads map: points landed where '
      'the circle fell, not on winding stretches.';

  @override
  String get loopWithoutPlaces =>
      'This instance has no index of towns — points landed where the '
      'circle fell.';

  @override
  String get loopFromEngine =>
      'Our generator could not build a loop around here — this route comes '
      'from the engine’s built-in algorithm.';

  @override
  String routeName({String? start, String? finish, int? km, required int points}) {
    if (start != null && finish != null) return '$start → $finish';
    if (km != null) return 'Route $km km';
    return 'Route, $points points';
  }

  @override
  String restoreFailed(Object error) =>
      'Could not connect to the saved instance: $error';

  @override
  String get inviteExpired => 'This invitation has expired — ask for a new one.';

  @override
  String positionUnavailable(Object error) =>
      'This device does not provide a navigation position ($error).';

  @override
  String get positionDenied => 'Navigation cannot start without location access.';

  @override
  String get positionLost => 'Location signal lost.';

  @override
  String waypointRole(core.WaypointKind kind, int oneBasedIndex) =>
      switch (kind) {
        core.WaypointKind.start => 'Start',
        core.WaypointKind.finish => 'Finish',
        core.WaypointKind.via => 'Point $oneBasedIndex',
      };

  @override
  String nearPlace(String name) => 'near $name';

  @override
  String darkness(DateTime? sunset) {
    if (sunset == null) return 'Arriving after dark — turn your lights on.';
    final hh = sunset.hour.toString().padLeft(2, '0');
    final mm = sunset.minute.toString().padLeft(2, '0');
    return 'Sunset around $hh:$mm — you will arrive in the dark.';
  }

  @override
  String closedNow(String hours) => 'Closed now ($hours)';

  @override
  String regionError(RegionError error) => switch (error.kind) {
        RegionErrorKind.nothingToDownload =>
          'Nothing to download — the instance does not serve these files.',
        RegionErrorKind.interrupted =>
          'Download interrupted. Resume to fetch the rest.',
        RegionErrorKind.failed => 'Could not download the region: ${error.detail}',
      };
}
