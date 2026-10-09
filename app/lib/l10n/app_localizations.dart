import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_pl.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('pl'),
  ];

  /// No description provided for @appConnecting.
  ///
  /// In pl, this message translates to:
  /// **'Łączę z instancją…'**
  String get appConnecting;

  /// No description provided for @appLoadingProfiles.
  ///
  /// In pl, this message translates to:
  /// **'Wczytuję profile…'**
  String get appLoadingProfiles;

  /// No description provided for @appearanceTitle.
  ///
  /// In pl, this message translates to:
  /// **'Wygląd'**
  String get appearanceTitle;

  /// No description provided for @appearanceSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Kolory aplikacji i linii trasy. Zmiana działa od razu.'**
  String get appearanceSubtitle;

  /// No description provided for @appearancePalette.
  ///
  /// In pl, this message translates to:
  /// **'Paleta'**
  String get appearancePalette;

  /// No description provided for @appearancePaletteDescription.
  ///
  /// In pl, this message translates to:
  /// **'Dwie, bo na mapie wyglądają inaczej niż na opisie.'**
  String get appearancePaletteDescription;

  /// No description provided for @appearanceBrightness.
  ///
  /// In pl, this message translates to:
  /// **'Jasność'**
  String get appearanceBrightness;

  /// No description provided for @appearanceBrightnessDescription.
  ///
  /// In pl, this message translates to:
  /// **'Ekran jazdy i tak przełącza się sam wraz z zachodem słońca — to ustawienie dotyczy planowania.'**
  String get appearanceBrightnessDescription;

  /// No description provided for @appearanceSystem.
  ///
  /// In pl, this message translates to:
  /// **'System'**
  String get appearanceSystem;

  /// No description provided for @appearanceLight.
  ///
  /// In pl, this message translates to:
  /// **'Jasny'**
  String get appearanceLight;

  /// No description provided for @appearanceDark.
  ///
  /// In pl, this message translates to:
  /// **'Ciemny'**
  String get appearanceDark;

  /// No description provided for @appearanceLanguage.
  ///
  /// In pl, this message translates to:
  /// **'Język'**
  String get appearanceLanguage;

  /// No description provided for @appearanceLanguageDescription.
  ///
  /// In pl, this message translates to:
  /// **'Interfejs i zapowiedzi głosowe. „System” bierze język telefonu.'**
  String get appearanceLanguageDescription;

  /// No description provided for @appearanceOrientation.
  ///
  /// In pl, this message translates to:
  /// **'Orientacja ekranu'**
  String get appearanceOrientation;

  /// No description provided for @appearanceOrientationDescription.
  ///
  /// In pl, this message translates to:
  /// **'Na nawigacji motocyklowej albo telefonie bokiem w uchwycie wybierz „Poziomo” — wtedy wybój nie obróci ekranu w trakcie jazdy.'**
  String get appearanceOrientationDescription;

  /// No description provided for @appearanceOrientationAuto.
  ///
  /// In pl, this message translates to:
  /// **'Auto'**
  String get appearanceOrientationAuto;

  /// No description provided for @appearanceOrientationLandscape.
  ///
  /// In pl, this message translates to:
  /// **'Poziomo'**
  String get appearanceOrientationLandscape;

  /// No description provided for @appearanceOrientationPortrait.
  ///
  /// In pl, this message translates to:
  /// **'Pionowo'**
  String get appearanceOrientationPortrait;

  /// No description provided for @paletteEarth.
  ///
  /// In pl, this message translates to:
  /// **'Ziemia'**
  String get paletteEarth;

  /// No description provided for @paletteEarthDescription.
  ///
  /// In pl, this message translates to:
  /// **'Ciepły brąz — dotychczasowy wygląd aplikacji.'**
  String get paletteEarthDescription;

  /// No description provided for @paletteAzimuth.
  ///
  /// In pl, this message translates to:
  /// **'Azymut'**
  String get paletteAzimuth;

  /// No description provided for @paletteAzimuthDescription.
  ///
  /// In pl, this message translates to:
  /// **'Grafit z bursztynem — mocniejszy kontrast na tle mapy.'**
  String get paletteAzimuthDescription;

  /// No description provided for @sheetNoFuelInRange.
  ///
  /// In pl, this message translates to:
  /// **'Brak stacji w zasięgu baku ({km} km) — tankuj wcześniej.'**
  String sheetNoFuelInRange(int km);

  /// No description provided for @sheetEmptyTitle.
  ///
  /// In pl, this message translates to:
  /// **'Dotknij mapy, by dodać punkty'**
  String get sheetEmptyTitle;

  /// No description provided for @sheetEmptyMessage.
  ///
  /// In pl, this message translates to:
  /// **'Albo zacznij od wyszukania celu, od swojej pozycji lub od pętli spod domu.'**
  String get sheetEmptyMessage;

  /// No description provided for @actionSearch.
  ///
  /// In pl, this message translates to:
  /// **'Szukaj'**
  String get actionSearch;

  /// No description provided for @actionMyLocation.
  ///
  /// In pl, this message translates to:
  /// **'Moja pozycja'**
  String get actionMyLocation;

  /// No description provided for @actionLoop.
  ///
  /// In pl, this message translates to:
  /// **'Pętla'**
  String get actionLoop;

  /// No description provided for @actionClose.
  ///
  /// In pl, this message translates to:
  /// **'Zamknij'**
  String get actionClose;

  /// No description provided for @sheetCalculate.
  ///
  /// In pl, this message translates to:
  /// **'Wyznacz trasę'**
  String get sheetCalculate;

  /// No description provided for @sheetRide.
  ///
  /// In pl, this message translates to:
  /// **'Jedź'**
  String get sheetRide;

  /// No description provided for @sheetShare.
  ///
  /// In pl, this message translates to:
  /// **'Udostępnij'**
  String get sheetShare;

  /// No description provided for @sheetRegions.
  ///
  /// In pl, this message translates to:
  /// **'Regiony'**
  String get sheetRegions;

  /// No description provided for @sheetBlockedAreas.
  ///
  /// In pl, this message translates to:
  /// **'Ominięte odcinki: {count}. Przelicz trasę po każdej blokadzie.'**
  String sheetBlockedAreas(int count);

  /// No description provided for @sheetClear.
  ///
  /// In pl, this message translates to:
  /// **'Wyczyść'**
  String get sheetClear;

  /// No description provided for @hintPointOutOfBounds.
  ///
  /// In pl, this message translates to:
  /// **'Przesuń punkt w obszar, dla którego instancja ma dane.'**
  String get hintPointOutOfBounds;

  /// No description provided for @hintPointNotFound.
  ///
  /// In pl, this message translates to:
  /// **'Dotknij bliżej drogi — w tym miejscu nie ma nic przejezdnego.'**
  String get hintPointNotFound;

  /// No description provided for @hintNetwork.
  ///
  /// In pl, this message translates to:
  /// **'Sprawdź, czy instancja jest osiągalna.'**
  String get hintNetwork;

  /// No description provided for @sheetNoRoute.
  ///
  /// In pl, this message translates to:
  /// **'Brak trasy'**
  String get sheetNoRoute;

  /// No description provided for @sheetRecalculate.
  ///
  /// In pl, this message translates to:
  /// **'Przelicz'**
  String get sheetRecalculate;

  /// No description provided for @statDistance.
  ///
  /// In pl, this message translates to:
  /// **'Dystans'**
  String get statDistance;

  /// No description provided for @statDuration.
  ///
  /// In pl, this message translates to:
  /// **'Czas jazdy'**
  String get statDuration;

  /// No description provided for @statCurves.
  ///
  /// In pl, this message translates to:
  /// **'Udział zakrętów'**
  String get statCurves;

  /// No description provided for @statAscent.
  ///
  /// In pl, this message translates to:
  /// **'Przewyższenie'**
  String get statAscent;

  /// No description provided for @sheetLoopVariants.
  ///
  /// In pl, this message translates to:
  /// **'Warianty pętli'**
  String get sheetLoopVariants;

  /// No description provided for @sheetRouteVariants.
  ///
  /// In pl, this message translates to:
  /// **'Warianty trasy'**
  String get sheetRouteVariants;

  /// No description provided for @loopVariantRepeats.
  ///
  /// In pl, this message translates to:
  /// **'{km} km · {percent}% tymi samymi drogami'**
  String loopVariantRepeats(int km, int percent);

  /// No description provided for @loopVariantScore.
  ///
  /// In pl, this message translates to:
  /// **'ocena {score}/100'**
  String loopVariantScore(int score);

  /// No description provided for @loopVariantMajorRoads.
  ///
  /// In pl, this message translates to:
  /// **'drogi główne {percent}%'**
  String loopVariantMajorRoads(int percent);

  /// No description provided for @loopVariantVia.
  ///
  /// In pl, this message translates to:
  /// **'przez {names}'**
  String loopVariantVia(String names);

  /// No description provided for @loopVariantManyRepeats.
  ///
  /// In pl, this message translates to:
  /// **'dużo powtórek tej samej drogi'**
  String get loopVariantManyRepeats;

  /// No description provided for @aiRouteTitle.
  ///
  /// In pl, this message translates to:
  /// **'Trasa ułożona ze zdania'**
  String get aiRouteTitle;

  /// No description provided for @aiRouteVia.
  ///
  /// In pl, this message translates to:
  /// **'Przez: {stops}'**
  String aiRouteVia(String stops);

  /// No description provided for @sourcePhoneWithCorridors.
  ///
  /// In pl, this message translates to:
  /// **'Policzone na telefonie; zakręty z bazy korytarzy (przez: {names}).'**
  String sourcePhoneWithCorridors(String names);

  /// No description provided for @sourcePhoneWithoutCorridors.
  ///
  /// In pl, this message translates to:
  /// **'Policzone na telefonie, bez bazy korytarzy — trasa jest prostsza niż ta z instancji.'**
  String get sourcePhoneWithoutCorridors;

  /// No description provided for @sourceDegradedProfile.
  ///
  /// In pl, this message translates to:
  /// **'Offline nie zna nachyleń — użyto profilu „{profile}”.'**
  String sourceDegradedProfile(String profile);

  /// No description provided for @profileSheetTitle.
  ///
  /// In pl, this message translates to:
  /// **'Jak kręta ma być trasa?'**
  String get profileSheetTitle;

  /// No description provided for @tuningCurviness.
  ///
  /// In pl, this message translates to:
  /// **'Agresywność krętości'**
  String get tuningCurviness;

  /// No description provided for @tuningCurvinessHint.
  ///
  /// In pl, this message translates to:
  /// **'niżej — prościej, wyżej — więcej zakrętów'**
  String get tuningCurvinessHint;

  /// No description provided for @tuningDetour.
  ///
  /// In pl, this message translates to:
  /// **'Akceptowane nadłożenie'**
  String get tuningDetour;

  /// No description provided for @tuningDetourHint.
  ///
  /// In pl, this message translates to:
  /// **'ile kilometrów wolno dołożyć dla lepszej drogi'**
  String get tuningDetourHint;

  /// No description provided for @fuelRangeTitle.
  ///
  /// In pl, this message translates to:
  /// **'Zasięg baku'**
  String get fuelRangeTitle;

  /// No description provided for @fuelRangeSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Ostrzeżenia o stacjach wzdłuż trasy'**
  String get fuelRangeSubtitle;

  /// No description provided for @aiSettingsTitle.
  ///
  /// In pl, this message translates to:
  /// **'Planowanie zdaniem'**
  String get aiSettingsTitle;

  /// No description provided for @aiSettingsSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Adres modelu i włącznik warstwy AI'**
  String get aiSettingsSubtitle;

  /// No description provided for @avoidSheetTitle.
  ///
  /// In pl, this message translates to:
  /// **'Których dróg unikać?'**
  String get avoidSheetTitle;

  /// No description provided for @avoidMotorways.
  ///
  /// In pl, this message translates to:
  /// **'Autostrady i ekspresówki'**
  String get avoidMotorways;

  /// No description provided for @avoidMainRoads.
  ///
  /// In pl, this message translates to:
  /// **'Drogi główne'**
  String get avoidMainRoads;

  /// No description provided for @avoidUnpaved.
  ///
  /// In pl, this message translates to:
  /// **'Nawierzchnie nieutwardzone'**
  String get avoidUnpaved;

  /// No description provided for @avoidFerries.
  ///
  /// In pl, this message translates to:
  /// **'Promy'**
  String get avoidFerries;

  /// No description provided for @avoidStrict.
  ///
  /// In pl, this message translates to:
  /// **'Zakaz jest bezwzględny — silnik nadłoży drogi, zamiast poprowadzić trasę zakazanym odcinkiem.'**
  String get avoidStrict;

  /// No description provided for @waypointsSheetTitle.
  ///
  /// In pl, this message translates to:
  /// **'Punkty trasy'**
  String get waypointsSheetTitle;

  /// No description provided for @waypointsEmpty.
  ///
  /// In pl, this message translates to:
  /// **'Dotknij mapy, by dodać pierwszy punkt.'**
  String get waypointsEmpty;

  /// No description provided for @waypointsReverse.
  ///
  /// In pl, this message translates to:
  /// **'Odwróć trasę'**
  String get waypointsReverse;

  /// No description provided for @waypointsClearAll.
  ///
  /// In pl, this message translates to:
  /// **'Wyczyść wszystkie'**
  String get waypointsClearAll;

  /// No description provided for @waypointRemove.
  ///
  /// In pl, this message translates to:
  /// **'Usuń punkt'**
  String get waypointRemove;

  /// No description provided for @loopSheetTitle.
  ///
  /// In pl, this message translates to:
  /// **'Pętla — wróć tam, skąd ruszyłeś'**
  String get loopSheetTitle;

  /// No description provided for @loopStart.
  ///
  /// In pl, this message translates to:
  /// **'Start'**
  String get loopStart;

  /// No description provided for @loopProfile.
  ///
  /// In pl, this message translates to:
  /// **'Charakter trasy'**
  String get loopProfile;

  /// No description provided for @loopAnchorsTitle.
  ///
  /// In pl, this message translates to:
  /// **'Prowadź przez'**
  String get loopAnchorsTitle;

  /// No description provided for @loopAnchorsCorridors.
  ///
  /// In pl, this message translates to:
  /// **'Kręte drogi'**
  String get loopAnchorsCorridors;

  /// No description provided for @loopAnchorsCorridorsHint.
  ///
  /// In pl, this message translates to:
  /// **'Punkty lądują na krętych odcinkach z mapy krętości.'**
  String get loopAnchorsCorridorsHint;

  /// No description provided for @loopAnchorsCorridorsMissing.
  ///
  /// In pl, this message translates to:
  /// **'Ta instancja nie ma bazy krętości.'**
  String get loopAnchorsCorridorsMissing;

  /// No description provided for @loopAnchorsPlaces.
  ///
  /// In pl, this message translates to:
  /// **'Miejscowości'**
  String get loopAnchorsPlaces;

  /// No description provided for @loopAnchorsPlacesHint.
  ///
  /// In pl, this message translates to:
  /// **'Przez miasteczka i wsie — będzie gdzie stanąć i zjeść.'**
  String get loopAnchorsPlacesHint;

  /// No description provided for @loopAnchorsPlacesMissing.
  ///
  /// In pl, this message translates to:
  /// **'Ta instancja nie wystawia indeksu miejscowości.'**
  String get loopAnchorsPlacesMissing;

  /// No description provided for @loopAnchorsCircle.
  ///
  /// In pl, this message translates to:
  /// **'Sam okrąg'**
  String get loopAnchorsCircle;

  /// No description provided for @loopAnchorsCircleHint.
  ///
  /// In pl, this message translates to:
  /// **'Bez dociągania do czegokolwiek. Tylko dystans i powrót w to samo miejsce.'**
  String get loopAnchorsCircleHint;

  /// No description provided for @loopBuild.
  ///
  /// In pl, this message translates to:
  /// **'Ułóż pętlę'**
  String get loopBuild;

  /// No description provided for @hazardsSheetTitle.
  ///
  /// In pl, this message translates to:
  /// **'Ostrzeżenia na trasie'**
  String get hazardsSheetTitle;

  /// No description provided for @hazardFromStart.
  ///
  /// In pl, this message translates to:
  /// **'{km} km od startu'**
  String hazardFromStart(String km);

  /// No description provided for @hazardShowOnMap.
  ///
  /// In pl, this message translates to:
  /// **'Pokaż na mapie'**
  String get hazardShowOnMap;

  /// No description provided for @hazardHideOnRoute.
  ///
  /// In pl, this message translates to:
  /// **'Ukryj na tej trasie'**
  String get hazardHideOnRoute;

  /// No description provided for @hazardSectionLength.
  ///
  /// In pl, this message translates to:
  /// **'Długość odcinka'**
  String get hazardSectionLength;

  /// No description provided for @hazardCoordinates.
  ///
  /// In pl, this message translates to:
  /// **'Współrzędne'**
  String get hazardCoordinates;

  /// No description provided for @hazardSource.
  ///
  /// In pl, this message translates to:
  /// **'Źródło'**
  String get hazardSource;

  /// No description provided for @hazardSourceGitd.
  ///
  /// In pl, this message translates to:
  /// **'Rejestr GITD (CANARD), CC0'**
  String get hazardSourceGitd;

  /// No description provided for @hazardSourceUnknown.
  ///
  /// In pl, this message translates to:
  /// **'nieznane'**
  String get hazardSourceUnknown;

  /// No description provided for @hazardAddAsWaypoint.
  ///
  /// In pl, this message translates to:
  /// **'Dodaj jako punkt trasy'**
  String get hazardAddAsWaypoint;

  /// No description provided for @searchNothingFound.
  ///
  /// In pl, this message translates to:
  /// **'Nic nie znaleziono.'**
  String get searchNothingFound;

  /// No description provided for @searchConnectionFailed.
  ///
  /// In pl, this message translates to:
  /// **'Nie udało się połączyć z instancją.'**
  String get searchConnectionFailed;

  /// No description provided for @searchHint.
  ///
  /// In pl, this message translates to:
  /// **'Miejscowość, ulica, obiekt…'**
  String get searchHint;

  /// No description provided for @waypointMove.
  ///
  /// In pl, this message translates to:
  /// **'Przesuń'**
  String get waypointMove;

  /// No description provided for @waypointDelete.
  ///
  /// In pl, this message translates to:
  /// **'Usuń'**
  String get waypointDelete;

  /// No description provided for @waypointChecking.
  ///
  /// In pl, this message translates to:
  /// **'Sprawdzam…'**
  String get waypointChecking;

  /// No description provided for @waypointNear.
  ///
  /// In pl, this message translates to:
  /// **'okolice: {name} ({km} km)'**
  String waypointNear(String name, String km);

  /// No description provided for @pointRemoved.
  ///
  /// In pl, this message translates to:
  /// **'Usunięto punkt {number}'**
  String pointRemoved(int number);

  /// No description provided for @pointMoved.
  ///
  /// In pl, this message translates to:
  /// **'Przesunięto punkt {number}'**
  String pointMoved(int number);

  /// No description provided for @actionUndo.
  ///
  /// In pl, this message translates to:
  /// **'Cofnij'**
  String get actionUndo;

  /// No description provided for @actionCancel.
  ///
  /// In pl, this message translates to:
  /// **'Anuluj'**
  String get actionCancel;

  /// No description provided for @actionSave.
  ///
  /// In pl, this message translates to:
  /// **'Zapisz'**
  String get actionSave;

  /// No description provided for @actionOpen.
  ///
  /// In pl, this message translates to:
  /// **'Otwórz'**
  String get actionOpen;

  /// No description provided for @fuelRangeOff.
  ///
  /// In pl, this message translates to:
  /// **'wył.'**
  String get fuelRangeOff;

  /// No description provided for @fuelRangeHint.
  ///
  /// In pl, this message translates to:
  /// **'Zero wyłącza ostrzeżenia. Inaczej sprawdzamy stacje wzdłuż trasy.'**
  String get fuelRangeHint;

  /// No description provided for @noPosition.
  ///
  /// In pl, this message translates to:
  /// **'Brak pozycji — sprawdź zgodę na lokalizację i GPS.'**
  String get noPosition;

  /// No description provided for @loopStartFirstPoint.
  ///
  /// In pl, this message translates to:
  /// **'pierwszy punkt'**
  String get loopStartFirstPoint;

  /// No description provided for @loopStartMapCenter.
  ///
  /// In pl, this message translates to:
  /// **'środek mapy'**
  String get loopStartMapCenter;

  /// No description provided for @loopStartMyLocation.
  ///
  /// In pl, this message translates to:
  /// **'Twoja lokalizacja'**
  String get loopStartMyLocation;

  /// No description provided for @aiDialogTitle.
  ///
  /// In pl, this message translates to:
  /// **'Zaplanuj zdaniem'**
  String get aiDialogTitle;

  /// No description provided for @aiDialogHint.
  ///
  /// In pl, this message translates to:
  /// **'Kręta pętla 200 km z Kielc, zamki po drodze, bez ekspresówek'**
  String get aiDialogHint;

  /// No description provided for @aiDialogExplain.
  ///
  /// In pl, this message translates to:
  /// **'Współrzędne biorą się z mapy miejsc, trasę liczy silnik. Model układa tylko zamówienie i opis.'**
  String get aiDialogExplain;

  /// No description provided for @aiDialogPlan.
  ///
  /// In pl, this message translates to:
  /// **'Planuj'**
  String get aiDialogPlan;

  /// No description provided for @shareLinkTitle.
  ///
  /// In pl, this message translates to:
  /// **'Link do trasy'**
  String get shareLinkTitle;

  /// No description provided for @shareLinkSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Punkty i ustawienia. Odbiorca liczy trasę u siebie.'**
  String get shareLinkSubtitle;

  /// No description provided for @shareGpxTitle.
  ///
  /// In pl, this message translates to:
  /// **'Plik GPX'**
  String get shareGpxTitle;

  /// No description provided for @shareGpxSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Gotowa geometria dla innej nawigacji i komputera pokładowego.'**
  String get shareGpxSubtitle;

  /// No description provided for @openLinkTitle.
  ///
  /// In pl, this message translates to:
  /// **'Otwórz link z trasą'**
  String get openLinkTitle;

  /// No description provided for @openLinkHint.
  ///
  /// In pl, this message translates to:
  /// **'Wklej link albo całą wiadomość'**
  String get openLinkHint;

  /// No description provided for @routeLoaded.
  ///
  /// In pl, this message translates to:
  /// **'Trasa wczytana. Naciśnij „Przelicz”, jeśli chcesz ją odświeżyć.'**
  String get routeLoaded;

  /// No description provided for @gpxEmpty.
  ///
  /// In pl, this message translates to:
  /// **'Plik GPX jest pusty.'**
  String get gpxEmpty;

  /// No description provided for @gpxNotGpx.
  ///
  /// In pl, this message translates to:
  /// **'To nie wygląda na plik GPX.'**
  String get gpxNotGpx;

  /// No description provided for @gpxNoPoints.
  ///
  /// In pl, this message translates to:
  /// **'W pliku nie ma ani dwóch punktów, ani śladu trasy.'**
  String get gpxNoPoints;

  /// No description provided for @gpxTooFewPoints.
  ///
  /// In pl, this message translates to:
  /// **'Za mało punktów, żeby zbudować trasę.'**
  String get gpxTooFewPoints;

  /// No description provided for @gpxLoaded.
  ///
  /// In pl, this message translates to:
  /// **'GPX wczytany. Naciśnij „Przelicz”, jeśli to plan punktów.'**
  String get gpxLoaded;

  /// No description provided for @notRouteLink.
  ///
  /// In pl, this message translates to:
  /// **'To nie jest link z trasą.'**
  String get notRouteLink;

  /// No description provided for @linkPlanLoaded.
  ///
  /// In pl, this message translates to:
  /// **'{name}: {count} pkt. Naciśnij „Przelicz”.'**
  String linkPlanLoaded(String name, int count);

  /// No description provided for @linkPlanDefaultName.
  ///
  /// In pl, this message translates to:
  /// **'Trasa z linku'**
  String get linkPlanDefaultName;

  /// No description provided for @mapCurvyHide.
  ///
  /// In pl, this message translates to:
  /// **'Ukryj mapę krętości'**
  String get mapCurvyHide;

  /// No description provided for @mapCurvyShow.
  ///
  /// In pl, this message translates to:
  /// **'Pokaż mapę krętości'**
  String get mapCurvyShow;

  /// No description provided for @mapPoiHide.
  ///
  /// In pl, this message translates to:
  /// **'Ukryj miejsca'**
  String get mapPoiHide;

  /// No description provided for @mapPoiShow.
  ///
  /// In pl, this message translates to:
  /// **'Pokaż miejsca'**
  String get mapPoiShow;

  /// No description provided for @mapExplorerHide.
  ///
  /// In pl, this message translates to:
  /// **'Ukryj Odkrywcę'**
  String get mapExplorerHide;

  /// No description provided for @mapExplorerShow.
  ///
  /// In pl, this message translates to:
  /// **'Pokaż Odkrywcę'**
  String get mapExplorerShow;

  /// No description provided for @mapBlockActive.
  ///
  /// In pl, this message translates to:
  /// **'Dotknij trasy, by ją ominąć'**
  String get mapBlockActive;

  /// No description provided for @mapBlock.
  ///
  /// In pl, this message translates to:
  /// **'Blokuj odcinek trasy'**
  String get mapBlock;

  /// No description provided for @mapZoomIn.
  ///
  /// In pl, this message translates to:
  /// **'Przybliż'**
  String get mapZoomIn;

  /// No description provided for @mapZoomOut.
  ///
  /// In pl, this message translates to:
  /// **'Oddal'**
  String get mapZoomOut;

  /// No description provided for @mapNorthUp.
  ///
  /// In pl, this message translates to:
  /// **'Północ u góry'**
  String get mapNorthUp;

  /// No description provided for @mapShowMyLocation.
  ///
  /// In pl, this message translates to:
  /// **'Pokaż moją pozycję'**
  String get mapShowMyLocation;

  /// No description provided for @recordingChip.
  ///
  /// In pl, this message translates to:
  /// **'Nagrywanie… {km} km'**
  String recordingChip(String km);

  /// No description provided for @movingPoint.
  ///
  /// In pl, this message translates to:
  /// **'Przenoszę punkt {number}'**
  String movingPoint(int number);

  /// No description provided for @movingPointHint.
  ///
  /// In pl, this message translates to:
  /// **'Dotknij mapy w nowym miejscu.'**
  String get movingPointHint;

  /// No description provided for @pillAvoid.
  ///
  /// In pl, this message translates to:
  /// **'Unikaj'**
  String get pillAvoid;

  /// No description provided for @pillAvoidCount.
  ///
  /// In pl, this message translates to:
  /// **'Unikaj ({count})'**
  String pillAvoidCount(int count);

  /// No description provided for @pillAi.
  ///
  /// In pl, this message translates to:
  /// **'Zdaniem'**
  String get pillAi;

  /// No description provided for @pillGroup.
  ///
  /// In pl, this message translates to:
  /// **'Grupa'**
  String get pillGroup;

  /// No description provided for @pillGroupCount.
  ///
  /// In pl, this message translates to:
  /// **'Grupa ({count})'**
  String pillGroupCount(int count);

  /// No description provided for @searchPlace.
  ///
  /// In pl, this message translates to:
  /// **'Szukaj miejsca'**
  String get searchPlace;

  /// No description provided for @searchUnavailable.
  ///
  /// In pl, this message translates to:
  /// **'Ta instancja nie ma wyszukiwarki'**
  String get searchUnavailable;

  /// No description provided for @offlineChip.
  ///
  /// In pl, this message translates to:
  /// **'Offline'**
  String get offlineChip;

  /// No description provided for @reconnect.
  ///
  /// In pl, this message translates to:
  /// **'Połącz ponownie'**
  String get reconnect;

  /// No description provided for @menuSettings.
  ///
  /// In pl, this message translates to:
  /// **'Ustawienia'**
  String get menuSettings;

  /// No description provided for @menuEnforcementWarnings.
  ///
  /// In pl, this message translates to:
  /// **'Ostrzegaj o kontroli prędkości'**
  String get menuEnforcementWarnings;

  /// No description provided for @menuLibrary.
  ///
  /// In pl, this message translates to:
  /// **'Trasy i pliki'**
  String get menuLibrary;

  /// No description provided for @menuTracks.
  ///
  /// In pl, this message translates to:
  /// **'Nagrane przejazdy'**
  String get menuTracks;

  /// No description provided for @menuRegions.
  ///
  /// In pl, this message translates to:
  /// **'Regiony offline'**
  String get menuRegions;

  /// No description provided for @menuOfflineRouting.
  ///
  /// In pl, this message translates to:
  /// **'Routing bez zasięgu'**
  String get menuOfflineRouting;

  /// No description provided for @menuGroup.
  ///
  /// In pl, this message translates to:
  /// **'Jazda w grupie'**
  String get menuGroup;

  /// No description provided for @menuInstance.
  ///
  /// In pl, this message translates to:
  /// **'Zmień instancję'**
  String get menuInstance;

  /// No description provided for @waypointPinMoving.
  ///
  /// In pl, this message translates to:
  /// **'Dotknij mapy, by przenieść ten punkt'**
  String get waypointPinMoving;

  /// No description provided for @waypointPinTap.
  ///
  /// In pl, this message translates to:
  /// **'Dotknij, by zobaczyć punkt'**
  String get waypointPinTap;

  /// No description provided for @navViewIsometric.
  ///
  /// In pl, this message translates to:
  /// **'Widok izometryczny'**
  String get navViewIsometric;

  /// No description provided for @navViewFollow.
  ///
  /// In pl, this message translates to:
  /// **'Widok śledzący z bliska'**
  String get navViewFollow;

  /// No description provided for @navViewNorthUp.
  ///
  /// In pl, this message translates to:
  /// **'Widok z góry, północ na górze'**
  String get navViewNorthUp;

  /// No description provided for @navViewTooltip.
  ///
  /// In pl, this message translates to:
  /// **'{view} — dotknij, by zmienić'**
  String navViewTooltip(String view);

  /// No description provided for @navNoLocationAccess.
  ///
  /// In pl, this message translates to:
  /// **'Brak dostępu do lokalizacji.'**
  String get navNoLocationAccess;

  /// No description provided for @navUnmute.
  ///
  /// In pl, this message translates to:
  /// **'Włącz głos'**
  String get navUnmute;

  /// No description provided for @navMute.
  ///
  /// In pl, this message translates to:
  /// **'Wycisz'**
  String get navMute;

  /// No description provided for @navStopRecording.
  ///
  /// In pl, this message translates to:
  /// **'Zatrzymaj nagrywanie'**
  String get navStopRecording;

  /// No description provided for @navRecord.
  ///
  /// In pl, this message translates to:
  /// **'Nagrywaj przejazd'**
  String get navRecord;

  /// No description provided for @navRecenter.
  ///
  /// In pl, this message translates to:
  /// **'Wróć do mnie'**
  String get navRecenter;

  /// No description provided for @navRerouting.
  ///
  /// In pl, this message translates to:
  /// **'Przeliczam trasę…'**
  String get navRerouting;

  /// No description provided for @navWaitingForSignal.
  ///
  /// In pl, this message translates to:
  /// **'Czekam na sygnał…'**
  String get navWaitingForSignal;

  /// No description provided for @navSkipPoint.
  ///
  /// In pl, this message translates to:
  /// **'Pomiń punkt'**
  String get navSkipPoint;

  /// No description provided for @navThen.
  ///
  /// In pl, this message translates to:
  /// **'za {distance}'**
  String navThen(String distance);

  /// No description provided for @navEnd.
  ///
  /// In pl, this message translates to:
  /// **'Zakończ'**
  String get navEnd;

  /// No description provided for @navEta.
  ///
  /// In pl, this message translates to:
  /// **'przyjazd'**
  String get navEta;

  /// No description provided for @navRemaining.
  ///
  /// In pl, this message translates to:
  /// **'zostało'**
  String get navRemaining;

  /// No description provided for @navTime.
  ///
  /// In pl, this message translates to:
  /// **'czas'**
  String get navTime;

  /// No description provided for @navHoldToEnd.
  ///
  /// In pl, this message translates to:
  /// **'Przytrzymaj, żeby zakończyć nawigację'**
  String get navHoldToEnd;

  /// No description provided for @navFinish.
  ///
  /// In pl, this message translates to:
  /// **'Koniec'**
  String get navFinish;

  /// No description provided for @scanNoCamera.
  ///
  /// In pl, this message translates to:
  /// **'Ten telefon nie ma aparatu.'**
  String get scanNoCamera;

  /// No description provided for @scanCameraDenied.
  ///
  /// In pl, this message translates to:
  /// **'Bez dostępu do aparatu nie da się zeskanować kodu. Zaproszenie możesz wkleić linkiem.'**
  String get scanCameraDenied;

  /// No description provided for @scanCameraFailed.
  ///
  /// In pl, this message translates to:
  /// **'Aparat nie wstał ({reason}).'**
  String scanCameraFailed(String reason);

  /// No description provided for @scanNotInvite.
  ///
  /// In pl, this message translates to:
  /// **'To nie jest zaproszenie do grupy.'**
  String get scanNotInvite;

  /// No description provided for @scanTitle.
  ///
  /// In pl, this message translates to:
  /// **'Zeskanuj zaproszenie'**
  String get scanTitle;

  /// No description provided for @scanAim.
  ///
  /// In pl, this message translates to:
  /// **'Wyceluj w kod QR na cudzym ekranie.'**
  String get scanAim;

  /// No description provided for @scanPasteInstead.
  ///
  /// In pl, this message translates to:
  /// **'Wklej link zamiast tego'**
  String get scanPasteInstead;

  /// No description provided for @scanPasteInvalid.
  ///
  /// In pl, this message translates to:
  /// **'To nie wygląda na zaproszenie do grupy.'**
  String get scanPasteInvalid;

  /// No description provided for @scanPasteTitle.
  ///
  /// In pl, this message translates to:
  /// **'Wklej zaproszenie'**
  String get scanPasteTitle;

  /// No description provided for @scanJoin.
  ///
  /// In pl, this message translates to:
  /// **'Dołącz'**
  String get scanJoin;

  /// No description provided for @groupLeave.
  ///
  /// In pl, this message translates to:
  /// **'Wyjdź z grupy'**
  String get groupLeave;

  /// No description provided for @groupRetrying.
  ///
  /// In pl, this message translates to:
  /// **'Próbuję połączyć się dalej.'**
  String get groupRetrying;

  /// No description provided for @groupConnected.
  ///
  /// In pl, this message translates to:
  /// **'Grupa połączona.'**
  String get groupConnected;

  /// No description provided for @groupInviteValidUntil.
  ///
  /// In pl, this message translates to:
  /// **'Zaproszenie ważne do {time}.'**
  String groupInviteValidUntil(String time);

  /// No description provided for @groupBackgroundInfo.
  ///
  /// In pl, this message translates to:
  /// **'Twoja pozycja idzie także przy zgaszonym ekranie, dopóki jesteś w grupie.'**
  String get groupBackgroundInfo;

  /// No description provided for @groupAloneTitle.
  ///
  /// In pl, this message translates to:
  /// **'Jesteś sam w grupie'**
  String get groupAloneTitle;

  /// No description provided for @groupAloneMessage.
  ///
  /// In pl, this message translates to:
  /// **'Pokaż komuś kod QR z dołu ekranu albo wyślij link. Nie trzeba zakładać konta.'**
  String get groupAloneMessage;

  /// No description provided for @groupColumn.
  ///
  /// In pl, this message translates to:
  /// **'Kolumna'**
  String get groupColumn;

  /// No description provided for @groupColumnApprox.
  ///
  /// In pl, this message translates to:
  /// **'Bez policzonej trasy kolejność jest przybliżona — liczy się odległość ode mnie, nie miejsce w kolumnie.'**
  String get groupColumnApprox;

  /// No description provided for @groupColumnFromFront.
  ///
  /// In pl, this message translates to:
  /// **'Od czoła kolumny.'**
  String get groupColumnFromFront;

  /// No description provided for @groupToLast.
  ///
  /// In pl, this message translates to:
  /// **'do ostatniego'**
  String get groupToLast;

  /// No description provided for @groupLastRider.
  ///
  /// In pl, this message translates to:
  /// **'zamyka kolumnę'**
  String get groupLastRider;

  /// No description provided for @groupLastSeen.
  ///
  /// In pl, this message translates to:
  /// **'ostatnio widziany {minutes, plural, =0{przed chwilą} =1{minutę temu} other{{minutes} min temu}}'**
  String groupLastSeen(int minutes);

  /// No description provided for @groupNow.
  ///
  /// In pl, this message translates to:
  /// **'teraz'**
  String get groupNow;

  /// No description provided for @groupAgo.
  ///
  /// In pl, this message translates to:
  /// **'{minutes, plural, =0{przed chwilą} =1{minutę temu} other{{minutes} min temu}}'**
  String groupAgo(int minutes);

  /// No description provided for @groupEvents.
  ///
  /// In pl, this message translates to:
  /// **'Co się dzieje'**
  String get groupEvents;

  /// No description provided for @groupInvite.
  ///
  /// In pl, this message translates to:
  /// **'Zaproszenie'**
  String get groupInvite;

  /// No description provided for @groupInviteDescription.
  ///
  /// In pl, this message translates to:
  /// **'Kto ma ten link, ten jest w grupie — innej kontroli dostępu nie ma i dlatego zaproszenie wygasa.'**
  String get groupInviteDescription;

  /// No description provided for @groupValidUntil.
  ///
  /// In pl, this message translates to:
  /// **'Ważne do {time}.'**
  String groupValidUntil(String time);

  /// No description provided for @groupSendLink.
  ///
  /// In pl, this message translates to:
  /// **'Wyślij link'**
  String get groupSendLink;

  /// No description provided for @groupCopyLink.
  ///
  /// In pl, this message translates to:
  /// **'Skopiuj link'**
  String get groupCopyLink;

  /// No description provided for @groupLinkCopied.
  ///
  /// In pl, this message translates to:
  /// **'Link skopiowany.'**
  String get groupLinkCopied;

  /// No description provided for @groupScan.
  ///
  /// In pl, this message translates to:
  /// **'Skanuj cudzy kod'**
  String get groupScan;

  /// No description provided for @groupMe.
  ///
  /// In pl, this message translates to:
  /// **'Ty w grupie'**
  String get groupMe;

  /// No description provided for @groupLabel.
  ///
  /// In pl, this message translates to:
  /// **'Etykieta'**
  String get groupLabel;

  /// No description provided for @groupLabelHelper.
  ///
  /// In pl, this message translates to:
  /// **'Dwa znaki — tyle mieści się w znaczniku na mapie.'**
  String get groupLabelHelper;

  /// No description provided for @groupSpoken.
  ///
  /// In pl, this message translates to:
  /// **'Mów o tym, co się dzieje'**
  String get groupSpoken;

  /// No description provided for @groupSpokenSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Odpadnięcie i dłuższy postój czytane głosem, tak jak manewry.'**
  String get groupSpokenSubtitle;

  /// Separator dziesiętny w liczbach wyświetlanych bez NumberFormat.
  ///
  /// In pl, this message translates to:
  /// **','**
  String get decimalSeparator;

  /// No description provided for @offlineNoEngine.
  ///
  /// In pl, this message translates to:
  /// **'Ta wersja aplikacji nie ma silnika routingu na telefonie. Trasy liczy wyłącznie instancja.'**
  String get offlineNoEngine;

  /// No description provided for @offlineNoGraph.
  ///
  /// In pl, this message translates to:
  /// **'Żaden pobrany region nie ma pliku routingu. Pobierz go na ekranie regionów — sama mapa daje tło, nie trasy.'**
  String get offlineNoGraph;

  /// No description provided for @offlineReady.
  ///
  /// In pl, this message translates to:
  /// **'Trasy policzą się bez zasięgu w regionach: {regions}.'**
  String offlineReady(String regions);

  /// No description provided for @offlineModeTitle.
  ///
  /// In pl, this message translates to:
  /// **'Czym liczyć trasy'**
  String get offlineModeTitle;

  /// No description provided for @offlineModeAuto.
  ///
  /// In pl, this message translates to:
  /// **'Instancja, a bez zasięgu telefon'**
  String get offlineModeAuto;

  /// No description provided for @offlineModeAutoHint.
  ///
  /// In pl, this message translates to:
  /// **'Zalecane. Instancja zna krętość dróg, więc daje lepsze trasy; telefon wchodzi dopiero, gdy nie ma połączenia.'**
  String get offlineModeAutoHint;

  /// No description provided for @offlineModePrefer.
  ///
  /// In pl, this message translates to:
  /// **'Zawsze telefon, gdy ma dane'**
  String get offlineModePrefer;

  /// No description provided for @offlineModePreferHint.
  ///
  /// In pl, this message translates to:
  /// **'Dla jadących z wyłączonym transferem. Trasy będą inne niż te z instancji — patrz niżej.'**
  String get offlineModePreferHint;

  /// No description provided for @offlineModeOnline.
  ///
  /// In pl, this message translates to:
  /// **'Tylko instancja'**
  String get offlineModeOnline;

  /// No description provided for @offlineModeOnlineHint.
  ///
  /// In pl, this message translates to:
  /// **'Pełna jakość profili także w kiepskim zasięgu. Bez połączenia trasa się nie policzy i aplikacja powie to wprost.'**
  String get offlineModeOnlineHint;

  /// No description provided for @offlineDiffTitle.
  ///
  /// In pl, this message translates to:
  /// **'Czym różni się trasa z telefonu'**
  String get offlineDiffTitle;

  /// No description provided for @offlineDiffCurves.
  ///
  /// In pl, this message translates to:
  /// **'Silnik na telefonie nie zna krętości dróg — nie ma czym premiować zakrętów. Zakręty biorą się z bazy krętych korytarzy, przez którą przewlekamy trasę.'**
  String get offlineDiffCurves;

  /// No description provided for @offlineCorridorsPresent.
  ///
  /// In pl, this message translates to:
  /// **'Baza korytarzy jest na telefonie — trasy offline będą kręte.'**
  String get offlineCorridorsPresent;

  /// No description provided for @offlineCorridorsMissing.
  ///
  /// In pl, this message translates to:
  /// **'Bazy korytarzy nie ma na telefonie. Bez niej trasy offline są wyraźnie prostsze. Dobierz ją na ekranie regionów.'**
  String get offlineCorridorsMissing;

  /// No description provided for @offlineDiffHills.
  ///
  /// In pl, this message translates to:
  /// **'Profil „{hills}” bez zasięgu schodzi do „{curvy}”: silnik nie umie premiować podjazdów, a baza korytarzy nie zna wysokości. Przewyższenia gotowej trasy to osobna sprawa — te potrafimy policzyć.'**
  String offlineDiffHills(String hills, String curvy);

  /// No description provided for @offlineDiffBackroads.
  ///
  /// In pl, this message translates to:
  /// **'„{profile}” działa zgrubniej: telefon ma jedno pokrętło na drogi główne i nie odróżnia wojewódzkiej od powiatowej.'**
  String offlineDiffBackroads(String profile);

  /// No description provided for @offlineElevationPresent.
  ///
  /// In pl, this message translates to:
  /// **'Przewyższenia liczymy z rastra wysokości o oczku około 280 m — zgrubniej niż instancja, która ma pełne dane. Liczba jest przybliżona, ale nie zmyślona.'**
  String get offlineElevationPresent;

  /// No description provided for @offlineElevationMissing.
  ///
  /// In pl, this message translates to:
  /// **'Przewyższeń trasa z telefonu nie podaje w ogóle: rastra wysokości nie ma na telefonie. Dobierz go na ekranie regionów.'**
  String get offlineElevationMissing;

  /// No description provided for @offlineDiffLoops.
  ///
  /// In pl, this message translates to:
  /// **'Pętle nadal układa generator w aplikacji, ze zwykłych tras. Wbudowany generator instancji bez zasięgu nie działa.'**
  String get offlineDiffLoops;

  /// No description provided for @regionDownloaded.
  ///
  /// In pl, this message translates to:
  /// **'Pobrano {name}. Mapa działa teraz bez zasięgu.'**
  String regionDownloaded(String name);

  /// No description provided for @regionDownloadFailed.
  ///
  /// In pl, this message translates to:
  /// **'Nie udało się pobrać regionu.'**
  String get regionDownloadFailed;

  /// No description provided for @regionRemoveTitle.
  ///
  /// In pl, this message translates to:
  /// **'Usunąć {name}?'**
  String regionRemoveTitle(String name);

  /// No description provided for @regionRemoveBody.
  ///
  /// In pl, this message translates to:
  /// **'Zwolni się {size}. Pobranie na nowo wymaga zasięgu.'**
  String regionRemoveBody(String size);

  /// No description provided for @regionKeep.
  ///
  /// In pl, this message translates to:
  /// **'Zostaw'**
  String get regionKeep;

  /// No description provided for @regionsNoneAvailable.
  ///
  /// In pl, this message translates to:
  /// **'Ta instancja nie wystawia regionów do pobrania. Mapa działa wtedy tylko z zasięgiem.'**
  String get regionsNoneAvailable;

  /// No description provided for @regionsNoteGraph.
  ///
  /// In pl, this message translates to:
  /// **'Pobrany region liczy trasy bez zasięgu. Silnik na telefonie nie zna krętości dróg, więc trasy będą inne niż te z instancji — szczegóły w „{screen}”.'**
  String regionsNoteGraph(String screen);

  /// No description provided for @regionsNoteMapOnly.
  ///
  /// In pl, this message translates to:
  /// **'Pobrany region daje mapę bez zasięgu. Żeby liczyć trasy, dobierz do niego plik routingu — sama mapa to tło, nie trasy.'**
  String get regionsNoteMapOnly;

  /// No description provided for @regionDataFrom.
  ///
  /// In pl, this message translates to:
  /// **'Dane z {date}'**
  String regionDataFrom(String date);

  /// No description provided for @regionProgress.
  ///
  /// In pl, this message translates to:
  /// **'{received} z {total}'**
  String regionProgress(String received, String total);

  /// No description provided for @regionUseMap.
  ///
  /// In pl, this message translates to:
  /// **'Mapa z tego regionu'**
  String get regionUseMap;

  /// No description provided for @regionRemoveData.
  ///
  /// In pl, this message translates to:
  /// **'Usuń pobrane dane'**
  String get regionRemoveData;

  /// No description provided for @regionCancel.
  ///
  /// In pl, this message translates to:
  /// **'Przerwij'**
  String get regionCancel;

  /// No description provided for @regionDownload.
  ///
  /// In pl, this message translates to:
  /// **'Pobierz'**
  String get regionDownload;

  /// No description provided for @regionKindTiles.
  ///
  /// In pl, this message translates to:
  /// **'mapa'**
  String get regionKindTiles;

  /// No description provided for @regionKindCurvy.
  ///
  /// In pl, this message translates to:
  /// **'krętość'**
  String get regionKindCurvy;

  /// No description provided for @regionKindGraph.
  ///
  /// In pl, this message translates to:
  /// **'routing'**
  String get regionKindGraph;

  /// No description provided for @regionKindCorridors.
  ///
  /// In pl, this message translates to:
  /// **'korytarze'**
  String get regionKindCorridors;

  /// No description provided for @regionKindElevation.
  ///
  /// In pl, this message translates to:
  /// **'wysokości'**
  String get regionKindElevation;

  /// No description provided for @aiPageSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Model układa zamówienie i opis. Trasę liczy silnik, a współrzędne biorą się z bazy instancji.'**
  String get aiPageSubtitle;

  /// No description provided for @aiEnable.
  ///
  /// In pl, this message translates to:
  /// **'Włącz warstwę AI'**
  String get aiEnable;

  /// No description provided for @aiEnableNoEndpoint.
  ///
  /// In pl, this message translates to:
  /// **'Podaj adres endpointu — bez niego nie ma czego włączać.'**
  String get aiEnableNoEndpoint;

  /// No description provided for @aiEnableHint.
  ///
  /// In pl, this message translates to:
  /// **'Wyłączona domyślnie. Nic nie wychodzi z telefonu, dopóki jej nie włączysz.'**
  String get aiEnableHint;

  /// No description provided for @aiWhereTitle.
  ///
  /// In pl, this message translates to:
  /// **'Dokąd wysyłać'**
  String get aiWhereTitle;

  /// No description provided for @aiEndpointLabel.
  ///
  /// In pl, this message translates to:
  /// **'Adres endpointu (zgodny z OpenAI)'**
  String get aiEndpointLabel;

  /// No description provided for @aiEndpointNoProxy.
  ///
  /// In pl, this message translates to:
  /// **'Ta instancja nie wystawia własnego proxy AI.'**
  String get aiEndpointNoProxy;

  /// No description provided for @aiEndpointProxy.
  ///
  /// In pl, this message translates to:
  /// **'Puste = proxy instancji „{name}”.'**
  String aiEndpointProxy(String name);

  /// No description provided for @aiThisInstance.
  ///
  /// In pl, this message translates to:
  /// **'tej instancji'**
  String get aiThisInstance;

  /// No description provided for @aiModel.
  ///
  /// In pl, this message translates to:
  /// **'Model'**
  String get aiModel;

  /// No description provided for @aiModelHint.
  ///
  /// In pl, this message translates to:
  /// **'np. llama3.1 albo gpt-4o-mini'**
  String get aiModelHint;

  /// No description provided for @aiKey.
  ///
  /// In pl, this message translates to:
  /// **'Klucz API (opcjonalny)'**
  String get aiKey;

  /// No description provided for @aiKeyHelper.
  ///
  /// In pl, this message translates to:
  /// **'Własny Ollama w sieci domowej i proxy instancji klucza nie potrzebują.'**
  String get aiKeyHelper;

  /// No description provided for @aiKeyHide.
  ///
  /// In pl, this message translates to:
  /// **'Ukryj klucz'**
  String get aiKeyHide;

  /// No description provided for @aiKeyShow.
  ///
  /// In pl, this message translates to:
  /// **'Pokaż klucz'**
  String get aiKeyShow;

  /// No description provided for @aiSentTitle.
  ///
  /// In pl, this message translates to:
  /// **'Co wychodzi z telefonu'**
  String get aiSentTitle;

  /// No description provided for @aiSentBody.
  ///
  /// In pl, this message translates to:
  /// **'• twoje zdanie („kręta pętla 200 km z Kielc”),\n• liczby policzonej trasy: dystans, czas, krętość, nazwy przystanków.'**
  String get aiSentBody;

  /// No description provided for @aiNotDoneTitle.
  ///
  /// In pl, this message translates to:
  /// **'Czego model nie robi'**
  String get aiNotDoneTitle;

  /// No description provided for @aiNotDoneBody.
  ///
  /// In pl, this message translates to:
  /// **'• nie podaje współrzędnych — biorą się z bazy OpenStreetMap tej instancji,\n• nie opisuje trasy, której nie policzył silnik.'**
  String get aiNotDoneBody;

  /// No description provided for @instanceBadAddress.
  ///
  /// In pl, this message translates to:
  /// **'To nie wygląda na adres instancji.'**
  String get instanceBadAddress;

  /// No description provided for @instanceConnectFailed.
  ///
  /// In pl, this message translates to:
  /// **'Nie udało się połączyć: {error}'**
  String instanceConnectFailed(String error);

  /// No description provided for @instanceTitle.
  ///
  /// In pl, this message translates to:
  /// **'Instancja'**
  String get instanceTitle;

  /// No description provided for @instanceSubtitle.
  ///
  /// In pl, this message translates to:
  /// **'Aplikacja nie ma domyślnego serwera — postaw własny (docker compose) albo wpisz publiczny, któremu ufasz.'**
  String get instanceSubtitle;

  /// No description provided for @instanceRemembered.
  ///
  /// In pl, this message translates to:
  /// **'Adres został zapamiętany — spróbuj połączyć się ponownie.'**
  String get instanceRemembered;

  /// No description provided for @instanceAddress.
  ///
  /// In pl, this message translates to:
  /// **'Adres instancji'**
  String get instanceAddress;

  /// No description provided for @instanceCheck.
  ///
  /// In pl, this message translates to:
  /// **'Sprawdź połączenie'**
  String get instanceCheck;

  /// No description provided for @instanceCheckHint.
  ///
  /// In pl, this message translates to:
  /// **'Sprawdź adres i to, czy instancja odpowiada na /instance.json.'**
  String get instanceCheckHint;

  /// No description provided for @instanceUseCached.
  ///
  /// In pl, this message translates to:
  /// **'Pracuj na zapamiętanej instancji'**
  String get instanceUseCached;

  /// No description provided for @instanceRegion.
  ///
  /// In pl, this message translates to:
  /// **'Region: {region}'**
  String instanceRegion(String region);

  /// No description provided for @instanceDataDate.
  ///
  /// In pl, this message translates to:
  /// **'Dane z dnia: {date}'**
  String instanceDataDate(String date);

  /// No description provided for @instanceNoInfo.
  ///
  /// In pl, this message translates to:
  /// **'brak informacji'**
  String get instanceNoInfo;

  /// No description provided for @instancePrivacy.
  ///
  /// In pl, this message translates to:
  /// **'Deklaracja prywatności: {model}'**
  String instancePrivacy(String model);

  /// No description provided for @instanceUse.
  ///
  /// In pl, this message translates to:
  /// **'Używaj tej instancji'**
  String get instanceUse;

  /// No description provided for @trackSaved.
  ///
  /// In pl, this message translates to:
  /// **'Zapisano przejazd'**
  String get trackSaved;

  /// No description provided for @trackExportGpx.
  ///
  /// In pl, this message translates to:
  /// **'Eksport GPX'**
  String get trackExportGpx;

  /// No description provided for @trackDeleted.
  ///
  /// In pl, this message translates to:
  /// **'Nagranie usunięte.'**
  String get trackDeleted;

  /// No description provided for @trackRename.
  ///
  /// In pl, this message translates to:
  /// **'Zmień nazwę'**
  String get trackRename;

  /// No description provided for @nameLabel.
  ///
  /// In pl, this message translates to:
  /// **'Nazwa'**
  String get nameLabel;

  /// No description provided for @trackDeleteTitle.
  ///
  /// In pl, this message translates to:
  /// **'Usunąć nagranie?'**
  String get trackDeleteTitle;

  /// No description provided for @trackLive.
  ///
  /// In pl, this message translates to:
  /// **'{km} km · {points} pkt'**
  String trackLive(String km, int points);

  /// No description provided for @trackLocalOnly.
  ///
  /// In pl, this message translates to:
  /// **'Tylko na telefonie — nic nie leci na serwer'**
  String get trackLocalOnly;

  /// No description provided for @trackNone.
  ///
  /// In pl, this message translates to:
  /// **'Brak nagrań. Włącz nagrywanie przed wyjazdem.'**
  String get trackNone;

  /// No description provided for @busyRoute.
  ///
  /// In pl, this message translates to:
  /// **'Liczę trasę…'**
  String get busyRoute;

  /// No description provided for @busyLoop.
  ///
  /// In pl, this message translates to:
  /// **'Układam pętlę… {done}/{total}'**
  String busyLoop(int done, int total);

  /// No description provided for @poiCastle.
  ///
  /// In pl, this message translates to:
  /// **'Zamek'**
  String get poiCastle;

  /// No description provided for @poiRuins.
  ///
  /// In pl, this message translates to:
  /// **'Ruiny'**
  String get poiRuins;

  /// No description provided for @poiMonument.
  ///
  /// In pl, this message translates to:
  /// **'Pomnik'**
  String get poiMonument;

  /// No description provided for @poiViewpoint.
  ///
  /// In pl, this message translates to:
  /// **'Punkt widokowy'**
  String get poiViewpoint;

  /// No description provided for @poiAttraction.
  ///
  /// In pl, this message translates to:
  /// **'Atrakcja'**
  String get poiAttraction;

  /// No description provided for @poiMuseum.
  ///
  /// In pl, this message translates to:
  /// **'Muzeum'**
  String get poiMuseum;

  /// No description provided for @poiArt.
  ///
  /// In pl, this message translates to:
  /// **'Sztuka'**
  String get poiArt;

  /// No description provided for @poiPeak.
  ///
  /// In pl, this message translates to:
  /// **'Szczyt'**
  String get poiPeak;

  /// No description provided for @poiWaterfall.
  ///
  /// In pl, this message translates to:
  /// **'Wodospad'**
  String get poiWaterfall;

  /// No description provided for @poiFuel.
  ///
  /// In pl, this message translates to:
  /// **'Stacja paliw'**
  String get poiFuel;

  /// No description provided for @poiCafe.
  ///
  /// In pl, this message translates to:
  /// **'Kawiarnia'**
  String get poiCafe;

  /// No description provided for @poiFood.
  ///
  /// In pl, this message translates to:
  /// **'Jedzenie'**
  String get poiFood;

  /// No description provided for @poiCamping.
  ///
  /// In pl, this message translates to:
  /// **'Kemping'**
  String get poiCamping;

  /// No description provided for @poiLodging.
  ///
  /// In pl, this message translates to:
  /// **'Nocleg'**
  String get poiLodging;

  /// No description provided for @gpxImportTitle.
  ///
  /// In pl, this message translates to:
  /// **'Import pliku GPX'**
  String get gpxImportTitle;

  /// No description provided for @gpxImportPlanHint.
  ///
  /// In pl, this message translates to:
  /// **'Wczytaj waypointy i przelicz trasę na swoim profilu.'**
  String get gpxImportPlanHint;

  /// No description provided for @gpxImportTrack.
  ///
  /// In pl, this message translates to:
  /// **'Ślad jak jest'**
  String get gpxImportTrack;

  /// No description provided for @gpxImportTrackHint.
  ///
  /// In pl, this message translates to:
  /// **'Nawiguj po geometrii z pliku — bez przeliczania silnikiem.'**
  String get gpxImportTrackHint;

  /// No description provided for @librarySaveTitle.
  ///
  /// In pl, this message translates to:
  /// **'Zapisz trasę'**
  String get librarySaveTitle;

  /// No description provided for @librarySaved.
  ///
  /// In pl, this message translates to:
  /// **'Trasa zapisana lokalnie.'**
  String get librarySaved;

  /// No description provided for @libraryImportGpx.
  ///
  /// In pl, this message translates to:
  /// **'Importuj GPX'**
  String get libraryImportGpx;

  /// No description provided for @libraryOpenLink.
  ///
  /// In pl, this message translates to:
  /// **'Otwórz link'**
  String get libraryOpenLink;

  /// No description provided for @librarySaveCurrent.
  ///
  /// In pl, this message translates to:
  /// **'Zapisz bieżącą'**
  String get librarySaveCurrent;

  /// No description provided for @libraryEmpty.
  ///
  /// In pl, this message translates to:
  /// **'Tu pojawią się ostatnie trasy i te, które oznaczysz gwiazdką. Wszystko zostaje na telefonie.'**
  String get libraryEmpty;

  /// No description provided for @libraryStarred.
  ///
  /// In pl, this message translates to:
  /// **'Ulubione'**
  String get libraryStarred;

  /// No description provided for @libraryRecent.
  ///
  /// In pl, this message translates to:
  /// **'Ostatnie'**
  String get libraryRecent;

  /// No description provided for @libraryPoints.
  ///
  /// In pl, this message translates to:
  /// **'{count} pkt'**
  String libraryPoints(int count);

  /// No description provided for @libraryWithGeometry.
  ///
  /// In pl, this message translates to:
  /// **'z geometrią'**
  String get libraryWithGeometry;

  /// No description provided for @libraryUnstar.
  ///
  /// In pl, this message translates to:
  /// **'Usuń z ulubionych'**
  String get libraryUnstar;

  /// No description provided for @libraryStar.
  ///
  /// In pl, this message translates to:
  /// **'Dodaj do ulubionych'**
  String get libraryStar;

  /// No description provided for @poiSheetTitle.
  ///
  /// In pl, this message translates to:
  /// **'Miejsca na mapie'**
  String get poiSheetTitle;

  /// No description provided for @poiSheetHint.
  ///
  /// In pl, this message translates to:
  /// **'Dane z instancji (OpenStreetMap). Bez konta, bez wysyłania Twojej trasy.'**
  String get poiSheetHint;

  /// No description provided for @explorerRidden.
  ///
  /// In pl, this message translates to:
  /// **'Jasne = jechałeś'**
  String get explorerRidden;

  /// No description provided for @explorerNotYet.
  ///
  /// In pl, this message translates to:
  /// **'Ciemne = jeszcze nie'**
  String get explorerNotYet;

  /// No description provided for @explorerZoomHint.
  ///
  /// In pl, this message translates to:
  /// **'Przybliż, by zobaczyć luki'**
  String get explorerZoomHint;

  /// No description provided for @chartElevation.
  ///
  /// In pl, this message translates to:
  /// **'Profil wysokości'**
  String get chartElevation;

  /// No description provided for @chartCurviness.
  ///
  /// In pl, this message translates to:
  /// **'Profil krętości'**
  String get chartCurviness;

  /// No description provided for @curvyHigh.
  ///
  /// In pl, this message translates to:
  /// **'bardzo kręte'**
  String get curvyHigh;

  /// No description provided for @curvyMedium.
  ///
  /// In pl, this message translates to:
  /// **'kręte'**
  String get curvyMedium;

  /// No description provided for @curvyLow.
  ///
  /// In pl, this message translates to:
  /// **'lekko kręte'**
  String get curvyLow;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'pl'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'pl':
      return AppLocalizationsPl();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
