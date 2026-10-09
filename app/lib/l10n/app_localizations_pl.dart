// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Polish (`pl`).
class AppLocalizationsPl extends AppLocalizations {
  AppLocalizationsPl([String locale = 'pl']) : super(locale);

  @override
  String get appConnecting => 'Łączę z instancją…';

  @override
  String get appLoadingProfiles => 'Wczytuję profile…';

  @override
  String get appearanceTitle => 'Wygląd';

  @override
  String get appearanceSubtitle =>
      'Kolory aplikacji i linii trasy. Zmiana działa od razu.';

  @override
  String get appearancePalette => 'Paleta';

  @override
  String get appearancePaletteDescription =>
      'Dwie, bo na mapie wyglądają inaczej niż na opisie.';

  @override
  String get appearanceBrightness => 'Jasność';

  @override
  String get appearanceBrightnessDescription =>
      'Ekran jazdy i tak przełącza się sam wraz z zachodem słońca — to ustawienie dotyczy planowania.';

  @override
  String get appearanceSystem => 'System';

  @override
  String get appearanceLight => 'Jasny';

  @override
  String get appearanceDark => 'Ciemny';

  @override
  String get appearanceLanguage => 'Język';

  @override
  String get appearanceLanguageDescription =>
      'Interfejs i zapowiedzi głosowe. „System” bierze język telefonu.';

  @override
  String get appearanceOrientation => 'Orientacja ekranu';

  @override
  String get appearanceOrientationDescription =>
      'Na nawigacji motocyklowej albo telefonie bokiem w uchwycie wybierz „Poziomo” — wtedy wybój nie obróci ekranu w trakcie jazdy.';

  @override
  String get appearanceOrientationAuto => 'Auto';

  @override
  String get appearanceOrientationLandscape => 'Poziomo';

  @override
  String get appearanceOrientationPortrait => 'Pionowo';

  @override
  String get paletteEarth => 'Ziemia';

  @override
  String get paletteEarthDescription =>
      'Ciepły brąz — dotychczasowy wygląd aplikacji.';

  @override
  String get paletteAzimuth => 'Azymut';

  @override
  String get paletteAzimuthDescription =>
      'Grafit z bursztynem — mocniejszy kontrast na tle mapy.';

  @override
  String sheetNoFuelInRange(int km) {
    return 'Brak stacji w zasięgu baku ($km km) — tankuj wcześniej.';
  }

  @override
  String get sheetEmptyTitle => 'Dotknij mapy, by dodać punkty';

  @override
  String get sheetEmptyMessage =>
      'Albo zacznij od wyszukania celu, od swojej pozycji lub od pętli spod domu.';

  @override
  String get actionSearch => 'Szukaj';

  @override
  String get actionMyLocation => 'Moja pozycja';

  @override
  String get actionLoop => 'Pętla';

  @override
  String get actionClose => 'Zamknij';

  @override
  String get sheetCalculate => 'Wyznacz trasę';

  @override
  String get sheetRide => 'Jedź';

  @override
  String get sheetShare => 'Udostępnij';

  @override
  String get sheetRegions => 'Regiony';

  @override
  String sheetBlockedAreas(int count) {
    return 'Ominięte odcinki: $count. Przelicz trasę po każdej blokadzie.';
  }

  @override
  String get sheetClear => 'Wyczyść';

  @override
  String get hintPointOutOfBounds =>
      'Przesuń punkt w obszar, dla którego instancja ma dane.';

  @override
  String get hintPointNotFound =>
      'Dotknij bliżej drogi — w tym miejscu nie ma nic przejezdnego.';

  @override
  String get hintNetwork => 'Sprawdź, czy instancja jest osiągalna.';

  @override
  String get sheetNoRoute => 'Brak trasy';

  @override
  String get sheetRecalculate => 'Przelicz';

  @override
  String get statDistance => 'Dystans';

  @override
  String get statDuration => 'Czas jazdy';

  @override
  String get statCurves => 'Udział zakrętów';

  @override
  String get statAscent => 'Przewyższenie';

