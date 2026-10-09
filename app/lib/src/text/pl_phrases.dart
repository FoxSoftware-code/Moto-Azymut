import 'package:moto_core/moto_core.dart' as core;

import '../data/instance_compatibility.dart';
import '../data/instance_config.dart';
import '../data/region_store.dart';
import '../group/mqtt_group_transport.dart';
import 'phrases.dart';

/// Polskie zapowiedzi nawigacji.
///
/// GraphHopper potrafi zwracać teksty w `locale=pl`, ale są tłumaczone
/// dosłownie i brzmią jak instrukcja obsługi pralki. Do czytania na głos
/// przy 90 km/h potrzeba czegoś krótszego i z właściwą odmianą.
class PlManeuverPhrases extends ManeuverPhrases {
  const PlManeuverPhrases();

  @override
  String get offRoute => 'Zjechałeś z trasy';

  @override
  String get arrived => 'Jesteś na miejscu';

  @override
  String maneuver(core.Instruction instruction) {
    final street = instruction.streetName;
    final hasStreet = street != null && street.trim().isNotEmpty;

    final base = switch (instruction.sign) {
      core.ManeuverSign.sharpLeft => 'ostro w lewo',
      core.ManeuverSign.left => 'w lewo',
      core.ManeuverSign.slightLeft => 'lekko w lewo',
      core.ManeuverSign.straight => 'prosto',
      core.ManeuverSign.slightRight => 'lekko w prawo',
      core.ManeuverSign.right => 'w prawo',
      core.ManeuverSign.sharpRight => 'ostro w prawo',
      core.ManeuverSign.keepLeft => 'trzymaj się lewej',
      core.ManeuverSign.keepRight => 'trzymaj się prawej',
      core.ManeuverSign.uturn => 'zawróć',
      core.ManeuverSign.finish => 'jesteś na miejscu',
      core.ManeuverSign.via => 'punkt pośredni',
      core.ManeuverSign.roundabout => _roundabout(instruction.exitNumber),
      _ => instruction.text.isEmpty ? 'jedź dalej' : instruction.text,
    };

    // Nazwa ulicy przy skręcie pomaga, przy „jesteś na miejscu” przeszkadza.
    if (!hasStreet ||
        instruction.sign == core.ManeuverSign.finish ||
        instruction.sign == core.ManeuverSign.via) {
      return base;
    }
    if (instruction.sign == core.ManeuverSign.straight) return '$base drogą $street';
    if (instruction.sign == core.ManeuverSign.roundabout) return '$base, w $street';
    return '$base w $street';
  }

  String _roundabout(int? exit) {
    if (exit == null || exit <= 0) return 'na rondzie zjedź';
    return 'na rondzie $exit. zjazd';
  }

  @override
  String maneuverAhead(core.Instruction instruction, double distanceM) {
    final what = maneuver(instruction);
    if (distanceM < 30) {
      return instruction.sign == core.ManeuverSign.finish ? what : 'teraz $what';
    }
    return 'za ${distance(distanceM)} $what';
  }

  /// Odległość zaokrąglona tak, jak mówi człowiek, z polską odmianą.
  ///
  /// Kierowca i tak nie odróżni 280 od 300 metrów, a „za dwieście
  /// osiemdziesiąt siedem metrów” brzmi jak nawigacja z 2008 roku.
  @override
  String distance(double meters) {
    if (meters >= 1000) {
      final km = meters / 1000;
      if (km >= 10) {
        return '${km.round()} ${_plural(km.round(), 'kilometr', 'kilometry', 'kilometrów')}';
      }
      final rounded = (km * 2).round() / 2; // co pół kilometra
      if (rounded == rounded.roundToDouble()) {
        final v = rounded.round();
        return '$v ${_plural(v, 'kilometr', 'kilometry', 'kilometrów')}';
      }
      return '${rounded.toStringAsFixed(1).replaceAll('.', ',')} kilometra';
    }
    final step = meters >= 300 ? 100.0 : (meters >= 100 ? 50.0 : 10.0);
    final v = (meters / step).round() * step;
    final rounded = v.round();
    return '$rounded ${_plural(rounded, 'metr', 'metry', 'metrów')}';
  }

