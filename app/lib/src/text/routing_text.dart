import 'package:moto_core/moto_core.dart' as core;

/// Zamiana [core.RoutingReason] na zdanie dla użytkownika.
///
/// Rdzeń oddaje powód z parametrami, bez tekstu — to jest miejsce, w którym
/// powstaje zdanie. `switch` jest **wyczerpujący po typie**, więc dołożenie
/// powodu w rdzeniu bez tłumaczenia tutaj nie przejdzie `dart analyze`.
/// O to w tym całym zabiegu chodziło: kompletność pilnuje kompilator,
/// a nie czyjaś pamięć.
String routingMessage(core.RoutingReason reason) => switch (reason) {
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
String profileLabel(String id) => switch (id) {
      'direct' => 'Szybki dojazd',
      'backroads' => 'Boczne drogi',
      'curvy' => 'Maksimum zakrętów',
      'curvy_hills' => 'Serpentyny górskie',
      'gravel' => 'Szutry',
      _ => id,
    };

/// Ostrzeżenie przed użyciem profilu. `null`, gdy profil go nie wymaga.
String? profileWarning(core.RouteProfile profile) => profile.needsWarning
    ? 'Trasa poprowadzi po nawierzchni nieutwardzonej. '
        'Nie każdy motocykl i nie każda opona to udźwignie.'
    : null;

/// Zamiana [core.AiReason] na zdanie dla użytkownika.
///
/// Osobno od routingu, bo UI pokazuje to inaczej: trasa bez opisu jest nadal
/// trasą, a prompt, którego model nie zrozumiał, to nie jest zerwana sieć.
String aiMessage(core.AiReason reason) => switch (reason) {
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