  @override
  String get sheetLoopVariants => 'Warianty pętli';

  @override
  String get sheetRouteVariants => 'Warianty trasy';

  @override
  String loopVariantRepeats(int km, int percent) {
    return '$km km · $percent% tymi samymi drogami';
  }

  @override
  String loopVariantScore(int score) {
    return 'ocena $score/100';
  }

  @override
  String loopVariantMajorRoads(int percent) {
    return 'drogi główne $percent%';
  }

  @override
  String loopVariantVia(String names) {
    return 'przez $names';
  }

  @override
  String get loopVariantManyRepeats => 'dużo powtórek tej samej drogi';

  @override
  String get aiRouteTitle => 'Trasa ułożona ze zdania';

  @override
  String aiRouteVia(String stops) {
    return 'Przez: $stops';
  }

  @override
  String sourcePhoneWithCorridors(String names) {
    return 'Policzone na telefonie; zakręty z bazy korytarzy (przez: $names).';
  }

  @override
  String get sourcePhoneWithoutCorridors =>
      'Policzone na telefonie, bez bazy korytarzy — trasa jest prostsza niż ta z instancji.';

  @override
  String sourceDegradedProfile(String profile) {
    return 'Offline nie zna nachyleń — użyto profilu „$profile”.';
  }

  @override
  String get profileSheetTitle => 'Jak kręta ma być trasa?';

  @override
  String get tuningCurviness => 'Agresywność krętości';

  @override
  String get tuningCurvinessHint => 'niżej — prościej, wyżej — więcej zakrętów';

  @override
  String get tuningDetour => 'Akceptowane nadłożenie';

  @override
  String get tuningDetourHint =>
      'ile kilometrów wolno dołożyć dla lepszej drogi';

  @override
  String get fuelRangeTitle => 'Zasięg baku';

  @override
  String get fuelRangeSubtitle => 'Ostrzeżenia o stacjach wzdłuż trasy';

  @override
  String get aiSettingsTitle => 'Planowanie zdaniem';

  @override
  String get aiSettingsSubtitle => 'Adres modelu i włącznik warstwy AI';

  @override
  String get avoidSheetTitle => 'Których dróg unikać?';

  @override
  String get avoidMotorways => 'Autostrady i ekspresówki';

  @override
  String get avoidMainRoads => 'Drogi główne';

  @override
  String get avoidUnpaved => 'Nawierzchnie nieutwardzone';

  @override
  String get avoidFerries => 'Promy';

  @override
  String get avoidStrict =>
      'Zakaz jest bezwzględny — silnik nadłoży drogi, zamiast poprowadzić trasę zakazanym odcinkiem.';

  @override
  String get waypointsSheetTitle => 'Punkty trasy';

  @override
  String get waypointsEmpty => 'Dotknij mapy, by dodać pierwszy punkt.';

  @override
  String get waypointsReverse => 'Odwróć trasę';

  @override
  String get waypointsClearAll => 'Wyczyść wszystkie';

  @override
  String get waypointRemove => 'Usuń punkt';

  @override
  String get loopSheetTitle => 'Pętla — wróć tam, skąd ruszyłeś';

  @override
  String get loopStart => 'Start';

  @override
  String get loopProfile => 'Charakter trasy';

  @override
  String get loopAnchorsTitle => 'Prowadź przez';

  @override
  String get loopAnchorsCorridors => 'Kręte drogi';

  @override
  String get loopAnchorsCorridorsHint =>
      'Punkty lądują na krętych odcinkach z mapy krętości.';

  @override
  String get loopAnchorsCorridorsMissing =>
      'Ta instancja nie ma bazy krętości.';

  @override
  String get loopAnchorsPlaces => 'Miejscowości';

  @override
  String get loopAnchorsPlacesHint =>
      'Przez miasteczka i wsie — będzie gdzie stanąć i zjeść.';

  @override
  String get loopAnchorsPlacesMissing =>
      'Ta instancja nie wystawia indeksu miejscowości.';