  /// Polska odmiana przez liczbę: 1 metr, 2–4 metry, 5+ metrów,
  /// ale 12–14 metrów i 22 metry.
  ///
  /// To są kategorie CLDR `one` / `few` / `many`. ICU umie je samo, ale te
  /// zdania i tak nie mieszczą się w ARB przez rząd przyimka (patrz
  /// [ManeuverPhrases]), więc odmiana zostaje tutaj, obok reszty gramatyki.
  static String _plural(int n, String one, String few, String many) {
    final abs = n.abs();
    if (abs == 1) return one;
    final last = abs % 10;
    final lastTwo = abs % 100;
    if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) return few;
    return many;
  }
}

/// Polskie nazwy i zapowiedzi ostrzeżeń.
class PlHazardPhrases extends HazardPhrases {
  const PlHazardPhrases();

  @override
  String label(core.HazardKind kind) => switch (kind) {
        core.HazardKind.speedCamera => 'Fotoradar',
        core.HazardKind.sectionControl => 'Odcinkowy pomiar prędkości',
        core.HazardKind.redLight => 'Kontrola czerwonego światła',
        core.HazardKind.levelCrossing => 'Przejazd kolejowy',
        core.HazardKind.sharpCurve => 'Ostry zakręt',
        core.HazardKind.dangerousJunction => 'Niebezpieczne skrzyżowanie',
        core.HazardKind.animalCrossing => 'Przejście dla zwierząt',
        core.HazardKind.looseGravel => 'Luźny żwir',
        core.HazardKind.slippery => 'Śliska nawierzchnia',
        core.HazardKind.unknown => 'Uwaga',
      };

  /// „Za 400 metrów fotoradar, ograniczenie 70”.
  ///
  /// Odległość idzie na początek, bo to ona decyduje, czy hamować teraz,
  /// czy dopiero za chwilę.
  @override
  String hazardAhead(core.Hazard hazard, double distanceM) {
    const maneuvers = PlManeuverPhrases();
    final base = 'Za ${maneuvers.distance(distanceM)} '
        '${label(hazard.kind).toLowerCase()}';
    if (hazard.kind == core.HazardKind.sectionControl && hazard.lengthM != null) {
      final km = (hazard.lengthM! / 1000).toStringAsFixed(1);
      return '$base, $km kilometra';
    }
    if (hazard.maxspeedKmh != null) {
      return '$base, ograniczenie ${hazard.maxspeedKmh}';
    }
    return base;
  }
}

/// Komplet polskich zdań.
const plPhrases = Phrases(
  speechLocale: 'pl-PL',
  modelLanguage: 'polski',
  maneuvers: PlManeuverPhrases(),
  hazards: PlHazardPhrases(),
  status: PlStatusPhrases(),
  messages: PlMessagePhrases(),
);

/// Polskie zdania dla stanu grupy i pokrycia regionami.
///
/// Osobno od nawigacji, bo to teksty **na ekran**, nie do wypowiedzenia —
/// ale z tego samego powodu zostają w Darcie: „odpadł” niesie rodzaj
/// gramatyczny, którego ICU nie odmieni.
class PlStatusPhrases extends StatusPhrases {
  const PlStatusPhrases();

  /// „Ktoś odpadł od grupy — 1,2 km za tobą”.
  @override
  String groupAlert(core.GroupAlert alert) => switch (alert.kind) {
        core.GroupAlertKind.dropped =>
          '${alert.who} odpadł od grupy — ${_km(alert.distanceM)} za tobą',
        core.GroupAlertKind.stopped => '${alert.who} stoi od ${_min(alert.forS)}',
        core.GroupAlertKind.silent =>
          '${alert.who} nie daje znaku życia od ${_min(alert.forS)}',
      };

  /// Ostrzeżenie o trasie wychodzącej poza pobrane regiony. `null`, gdy
  /// wszystko się mieści.
  @override
  String? coverage(core.CoverageResult result) {
    if (result.covered) return null;
    if (result.usedRegions.isEmpty) {
      return 'Ta trasa leży poza pobranymi regionami. '
          'Pobierz region obejmujący ten obszar.';
    }
    final names = result.usedRegions.map((r) => r.name).join(', ');
    return 'Trasa wychodzi poza pobrane regiony ($names). '
        'Pobierz sąsiedni region, żeby jechać dalej bez zasięgu.';
  }

  String _km(double? m) {
    if (m == null) return 'daleko';
    if (m < 1000) return '${(m / 100).round() * 100} m';
    return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  String _min(int? s) {
    if (s == null) return 'dłuższej chwili';
    final minutes = s ~/ 60;
    if (minutes < 1) return 'chwili';
    // Polska odmiana: 1 minuty, 2-4 minut... kolokwialnie „od 2 minut”.
    return minutes == 1 ? 'minuty' : '$minutes minut';
  }

  /// Copy pod tytułem ekranu grupy — referencyjny stos z repozytorium.
  static const _groupPrivacyReference =
      'Pozycje są widoczne tylko przez czas wyjazdu. '
      'Nic nie jest nigdzie zapisywane, nie ma kont i nie ma historii.';

  /// Copy pod tytułem ekranu grupy — instancja wpisana z linku / publiczna.
  static const _groupPrivacyOperator =
      'Pozycje są widoczne tylko przez czas wyjazdu. '
      'Ta instancja deklaruje, że nie przechowuje danych. '
      'Operator widzi Twoje zapytania i pozycję w trakcie jazdy. '
      'Nie ma kont ani historii.';

  @override
  String groupPrivacySubtitle(PrivacyModel model) => switch (model) {
        PrivacyModel.referenceEphemeral => _groupPrivacyReference,
        PrivacyModel.operatorEphemeral => _groupPrivacyOperator,
      };

  @override
  String privacyModelLabel(PrivacyModel model) => switch (model) {
        PrivacyModel.referenceEphemeral =>
          'referencyjna (stos z repozytorium)',
        PrivacyModel.operatorEphemeral => 'operatora (publiczna instancja)',
      };

  @override
  String apiVersionLine(int? serverVersion, int clientVersion) {
    final server = serverVersion?.toString() ?? 'brak';
    return 'Wersja API: $server (aplikacja: $clientVersion)';
  }

  @override
  String groupLink(GroupLinkProblem problem) => switch (problem) {
        GroupLinkProblem.disconnected =>
          'Brak połączenia z grupą — inni nie widzą twojej pozycji.',
        GroupLinkProblem.unreachable =>
          'Nie udało się połączyć z brokerem grupy. Próbuję dalej.',
      };

  @override
  String groupPositionUnavailable(Object error) =>
      'To urządzenie nie udostępnia pozycji ($error).';

  @override
  String get groupPositionDenied =>
      'Bez dostępu do lokalizacji koledzy nie zobaczą, gdzie jesteś.';

  @override
  String? compatibility(ApiCompatibility status) => switch (status) {
        ApiCompatibility.serverTooOld =>
          'Ta instancja jest starsza niż aplikacja — planowanie zdaniem nie zadziała.',
        ApiCompatibility.appTooOld =>
          'Ta instancja wymaga nowszej aplikacji — zaktualizuj, żeby korzystać ze wszystkich funkcji.',
        ApiCompatibility.compatible => null,
      };
}

/// Polskie komunikaty z typów rdzenia.
class PlMessagePhrases extends MessagePhrases {
  const PlMessagePhrases();