  @override
  String get loopAnchorsCircle => 'Sam okrąg';

  @override
  String get loopAnchorsCircleHint =>
      'Bez dociągania do czegokolwiek. Tylko dystans i powrót w to samo miejsce.';

  @override
  String get loopBuild => 'Ułóż pętlę';

  @override
  String get hazardsSheetTitle => 'Ostrzeżenia na trasie';

  @override
  String hazardFromStart(String km) {
    return '$km km od startu';
  }

  @override
  String get hazardShowOnMap => 'Pokaż na mapie';

  @override
  String get hazardHideOnRoute => 'Ukryj na tej trasie';

  @override
  String get hazardSectionLength => 'Długość odcinka';

  @override
  String get hazardCoordinates => 'Współrzędne';

  @override
  String get hazardSource => 'Źródło';

  @override
  String get hazardSourceGitd => 'Rejestr GITD (CANARD), CC0';

  @override
  String get hazardSourceUnknown => 'nieznane';

  @override
  String get hazardAddAsWaypoint => 'Dodaj jako punkt trasy';

  @override
  String get searchNothingFound => 'Nic nie znaleziono.';

  @override
  String get searchConnectionFailed => 'Nie udało się połączyć z instancją.';

  @override
  String get searchHint => 'Miejscowość, ulica, obiekt…';

  @override
  String get waypointMove => 'Przesuń';

  @override
  String get waypointDelete => 'Usuń';

  @override
  String get waypointChecking => 'Sprawdzam…';

  @override
  String waypointNear(String name, String km) {
    return 'okolice: $name ($km km)';
  }

  @override
  String pointRemoved(int number) {
    return 'Usunięto punkt $number';
  }

  @override
  String pointMoved(int number) {
    return 'Przesunięto punkt $number';
  }

  @override
  String get actionUndo => 'Cofnij';

  @override
  String get actionCancel => 'Anuluj';

  @override
  String get actionSave => 'Zapisz';

  @override
  String get actionOpen => 'Otwórz';

  @override
  String get fuelRangeOff => 'wył.';

  @override
  String get fuelRangeHint =>
      'Zero wyłącza ostrzeżenia. Inaczej sprawdzamy stacje wzdłuż trasy.';

  @override
  String get noPosition => 'Brak pozycji — sprawdź zgodę na lokalizację i GPS.';

  @override
  String get loopStartFirstPoint => 'pierwszy punkt';

  @override
  String get loopStartMapCenter => 'środek mapy';

  @override
  String get loopStartMyLocation => 'Twoja lokalizacja';

  @override
  String get aiDialogTitle => 'Zaplanuj zdaniem';

  @override
  String get aiDialogHint =>
      'Kręta pętla 200 km z Kielc, zamki po drodze, bez ekspresówek';

  @override
  String get aiDialogExplain =>
      'Współrzędne biorą się z mapy miejsc, trasę liczy silnik. Model układa tylko zamówienie i opis.';

  @override
  String get aiDialogPlan => 'Planuj';

  @override
  String get shareLinkTitle => 'Link do trasy';

  @override
  String get shareLinkSubtitle =>
      'Punkty i ustawienia. Odbiorca liczy trasę u siebie.';

  @override
  String get shareGpxTitle => 'Plik GPX';

  @override
  String get shareGpxSubtitle =>
      'Gotowa geometria dla innej nawigacji i komputera pokładowego.';

  @override
  String get openLinkTitle => 'Otwórz link z trasą';

  @override
  String get openLinkHint => 'Wklej link albo całą wiadomość';

  @override
  String get routeLoaded =>
      'Trasa wczytana. Naciśnij „Przelicz”, jeśli chcesz ją odświeżyć.';

  @override
  String get gpxEmpty => 'Plik GPX jest pusty.';

  @override
  String get gpxNotGpx => 'To nie wygląda na plik GPX.';

  @override
  String get gpxNoPoints =>
      'W pliku nie ma ani dwóch punktów, ani śladu trasy.';

  @override
  String get gpxTooFewPoints => 'Za mało punktów, żeby zbudować trasę.';