  /// Zamiana [core.RoutingReason] na zdanie dla użytkownika.
  ///
  /// Rdzeń oddaje powód z parametrami, bez tekstu — to jest miejsce, w którym
  /// powstaje zdanie. `switch` jest **wyczerpujący po typie**, więc dołożenie
  /// powodu w rdzeniu bez tłumaczenia tutaj nie przejdzie `dart analyze`.
  /// O to w tym całym zabiegu chodziło: kompletność pilnuje kompilator,
  /// a nie czyjaś pamięć.
  @override
  String routing(core.RoutingReason reason) => switch (reason) {
        core.TooFewPoints() => 'Trasa potrzebuje co najmniej dwóch punktów.',
        core.PointOutOfRegion(:final pointIndex) => pointIndex == null
            ? 'Punkt leży poza pobranym regionem.'
            : 'Punkt ${pointIndex + 1} leży poza pobranym regionem — '
                'pobierz sąsiedni region i spróbuj ponownie.',
        core.PointOffRoad(:final pointIndex) => pointIndex == null
            ? 'Nie znalazłem drogi w pobliżu punktu.'
            : 'Punkt ${pointIndex + 1} nie ma w pobliżu drogi przejezdnej '
                'tym profilem.',
        core.NoConnectionForProfile() =>
          'Nie ma połączenia między punktami przy tym profilu. '
              'Poluzuj profil albo przesuń punkt.',
        core.NoRouteReturned() => 'Silnik nie zwrócił żadnej trasy.',
        core.ResponseWithoutGeometry() => 'Odpowiedź bez geometrii trasy.',
        core.GeometryUnreadable() =>
          'Geometria z silnika nie daje się odczytać.',
        core.ElevationMismatch() =>
          'Geometria z instancji nie daje się odczytać. Sprawdź, czy instancja '
              'ma dane wysokościowe zgodne z ustawieniem aplikacji.',
        core.MalformedResponse() =>
          'Silnik odpowiedział czymś, co nie jest trasą.',
        core.NotRoutingResponse(:final statusCode) =>
          'Instancja odpowiedziała czymś, co nie jest odpowiedzią routingu '
              '(HTTP $statusCode).',
        core.InstanceUnreachable(:final url) =>
          'Brak połączenia z instancją ($url).',
        // Treść od silnika zostaje nieprzetłumaczona — to jedyny ślad po
        // nieznanym błędzie, a zgadnięta kategoria byłaby gorsza.
        core.EngineRejected(:final engineMessage) => engineMessage == null
            ? 'Silnik nie policzył trasy.'
            : 'Silnik: $engineMessage',
        core.PhoneEngineNotStarted() =>
          'Silnik na telefonie nie wstał. Sprawdź, czy region z plikiem '
              'routingu jest pobrany.',
        core.PhoneEngineStopped() => 'Silnik na telefonie przestał odpowiadać.',
        core.NoEngineAvailable() =>
          'Nie ma czym policzyć trasy: instancja jest nieosiągalna, a region '
              'z plikiem routingu nie jest pobrany.',
        core.OnlineOnlyButOffline() =>
          'Tryb „tylko instancja”, a instancja nie jest podłączona.',
        core.RoundTripNeedsInstance() =>
          'Wbudowany generator pętli działa tylko z instancją. Bez zasięgu '
              'pętlę składa planer ze zwykłych tras.',
        core.RoundTripNotSupportedByPhone() =>
          'Silnik na telefonie nie układa pętli samodzielnie. Pętlę składa '
              'generator ze zwykłych tras — to wejście jest tylko fallbackiem.',
        core.RoundTripFailed() => 'Nie udało się ułożyć pętli z tego miejsca.',
        core.NoLoopFound() => 'Nie udało się ułożyć żadnej pętli z tego miejsca. '
            'Spróbuj innego dystansu albo luźniejszego profilu.',
        core.UnknownOfflineProfile(:final profileId) =>
          'Silnik na telefonie nie zna profilu „$profileId”.',
        core.SearchFailed(:final statusCode) =>
          'Wyszukiwanie odpowiedziało błędem $statusCode.',
        core.PlacesFailed(:final statusCode) =>
          'Szukanie miejscowości odpowiedziało błędem $statusCode.',
        core.PoiUnreachable() =>
          'Nie udało się zapytać instancji o miejsca w okolicy.',
        core.PoiFailed(:final statusCode) =>
          'Baza miejsc odpowiedziała błędem $statusCode.',
      };

  /// Zdanie o tym, że trasę policzył inny silnik, niż wybrał użytkownik.
  ///
  /// Cicha zamiana silnika jest zakazana — patrz [core.RouteNote].
  @override
  String routeNote(core.RouteNote note) => switch (note) {
        core.RouteNote.outOfGraphUsedInstance =>
          'Trasa wychodzi poza pobrany graf — policzyła ją instancja.',
        core.RouteNote.instanceUnreachableUsedPhone =>
          'Instancja nieosiągalna — trasę policzył telefon.',
      };

  /// Nazwa profilu do pokazania.
  ///
  /// Rdzeń oddaje samo `id` — nazwy są tekstem dla użytkownika, więc mieszkają
  /// tutaj. Nieznane `id` zostaje `id`: instancja może wystawić profil, którego
  /// ta wersja aplikacji nie zna, i lepiej pokazać `enduro` niż „Bez nazwy”.
  @override
  String profileLabel(String id) => switch (id) {
        'direct' => 'Szybki dojazd',
        'backroads' => 'Boczne drogi',
        'curvy' => 'Maksimum zakrętów',
        'curvy_hills' => 'Serpentyny górskie',
        'gravel' => 'Szutry',
        _ => id,
      };

  /// Ostrzeżenie przed użyciem profilu. `null`, gdy profil go nie wymaga.
  @override
  String? profileDescription(String id) => switch (id) {
        'direct' => 'Najkrócej do celu — dojazd w góry albo powrót do domu.',
        'backroads' =>
          'Omija główne trasy. Bez pogoni za zakrętami — liczy się spokój.',
        'curvy' =>
            'Jak najwięcej zakrętów, nawet kosztem dużego nadłożenia drogi.',
        'curvy_hills' =>
          'Kręte i górskie, premiuje nachylenie. Sudety, Beskidy, '
              'Góry Świętokrzyskie.',
        'gravel' => 'Szutry tam, gdzie się da.',
        _ => null,
      };

  @override
  String? profileWarning(core.RouteProfile profile) => profile.needsWarning
      ? 'Trasa poprowadzi po nawierzchni nieutwardzonej. '
          'Nie każdy motocykl i nie każda opona to udźwignie.'
      : null;

  /// Zamiana [core.AiReason] na zdanie dla użytkownika.
  ///
  /// Osobno od routingu, bo UI pokazuje to inaczej: trasa bez opisu jest nadal
  /// trasą, a prompt, którego model nie zrozumiał, to nie jest zerwana sieć.
  @override
  String ai(core.AiReason reason) => switch (reason) {
        core.EmptyPrompt() => 'Pusty opis wycieczki.',
        core.NoDescription() => 'Model nie zwrócił opisu.',
        core.MalformedAiResponse() => 'Model odpowiedział nie po swojemu.',
        core.AiUnreachable() => 'Nie udało się połączyć z warstwą AI.',
        core.AiKeyRejected() => 'Warstwa AI odrzuciła klucz.',
        core.AiEndpointNotFound() =>
          'Pod tym adresem nie ma endpointu zgodnego z OpenAI.',
        core.AiRateLimited() => 'Warstwa AI odmawia — za dużo zapytań.',
        core.AiHttpError(:final statusCode) =>
          'Warstwa AI odpowiedziała błędem $statusCode.',
        // Treść dostawcy zostaje nieprzetłumaczona — to jedyny ślad po tym,
        // co naprawdę poszło nie tak.
        core.AiProviderMessage(:final text) => 'Warstwa AI: $text',
        core.NoPlacesNearby() =>
          'W okolicy nie ma żadnych miejsc w bazie instancji — nie ma z czego '
              'ułożyć trasy.',
      };