  @override
  String get gpxLoaded =>
      'GPX wczytany. Naciśnij „Przelicz”, jeśli to plan punktów.';

  @override
  String get notRouteLink => 'To nie jest link z trasą.';

  @override
  String linkPlanLoaded(String name, int count) {
    return '$name: $count pkt. Naciśnij „Przelicz”.';
  }

  @override
  String get linkPlanDefaultName => 'Trasa z linku';

  @override
  String get mapCurvyHide => 'Ukryj mapę krętości';

  @override
  String get mapCurvyShow => 'Pokaż mapę krętości';

  @override
  String get mapPoiHide => 'Ukryj miejsca';

  @override
  String get mapPoiShow => 'Pokaż miejsca';

  @override
  String get mapExplorerHide => 'Ukryj Odkrywcę';

  @override
  String get mapExplorerShow => 'Pokaż Odkrywcę';

  @override
  String get mapBlockActive => 'Dotknij trasy, by ją ominąć';

  @override
  String get mapBlock => 'Blokuj odcinek trasy';

  @override
  String get mapZoomIn => 'Przybliż';

  @override
  String get mapZoomOut => 'Oddal';

  @override
  String get mapNorthUp => 'Północ u góry';

  @override
  String get mapShowMyLocation => 'Pokaż moją pozycję';

  @override
  String recordingChip(String km) {
    return 'Nagrywanie… $km km';
  }

  @override
  String movingPoint(int number) {
    return 'Przenoszę punkt $number';
  }

  @override
  String get movingPointHint => 'Dotknij mapy w nowym miejscu.';

  @override
  String get pillAvoid => 'Unikaj';

  @override
  String pillAvoidCount(int count) {
    return 'Unikaj ($count)';
  }

  @override
  String get pillAi => 'Zdaniem';

  @override
  String get pillGroup => 'Grupa';

  @override
  String pillGroupCount(int count) {
    return 'Grupa ($count)';
  }

  @override
  String get searchPlace => 'Szukaj miejsca';

  @override
  String get searchUnavailable => 'Ta instancja nie ma wyszukiwarki';

  @override
  String get offlineChip => 'Offline';

  @override
  String get reconnect => 'Połącz ponownie';

  @override
  String get menuSettings => 'Ustawienia';

  @override
  String get menuEnforcementWarnings => 'Ostrzegaj o kontroli prędkości';

  @override
  String get menuLibrary => 'Trasy i pliki';

  @override
  String get menuTracks => 'Nagrane przejazdy';

  @override
  String get menuRegions => 'Regiony offline';

  @override
  String get menuOfflineRouting => 'Routing bez zasięgu';

  @override
  String get menuGroup => 'Jazda w grupie';

  @override
  String get menuInstance => 'Zmień instancję';

  @override
  String get waypointPinMoving => 'Dotknij mapy, by przenieść ten punkt';

  @override
  String get waypointPinTap => 'Dotknij, by zobaczyć punkt';

  @override
  String get navViewIsometric => 'Widok izometryczny';

  @override
  String get navViewFollow => 'Widok śledzący z bliska';

  @override
  String get navViewNorthUp => 'Widok z góry, północ na górze';

  @override
  String navViewTooltip(String view) {
    return '$view — dotknij, by zmienić';
  }

  @override
  String get navNoLocationAccess => 'Brak dostępu do lokalizacji.';

  @override
  String get navUnmute => 'Włącz głos';

  @override
  String get navMute => 'Wycisz';

  @override
  String get navStopRecording => 'Zatrzymaj nagrywanie';

  @override
  String get navRecord => 'Nagrywaj przejazd';

  @override
  String get navRecenter => 'Wróć do mnie';

  @override
  String get navRerouting => 'Przeliczam trasę…';

  @override
  String get navWaitingForSignal => 'Czekam na sygnał…';

  @override
  String get navSkipPoint => 'Pomiń punkt';

  @override
  String navThen(String distance) {
    return 'za $distance';
  }

  @override
  String get navEnd => 'Zakończ';

  @override
  String get navEta => 'przyjazd';

  @override
  String get navRemaining => 'zostało';

  @override
  String get navTime => 'czas';

  @override
  String get navHoldToEnd => 'Przytrzymaj, żeby zakończyć nawigację';

  @override
  String get navFinish => 'Koniec';

  @override
  String get scanNoCamera => 'Ten telefon nie ma aparatu.';

  @override
  String get scanCameraDenied =>
      'Bez dostępu do aparatu nie da się zeskanować kodu. Zaproszenie możesz wkleić linkiem.';

  @override
  String scanCameraFailed(String reason) {
    return 'Aparat nie wstał ($reason).';
  }

  @override
  String get scanNotInvite => 'To nie jest zaproszenie do grupy.';

  @override
  String get scanTitle => 'Zeskanuj zaproszenie';

  @override
  String get scanAim => 'Wyceluj w kod QR na cudzym ekranie.';

  @override
  String get scanPasteInstead => 'Wklej link zamiast tego';

  @override
  String get scanPasteInvalid => 'To nie wygląda na zaproszenie do grupy.';

  @override
  String get scanPasteTitle => 'Wklej zaproszenie';

  @override
  String get scanJoin => 'Dołącz';

  @override
  String get groupLeave => 'Wyjdź z grupy';

  @override
  String get groupRetrying => 'Próbuję połączyć się dalej.';

  @override
  String get groupConnected => 'Grupa połączona.';

  @override
  String groupInviteValidUntil(String time) {
    return 'Zaproszenie ważne do $time.';
  }

  @override
  String get groupBackgroundInfo =>
      'Twoja pozycja idzie także przy zgaszonym ekranie, dopóki jesteś w grupie.';

  @override
  String get groupAloneTitle => 'Jesteś sam w grupie';

  @override
  String get groupAloneMessage =>
      'Pokaż komuś kod QR z dołu ekranu albo wyślij link. Nie trzeba zakładać konta.';

  @override
  String get groupColumn => 'Kolumna';

  @override
  String get groupColumnApprox =>
      'Bez policzonej trasy kolejność jest przybliżona — liczy się odległość ode mnie, nie miejsce w kolumnie.';

  @override
  String get groupColumnFromFront => 'Od czoła kolumny.';

  @override
  String get groupToLast => 'do ostatniego';

  @override
  String get groupLastRider => 'zamyka kolumnę';