  /// Uwaga do planu z warstwy AI, jako zdanie.
  ///
  /// Cicha podmiana jest zakazana: użytkownik ma wiedzieć, co dostał zamiast
  /// tego, o co prosił.
  @override
  String tripNote(core.TripNote note) => switch (note) {
        core.NoPoiOfKind(:final tags) =>
          'W tej okolicy nie ma nic z kategorii: ${tags.join(', ')}.',
        core.DescriptionUnavailable() =>
          'Trasa jest policzona, opisu nie udało się pobrać.',
        core.LongerThanAsked(:final askedKm, :final actualKm) =>
          'Trasa wyszła dłuższa niż zamówione $askedKm km '
              '($actualKm km) — tyle wychodzi przez te miejsca.',
        core.NoGeocoderForStart(:final query) =>
          'Instancja nie ma wyszukiwarki miejsc — start wzięty '
              'z bieżącej pozycji, a nie z „$query”.',
        core.StartNotFound(:final query) =>
          'Nie znalazłem miejsca „$query” — start z bieżącej pozycji.',
        core.GeocoderUnavailable(:final query) =>
          'Wyszukiwarka miejsc nie odpowiedziała — start z bieżącej '
              'pozycji, a nie z „$query”.',
      };

  @override
  String loopRepeats(double share) =>
      'Trasa wraca po własnych śladach na ${(share * 100).round()}% dystansu. '
      'Spróbuj innego dystansu albo ruszenia z innego punktu.';

  @override
  String get loopWithoutCorridors =>
      'Pętla powstała bez mapy krętych dróg: punkty trafiły tam, '
      'gdzie wypadł okrąg, a nie na kręte odcinki.';

  @override
  String get loopWithoutPlaces =>
      'Ta instancja nie wystawia indeksu miejscowości — punkty '
      'trafiły tam, gdzie wypadł okrąg.';

  @override
  String get loopFromEngine =>
      'Własny generator nie ułożył pętli w tej okolicy — '
      'to trasa z wbudowanego algorytmu silnika.';

  @override
  String routeName({String? start, String? finish, int? km, required int points}) {
    if (start != null && finish != null) return '$start → $finish';
    if (km != null) return 'Trasa $km km';
    return 'Trasa $points pkt';
  }

  @override
  String restoreFailed(Object error) =>
      'Nie udało się połączyć z zapamiętaną instancją: $error';

  @override
  String get inviteExpired => 'To zaproszenie już wygasło — poproś o nowe.';

  @override
  String positionUnavailable(Object error) =>
      'To urządzenie nie udostępnia pozycji nawigacji ($error).';

  @override
  String get positionDenied => 'Bez dostępu do lokalizacji nawigacja nie ruszy.';

  @override
  String get positionLost => 'Utracono sygnał lokalizacji.';

  @override
  String waypointRole(core.WaypointKind kind, int oneBasedIndex) =>
      switch (kind) {
        core.WaypointKind.start => 'Start',
        core.WaypointKind.finish => 'Meta',
        core.WaypointKind.via => 'Punkt $oneBasedIndex',
      };

  @override
  String nearPlace(String name) => 'k. $name';

  @override
  String darkness(DateTime? sunset) {
    if (sunset == null) return 'Przyjazd po zmroku — włącz światła.';
    final hh = sunset.hour.toString().padLeft(2, '0');
    final mm = sunset.minute.toString().padLeft(2, '0');
    return 'Zmrok ok. $hh:$mm — dojedziesz po ciemku.';
  }

  @override
  String closedNow(String hours) => 'Zamknięte teraz ($hours)';

  @override
  String regionError(RegionError error) => switch (error.kind) {
        RegionErrorKind.nothingToDownload =>
          'Nie ma czego pobrać — instancja nie wystawia tych plików.',
        RegionErrorKind.interrupted =>
          'Pobieranie przerwane. Wznów, żeby dociągnąć resztę.',
        RegionErrorKind.failed => 'Nie udało się pobrać regionu: ${error.detail}',
      };
}