  @override
  String groupLastSeen(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes min temu',
      one: 'minutę temu',
      zero: 'przed chwilą',
    );
    return 'ostatnio widziany $_temp0';
  }

  @override
  String get groupNow => 'teraz';

  @override
  String groupAgo(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes min temu',
      one: 'minutę temu',
      zero: 'przed chwilą',
    );
    return '$_temp0';
  }

  @override
  String get groupEvents => 'Co się dzieje';

  @override
  String get groupInvite => 'Zaproszenie';

  @override
  String get groupInviteDescription =>
      'Kto ma ten link, ten jest w grupie — innej kontroli dostępu nie ma i dlatego zaproszenie wygasa.';

  @override
  String groupValidUntil(String time) {
    return 'Ważne do $time.';
  }

  @override
  String get groupSendLink => 'Wyślij link';

  @override
  String get groupCopyLink => 'Skopiuj link';

  @override
  String get groupLinkCopied => 'Link skopiowany.';

  @override
  String get groupScan => 'Skanuj cudzy kod';

  @override
  String get groupMe => 'Ty w grupie';

  @override
  String get groupLabel => 'Etykieta';

  @override
  String get groupLabelHelper =>
      'Dwa znaki — tyle mieści się w znaczniku na mapie.';

  @override
  String get groupSpoken => 'Mów o tym, co się dzieje';

  @override
  String get groupSpokenSubtitle =>
      'Odpadnięcie i dłuższy postój czytane głosem, tak jak manewry.';

  @override
  String get decimalSeparator => ',';

  @override
  String get offlineNoEngine =>
      'Ta wersja aplikacji nie ma silnika routingu na telefonie. Trasy liczy wyłącznie instancja.';

  @override
  String get offlineNoGraph =>
      'Żaden pobrany region nie ma pliku routingu. Pobierz go na ekranie regionów — sama mapa daje tło, nie trasy.';

  @override
  String offlineReady(String regions) {
    return 'Trasy policzą się bez zasięgu w regionach: $regions.';
  }

  @override
  String get offlineModeTitle => 'Czym liczyć trasy';

  @override
  String get offlineModeAuto => 'Instancja, a bez zasięgu telefon';

  @override
  String get offlineModeAutoHint =>
      'Zalecane. Instancja zna krętość dróg, więc daje lepsze trasy; telefon wchodzi dopiero, gdy nie ma połączenia.';

  @override
  String get offlineModePrefer => 'Zawsze telefon, gdy ma dane';

  @override
  String get offlineModePreferHint =>
      'Dla jadących z wyłączonym transferem. Trasy będą inne niż te z instancji — patrz niżej.';

  @override
  String get offlineModeOnline => 'Tylko instancja';

  @override
  String get offlineModeOnlineHint =>
      'Pełna jakość profili także w kiepskim zasięgu. Bez połączenia trasa się nie policzy i aplikacja powie to wprost.';

  @override
  String get offlineDiffTitle => 'Czym różni się trasa z telefonu';

  @override
  String get offlineDiffCurves =>
      'Silnik na telefonie nie zna krętości dróg — nie ma czym premiować zakrętów. Zakręty biorą się z bazy krętych korytarzy, przez którą przewlekamy trasę.';

  @override
  String get offlineCorridorsPresent =>
      'Baza korytarzy jest na telefonie — trasy offline będą kręte.';

  @override
  String get offlineCorridorsMissing =>
      'Bazy korytarzy nie ma na telefonie. Bez niej trasy offline są wyraźnie prostsze. Dobierz ją na ekranie regionów.';

  @override
  String offlineDiffHills(String hills, String curvy) {
    return 'Profil „$hills” bez zasięgu schodzi do „$curvy”: silnik nie umie premiować podjazdów, a baza korytarzy nie zna wysokości. Przewyższenia gotowej trasy to osobna sprawa — te potrafimy policzyć.';
  }

  @override
  String offlineDiffBackroads(String profile) {
    return '„$profile” działa zgrubniej: telefon ma jedno pokrętło na drogi główne i nie odróżnia wojewódzkiej od powiatowej.';
  }

  @override
  String get offlineElevationPresent =>
      'Przewyższenia liczymy z rastra wysokości o oczku około 280 m — zgrubniej niż instancja, która ma pełne dane. Liczba jest przybliżona, ale nie zmyślona.';

  @override
  String get offlineElevationMissing =>
      'Przewyższeń trasa z telefonu nie podaje w ogóle: rastra wysokości nie ma na telefonie. Dobierz go na ekranie regionów.';

  @override
  String get offlineDiffLoops =>
      'Pętle nadal układa generator w aplikacji, ze zwykłych tras. Wbudowany generator instancji bez zasięgu nie działa.';

  @override
  String regionDownloaded(String name) {
    return 'Pobrano $name. Mapa działa teraz bez zasięgu.';
  }

  @override
  String get regionDownloadFailed => 'Nie udało się pobrać regionu.';

  @override
  String regionRemoveTitle(String name) {
    return 'Usunąć $name?';
  }

  @override
  String regionRemoveBody(String size) {
    return 'Zwolni się $size. Pobranie na nowo wymaga zasięgu.';
  }

  @override
  String get regionKeep => 'Zostaw';

  @override
  String get regionsNoneAvailable =>
      'Ta instancja nie wystawia regionów do pobrania. Mapa działa wtedy tylko z zasięgiem.';

  @override
  String regionsNoteGraph(String screen) {
    return 'Pobrany region liczy trasy bez zasięgu. Silnik na telefonie nie zna krętości dróg, więc trasy będą inne niż te z instancji — szczegóły w „$screen”.';
  }

  @override
  String get regionsNoteMapOnly =>
      'Pobrany region daje mapę bez zasięgu. Żeby liczyć trasy, dobierz do niego plik routingu — sama mapa to tło, nie trasy.';

  @override
  String regionDataFrom(String date) {
    return 'Dane z $date';
  }

  @override
  String regionProgress(String received, String total) {
    return '$received z $total';
  }

  @override
  String get regionUseMap => 'Mapa z tego regionu';

  @override
  String get regionRemoveData => 'Usuń pobrane dane';

  @override
  String get regionCancel => 'Przerwij';

  @override
  String get regionDownload => 'Pobierz';

  @override
  String get regionKindTiles => 'mapa';

  @override
  String get regionKindCurvy => 'krętość';

  @override
  String get regionKindGraph => 'routing';

  @override
  String get regionKindCorridors => 'korytarze';

  @override
  String get regionKindElevation => 'wysokości';

  @override
  String get aiPageSubtitle =>
      'Model układa zamówienie i opis. Trasę liczy silnik, a współrzędne biorą się z bazy instancji.';

  @override
  String get aiEnable => 'Włącz warstwę AI';

  @override
  String get aiEnableNoEndpoint =>
      'Podaj adres endpointu — bez niego nie ma czego włączać.';

  @override
  String get aiEnableHint =>
      'Wyłączona domyślnie. Nic nie wychodzi z telefonu, dopóki jej nie włączysz.';

  @override
  String get aiWhereTitle => 'Dokąd wysyłać';

  @override
  String get aiEndpointLabel => 'Adres endpointu (zgodny z OpenAI)';

  @override
  String get aiEndpointNoProxy =>
      'Ta instancja nie wystawia własnego proxy AI.';

  @override
  String aiEndpointProxy(String name) {
    return 'Puste = proxy instancji „$name”.';
  }

  @override
  String get aiThisInstance => 'tej instancji';

  @override
  String get aiModel => 'Model';

  @override
  String get aiModelHint => 'np. llama3.1 albo gpt-4o-mini';

  @override
  String get aiKey => 'Klucz API (opcjonalny)';

  @override
  String get aiKeyHelper =>
      'Własny Ollama w sieci domowej i proxy instancji klucza nie potrzebują.';

  @override
  String get aiKeyHide => 'Ukryj klucz';

  @override
  String get aiKeyShow => 'Pokaż klucz';

  @override
  String get aiSentTitle => 'Co wychodzi z telefonu';

  @override
  String get aiSentBody =>
      '• twoje zdanie („kręta pętla 200 km z Kielc”),\n• liczby policzonej trasy: dystans, czas, krętość, nazwy przystanków.';

  @override
  String get aiNotDoneTitle => 'Czego model nie robi';

  @override
  String get aiNotDoneBody =>
      '• nie podaje współrzędnych — biorą się z bazy OpenStreetMap tej instancji,\n• nie opisuje trasy, której nie policzył silnik.';

  @override
  String get instanceBadAddress => 'To nie wygląda na adres instancji.';

  @override
  String instanceConnectFailed(String error) {
    return 'Nie udało się połączyć: $error';
  }

  @override
  String get instanceTitle => 'Instancja';

  @override
  String get instanceSubtitle =>
      'Aplikacja nie ma domyślnego serwera — postaw własny (docker compose) albo wpisz publiczny, któremu ufasz.';

  @override
  String get instanceRemembered =>
      'Adres został zapamiętany — spróbuj połączyć się ponownie.';

  @override
  String get instanceAddress => 'Adres instancji';

  @override
  String get instanceCheck => 'Sprawdź połączenie';

  @override
  String get instanceCheckHint =>
      'Sprawdź adres i to, czy instancja odpowiada na /instance.json.';

  @override
  String get instanceUseCached => 'Pracuj na zapamiętanej instancji';

  @override
  String instanceRegion(String region) {
    return 'Region: $region';
  }

  @override
  String instanceDataDate(String date) {
    return 'Dane z dnia: $date';
  }

  @override
  String get instanceNoInfo => 'brak informacji';

  @override
  String instancePrivacy(String model) {
    return 'Deklaracja prywatności: $model';
  }

  @override
  String get instanceUse => 'Używaj tej instancji';

  @override
  String get trackSaved => 'Zapisano przejazd';

  @override
  String get trackExportGpx => 'Eksport GPX';

  @override
  String get trackDeleted => 'Nagranie usunięte.';

  @override
  String get trackRename => 'Zmień nazwę';

  @override
  String get nameLabel => 'Nazwa';

  @override
  String get trackDeleteTitle => 'Usunąć nagranie?';

  @override
  String trackLive(String km, int points) {
    return '$km km · $points pkt';
  }

  @override
  String get trackLocalOnly => 'Tylko na telefonie — nic nie leci na serwer';

  @override
  String get trackNone => 'Brak nagrań. Włącz nagrywanie przed wyjazdem.';

  @override
  String get busyRoute => 'Liczę trasę…';

  @override
  String busyLoop(int done, int total) {
    return 'Układam pętlę… $done/$total';
  }

  @override
  String get poiCastle => 'Zamek';

  @override
  String get poiRuins => 'Ruiny';

  @override
  String get poiMonument => 'Pomnik';

  @override
  String get poiViewpoint => 'Punkt widokowy';

  @override
  String get poiAttraction => 'Atrakcja';

  @override
  String get poiMuseum => 'Muzeum';

  @override
  String get poiArt => 'Sztuka';

  @override
  String get poiPeak => 'Szczyt';

  @override
  String get poiWaterfall => 'Wodospad';

  @override
  String get poiFuel => 'Stacja paliw';

  @override
  String get poiCafe => 'Kawiarnia';

  @override
  String get poiFood => 'Jedzenie';

  @override
  String get poiCamping => 'Kemping';

  @override
  String get poiLodging => 'Nocleg';

  @override
  String get gpxImportTitle => 'Import pliku GPX';

  @override
  String get gpxImportPlanHint =>
      'Wczytaj waypointy i przelicz trasę na swoim profilu.';

  @override
  String get gpxImportTrack => 'Ślad jak jest';

  @override
  String get gpxImportTrackHint =>
      'Nawiguj po geometrii z pliku — bez przeliczania silnikiem.';

  @override
  String get librarySaveTitle => 'Zapisz trasę';

  @override
  String get librarySaved => 'Trasa zapisana lokalnie.';

  @override
  String get libraryImportGpx => 'Importuj GPX';

  @override
  String get libraryOpenLink => 'Otwórz link';

  @override
  String get librarySaveCurrent => 'Zapisz bieżącą';

  @override
  String get libraryEmpty =>
      'Tu pojawią się ostatnie trasy i te, które oznaczysz gwiazdką. Wszystko zostaje na telefonie.';

  @override
  String get libraryStarred => 'Ulubione';

  @override
  String get libraryRecent => 'Ostatnie';

  @override
  String libraryPoints(int count) {
    return '$count pkt';
  }

  @override
  String get libraryWithGeometry => 'z geometrią';

  @override
  String get libraryUnstar => 'Usuń z ulubionych';

  @override
  String get libraryStar => 'Dodaj do ulubionych';

  @override
  String get poiSheetTitle => 'Miejsca na mapie';

  @override
  String get poiSheetHint =>
      'Dane z instancji (OpenStreetMap). Bez konta, bez wysyłania Twojej trasy.';

  @override
  String get explorerRidden => 'Jasne = jechałeś';

  @override
  String get explorerNotYet => 'Ciemne = jeszcze nie';

  @override
  String get explorerZoomHint => 'Przybliż, by zobaczyć luki';

  @override
  String get chartElevation => 'Profil wysokości';

  @override
  String get chartCurviness => 'Profil krętości';

  @override
  String get curvyHigh => 'bardzo kręte';

  @override
  String get curvyMedium => 'kręte';

  @override
  String get curvyLow => 'lekko kręte';
}
