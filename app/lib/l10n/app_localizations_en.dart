// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appConnecting => 'Connecting to the instance…';

  @override
  String get appLoadingProfiles => 'Loading profiles…';

  @override
  String get appearanceTitle => 'Appearance';

  @override
  String get appearanceSubtitle =>
      'App and route line colours. Changes apply immediately.';

  @override
  String get appearancePalette => 'Palette';

  @override
  String get appearancePaletteDescription =>
      'Two of them, because on the map they look different than described.';

  @override
  String get appearanceBrightness => 'Brightness';

  @override
  String get appearanceBrightnessDescription =>
      'The riding screen switches by itself at sunset anyway — this setting applies to planning.';

  @override
  String get appearanceSystem => 'System';

  @override
  String get appearanceLight => 'Light';

  @override
  String get appearanceDark => 'Dark';

  @override
  String get appearanceLanguage => 'Language';

  @override
  String get appearanceLanguageDescription =>
      'Interface and voice prompts. “System” follows the phone\'s language.';

  @override
  String get appearanceOrientation => 'Screen orientation';

  @override
  String get appearanceOrientationDescription =>
      'On a motorcycle navigator or a phone mounted sideways, pick “Landscape” so a bump won\'t rotate the screen mid-ride.';

  @override
  String get appearanceOrientationAuto => 'Auto';

  @override
  String get appearanceOrientationLandscape => 'Landscape';

  @override
  String get appearanceOrientationPortrait => 'Portrait';

  @override
  String get paletteEarth => 'Earth';

  @override
  String get paletteEarthDescription =>
      'Warm brown — the app\'s original look.';

  @override
  String get paletteAzimuth => 'Azimuth';

  @override
  String get paletteAzimuthDescription =>
      'Graphite with amber — stronger contrast against the map.';

  @override
  String sheetNoFuelInRange(int km) {
    return 'No fuel station within your tank range ($km km) — fill up earlier.';
  }

  @override
  String get sheetEmptyTitle => 'Tap the map to add points';

  @override
  String get sheetEmptyMessage =>
      'Or start by searching for a destination, from your position, or with a loop from home.';

  @override
  String get actionSearch => 'Search';

  @override
  String get actionMyLocation => 'My location';

  @override
  String get actionLoop => 'Loop';

  @override
  String get actionClose => 'Close';

  @override
  String get sheetCalculate => 'Calculate route';

  @override
  String get sheetRide => 'Ride';

  @override
  String get sheetShare => 'Share';

  @override
  String get sheetRegions => 'Regions';

  @override
  String sheetBlockedAreas(int count) {
    return 'Avoided stretches: $count. Recalculate the route after each block.';
  }

  @override
  String get sheetClear => 'Clear';

  @override
  String get hintPointOutOfBounds =>
      'Move the point into the area the instance has data for.';

  @override
  String get hintPointNotFound =>
      'Tap closer to a road — nothing rideable here.';

  @override
  String get hintNetwork => 'Check that the instance is reachable.';

  @override
  String get sheetNoRoute => 'No route';

  @override
  String get sheetRecalculate => 'Recalculate';

  @override
  String get statDistance => 'Distance';

  @override
  String get statDuration => 'Riding time';

  @override
  String get statCurves => 'Share of curves';

  @override
  String get statAscent => 'Ascent';

  @override
  String get sheetLoopVariants => 'Loop variants';

  @override
  String get sheetRouteVariants => 'Route variants';

  @override
  String loopVariantRepeats(int km, int percent) {
    return '$km km · $percent% on the same roads';
  }

  @override
  String loopVariantScore(int score) {
    return 'score $score/100';
  }

  @override
  String loopVariantMajorRoads(int percent) {
    return 'main roads $percent%';
  }

  @override
  String loopVariantVia(String names) {
    return 'via $names';
  }

  @override
  String get loopVariantManyRepeats => 'lots of repeated road';

  @override
  String get aiRouteTitle => 'Route planned from a sentence';

  @override
  String aiRouteVia(String stops) {
    return 'Via: $stops';
  }

  @override
  String sourcePhoneWithCorridors(String names) {
    return 'Computed on the phone; curves from the corridor database (via: $names).';
  }

  @override
  String get sourcePhoneWithoutCorridors =>
      'Computed on the phone without the corridor database — the route is straighter than the instance\'s.';

  @override
  String sourceDegradedProfile(String profile) {
    return 'Offline routing does not know gradients — the “$profile” profile was used.';
  }

  @override
  String get profileSheetTitle => 'How curvy should the route be?';

  @override
  String get tuningCurviness => 'Curviness';

  @override
  String get tuningCurvinessHint => 'lower — straighter, higher — more curves';

  @override
  String get tuningDetour => 'Accepted detour';

  @override
  String get tuningDetourHint =>
      'how many extra kilometres a better road may cost';

  @override
  String get fuelRangeTitle => 'Tank range';

  @override
  String get fuelRangeSubtitle =>
      'Warnings about fuel stations along the route';

  @override
  String get aiSettingsTitle => 'Planning by sentence';

  @override
  String get aiSettingsSubtitle => 'Model address and the AI layer switch';

  @override
  String get avoidSheetTitle => 'Which roads to avoid?';

  @override
  String get avoidMotorways => 'Motorways and expressways';

  @override
  String get avoidMainRoads => 'Main roads';

  @override
  String get avoidUnpaved => 'Unpaved surfaces';

  @override
  String get avoidFerries => 'Ferries';

  @override
  String get avoidStrict =>
      'Avoidance is absolute — the engine will take a detour rather than use an avoided stretch.';

  @override
  String get waypointsSheetTitle => 'Route points';

  @override
  String get waypointsEmpty => 'Tap the map to add the first point.';

  @override
  String get waypointsReverse => 'Reverse route';

  @override
  String get waypointsClearAll => 'Clear all';

  @override
  String get waypointRemove => 'Remove point';

  @override
  String get loopSheetTitle => 'Loop — come back where you started';

  @override
  String get loopStart => 'Start';

  @override
  String get loopProfile => 'Route character';

  @override
  String get loopAnchorsTitle => 'Lead through';

  @override
  String get loopAnchorsCorridors => 'Curvy roads';

  @override
  String get loopAnchorsCorridorsHint =>
      'Points land on winding stretches from the curviness map.';

  @override
  String get loopAnchorsCorridorsMissing =>
      'This instance has no curviness database.';

  @override
  String get loopAnchorsPlaces => 'Towns';

  @override
  String get loopAnchorsPlacesHint =>
      'Through towns and villages — places to stop and eat.';

  @override
  String get loopAnchorsPlacesMissing =>
      'This instance does not provide an index of towns.';

  @override
  String get loopAnchorsCircle => 'Plain circle';

  @override
  String get loopAnchorsCircleHint =>
      'Not pulled towards anything. Just the distance and a return to the same place.';

  @override
  String get loopBuild => 'Build loop';

  @override
  String get hazardsSheetTitle => 'Warnings on the route';

  @override
  String hazardFromStart(String km) {
    return '$km km from start';
  }

  @override
  String get hazardShowOnMap => 'Show on map';

  @override
  String get hazardHideOnRoute => 'Hide on this route';

  @override
  String get hazardSectionLength => 'Section length';

  @override
  String get hazardCoordinates => 'Coordinates';

  @override
  String get hazardSource => 'Source';

  @override
  String get hazardSourceGitd => 'GITD register (CANARD), CC0';

  @override
  String get hazardSourceUnknown => 'unknown';

  @override
  String get hazardAddAsWaypoint => 'Add as route point';

  @override
  String get searchNothingFound => 'Nothing found.';

  @override
  String get searchConnectionFailed => 'Could not connect to the instance.';

  @override
  String get searchHint => 'Town, street, place…';

  @override
  String get waypointMove => 'Move';

  @override
  String get waypointDelete => 'Delete';

  @override
  String get waypointChecking => 'Checking…';

  @override
  String waypointNear(String name, String km) {
    return 'near $name ($km km)';
  }

  @override
  String pointRemoved(int number) {
    return 'Removed point $number';
  }

  @override
  String pointMoved(int number) {
    return 'Moved point $number';
  }

  @override
  String get actionUndo => 'Undo';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionSave => 'Save';

  @override
  String get actionOpen => 'Open';

  @override
  String get fuelRangeOff => 'off';

  @override
  String get fuelRangeHint =>
      'Zero turns warnings off. Otherwise we check stations along the route.';

  @override
  String get noPosition => 'No position — check location permission and GPS.';

  @override
  String get loopStartFirstPoint => 'first point';

  @override
  String get loopStartMapCenter => 'map centre';

  @override
  String get loopStartMyLocation => 'Your location';

  @override
  String get aiDialogTitle => 'Plan with a sentence';

  @override
  String get aiDialogHint =>
      'A curvy 200 km loop from Kielce, castles on the way, no expressways';

  @override
  String get aiDialogExplain =>
      'Coordinates come from the places map and the engine computes the route. The model only writes the request and the description.';

  @override
  String get aiDialogPlan => 'Plan';

  @override
  String get shareLinkTitle => 'Route link';

  @override
  String get shareLinkSubtitle =>
      'Points and settings. The recipient computes the route on their side.';

  @override
  String get shareGpxTitle => 'GPX file';

  @override
  String get shareGpxSubtitle =>
      'Ready geometry for another navigation app or a bike computer.';

  @override
  String get openLinkTitle => 'Open a route link';

  @override
  String get openLinkHint => 'Paste the link or the whole message';

  @override
  String get routeLoaded =>
      'Route loaded. Tap “Recalculate” if you want to refresh it.';

  @override
  String get gpxEmpty => 'The GPX file is empty.';

  @override
  String get gpxNotGpx => 'This does not look like a GPX file.';

  @override
  String get gpxNoPoints => 'The file has neither two points nor a track.';

  @override
  String get gpxTooFewPoints => 'Too few points to build a route.';

  @override
  String get gpxLoaded =>
      'GPX loaded. Tap “Recalculate” if it is a plan of points.';

  @override
  String get notRouteLink => 'This is not a route link.';

  @override
  String linkPlanLoaded(String name, int count) {
    return '$name: $count points. Tap “Recalculate”.';
  }

  @override
  String get linkPlanDefaultName => 'Route from link';

  @override
  String get mapCurvyHide => 'Hide curviness map';

  @override
  String get mapCurvyShow => 'Show curviness map';

  @override
  String get mapPoiHide => 'Hide places';

  @override
  String get mapPoiShow => 'Show places';

  @override
  String get mapExplorerHide => 'Hide Explorer';

  @override
  String get mapExplorerShow => 'Show Explorer';

  @override
  String get mapBlockActive => 'Tap the route to avoid it';

  @override
  String get mapBlock => 'Block a stretch of the route';

  @override
  String get mapZoomIn => 'Zoom in';

  @override
  String get mapZoomOut => 'Zoom out';

  @override
  String get mapNorthUp => 'North up';

  @override
  String get mapShowMyLocation => 'Show my location';

  @override
  String recordingChip(String km) {
    return 'Recording… $km km';
  }

  @override
  String movingPoint(int number) {
    return 'Moving point $number';
  }

  @override
  String get movingPointHint => 'Tap the map at the new place.';

  @override
  String get pillAvoid => 'Avoid';

  @override
  String pillAvoidCount(int count) {
    return 'Avoid ($count)';
  }

  @override
  String get pillAi => 'By sentence';

  @override
  String get pillGroup => 'Group';

  @override
  String pillGroupCount(int count) {
    return 'Group ($count)';
  }

  @override
  String get searchPlace => 'Search for a place';

  @override
  String get searchUnavailable => 'This instance has no search';

  @override
  String get offlineChip => 'Offline';

  @override
  String get reconnect => 'Reconnect';

  @override
  String get menuSettings => 'Settings';

  @override
  String get menuEnforcementWarnings => 'Warn about speed enforcement';

  @override
  String get menuLibrary => 'Routes and files';

  @override
  String get menuTracks => 'Recorded rides';

  @override
  String get menuRegions => 'Offline regions';

  @override
  String get menuOfflineRouting => 'Routing without signal';

  @override
  String get menuGroup => 'Group ride';

  @override
  String get menuInstance => 'Change instance';

  @override
  String get waypointPinMoving => 'Tap the map to move this point';

  @override
  String get waypointPinTap => 'Tap to see the point';

  @override
  String get navViewIsometric => 'Isometric view';

  @override
  String get navViewFollow => 'Close follow view';

  @override
  String get navViewNorthUp => 'Top view, north up';

  @override
  String navViewTooltip(String view) {
    return '$view — tap to change';
  }

  @override
  String get navNoLocationAccess => 'No location access.';

  @override
  String get navUnmute => 'Unmute voice';

  @override
  String get navMute => 'Mute';

  @override
  String get navStopRecording => 'Stop recording';

  @override
  String get navRecord => 'Record the ride';

  @override
  String get navRecenter => 'Back to me';

  @override
  String get navRerouting => 'Recalculating route…';

  @override
  String get navWaitingForSignal => 'Waiting for signal…';

  @override
  String get navSkipPoint => 'Skip point';

  @override
  String navThen(String distance) {
    return 'in $distance';
  }

  @override
  String get navEnd => 'End';

  @override
  String get navEta => 'arrival';

  @override
  String get navRemaining => 'remaining';

  @override
  String get navTime => 'time';

  @override
  String get navHoldToEnd => 'Hold to end navigation';

  @override
  String get navFinish => 'Finish';

  @override
  String get scanNoCamera => 'This phone has no camera.';

  @override
  String get scanCameraDenied =>
      'Without camera access the code cannot be scanned. You can paste the invitation link instead.';

  @override
  String scanCameraFailed(String reason) {
    return 'The camera did not start ($reason).';
  }

  @override
  String get scanNotInvite => 'This is not a group invitation.';

  @override
  String get scanTitle => 'Scan an invitation';

  @override
  String get scanAim => 'Aim at the QR code on the other screen.';

  @override
  String get scanPasteInstead => 'Paste a link instead';

  @override
  String get scanPasteInvalid => 'This does not look like a group invitation.';

  @override
  String get scanPasteTitle => 'Paste the invitation';

  @override
  String get scanJoin => 'Join';

  @override
  String get groupLeave => 'Leave the group';

  @override
  String get groupRetrying => 'Still trying to connect.';

  @override
  String get groupConnected => 'Group connected.';

  @override
  String groupInviteValidUntil(String time) {
    return 'Invitation valid until $time.';
  }

  @override
  String get groupBackgroundInfo =>
      'Your position is shared even with the screen off, as long as you are in the group.';

  @override
  String get groupAloneTitle => 'You are alone in the group';

  @override
  String get groupAloneMessage =>
      'Show someone the QR code below or send the link. No account needed.';

  @override
  String get groupColumn => 'Column';

  @override
  String get groupColumnApprox =>
      'Without a computed route the order is approximate — it is distance from me, not place in the column.';

  @override
  String get groupColumnFromFront => 'From the front of the column.';

  @override
  String get groupToLast => 'to the last rider';

  @override
  String get groupLastRider => 'last in the column';

  @override
  String groupLastSeen(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes min ago',
      one: 'a minute ago',
      zero: 'a moment ago',
    );
    return 'last seen $_temp0';
  }

  @override
  String get groupNow => 'now';

  @override
  String groupAgo(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes min ago',
      one: 'a minute ago',
      zero: 'a moment ago',
    );
    return '$_temp0';
  }

  @override
  String get groupEvents => 'What\'s happening';

  @override
  String get groupInvite => 'Invitation';

  @override
  String get groupInviteDescription =>
      'Whoever has this link is in the group — there is no other access control, which is why the invitation expires.';

  @override
  String groupValidUntil(String time) {
    return 'Valid until $time.';
  }

  @override
  String get groupSendLink => 'Send link';

  @override
  String get groupCopyLink => 'Copy link';

  @override
  String get groupLinkCopied => 'Link copied.';

  @override
  String get groupScan => 'Scan someone\'s code';

  @override
  String get groupMe => 'You in the group';

  @override
  String get groupLabel => 'Label';

  @override
  String get groupLabelHelper =>
      'Two characters — that is what fits in the map marker.';

  @override
  String get groupSpoken => 'Speak about what\'s happening';

  @override
  String get groupSpokenSubtitle =>
      'Falling behind and longer stops read aloud, like manoeuvres.';

  @override
  String get decimalSeparator => '.';

  @override
  String get offlineNoEngine =>
      'This app build has no on-phone routing engine. Routes are computed by the instance only.';

  @override
  String get offlineNoGraph =>
      'No downloaded region has a routing file. Get one on the regions screen — the map alone gives a background, not routes.';

  @override
  String offlineReady(String regions) {
    return 'Routes will be computed without signal in these regions: $regions.';
  }

  @override
  String get offlineModeTitle => 'What computes routes';

  @override
  String get offlineModeAuto => 'Instance, phone when there is no signal';

  @override
  String get offlineModeAutoHint =>
      'Recommended. The instance knows road curviness, so it gives better routes; the phone steps in only without a connection.';

  @override
  String get offlineModePrefer => 'Always the phone when it has data';

  @override
  String get offlineModePreferHint =>
      'For riding with mobile data off. Routes will differ from the instance\'s — see below.';

  @override
  String get offlineModeOnline => 'Instance only';

  @override
  String get offlineModeOnlineHint =>
      'Full profile quality even with poor signal. Without a connection the route will not be computed, and the app will say so.';

  @override
  String get offlineDiffTitle => 'How a phone route differs';

  @override
  String get offlineDiffCurves =>
      'The on-phone engine does not know road curviness — it has nothing to reward curves with. Curves come from the corridor database we thread the route through.';

  @override
  String get offlineCorridorsPresent =>
      'The corridor database is on the phone — offline routes will be curvy.';

  @override
  String get offlineCorridorsMissing =>
      'The corridor database is not on the phone. Without it offline routes are noticeably straighter. Add it on the regions screen.';

  @override
  String offlineDiffHills(String hills, String curvy) {
    return 'Without signal the “$hills” profile falls back to “$curvy”: the engine cannot reward climbs and the corridor database knows no elevation. Ascent of a finished route is a separate matter — that we can compute.';
  }

  @override
  String offlineDiffBackroads(String profile) {
    return '“$profile” is coarser: the phone has a single knob for main roads and cannot tell regional roads from local ones.';
  }

  @override
  String get offlineElevationPresent =>
      'Ascent comes from an elevation raster with roughly 280 m cells — coarser than the instance with full data. The number is approximate, not made up.';

  @override
  String get offlineElevationMissing =>
      'A phone route gives no ascent at all: the elevation raster is not on the phone. Add it on the regions screen.';

  @override
  String get offlineDiffLoops =>
      'Loops are still built by the app\'s generator from ordinary routes. The instance\'s built-in generator does not work without signal.';

  @override
  String regionDownloaded(String name) {
    return 'Downloaded $name. The map now works without signal.';
  }

  @override
  String get regionDownloadFailed => 'Could not download the region.';

  @override
  String regionRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String regionRemoveBody(String size) {
    return 'This frees $size. Downloading again needs signal.';
  }

  @override
  String get regionKeep => 'Keep';

  @override
  String get regionsNoneAvailable =>
      'This instance offers no regions to download. The map then works only with signal.';

  @override
  String regionsNoteGraph(String screen) {
    return 'A downloaded region computes routes without signal. The on-phone engine does not know road curviness, so routes will differ from the instance\'s — details in “$screen”.';
  }

  @override
  String get regionsNoteMapOnly =>
      'A downloaded region gives a map without signal. To compute routes, add its routing file — the map alone is a background, not routes.';

  @override
  String regionDataFrom(String date) {
    return 'Data from $date';
  }

  @override
  String regionProgress(String received, String total) {
    return '$received of $total';
  }

  @override
  String get regionUseMap => 'Map from this region';

  @override
  String get regionRemoveData => 'Remove downloaded data';

  @override
  String get regionCancel => 'Stop';

  @override
  String get regionDownload => 'Download';

  @override
  String get regionKindTiles => 'map';

  @override
  String get regionKindCurvy => 'curviness';

  @override
  String get regionKindGraph => 'routing';

  @override
  String get regionKindCorridors => 'corridors';

  @override
  String get regionKindElevation => 'elevation';

  @override
  String get aiPageSubtitle =>
      'The model writes the request and the description. The engine computes the route; coordinates come from the instance database.';

  @override
  String get aiEnable => 'Enable the AI layer';

  @override
  String get aiEnableNoEndpoint =>
      'Enter an endpoint address — without it there is nothing to enable.';

  @override
  String get aiEnableHint =>
      'Off by default. Nothing leaves the phone until you turn it on.';

  @override
  String get aiWhereTitle => 'Where to send';

  @override
  String get aiEndpointLabel => 'Endpoint address (OpenAI-compatible)';

  @override
  String get aiEndpointNoProxy =>
      'This instance does not provide its own AI proxy.';

  @override
  String aiEndpointProxy(String name) {
    return 'Empty = the proxy of instance “$name”.';
  }

  @override
  String get aiThisInstance => 'this instance';

  @override
  String get aiModel => 'Model';

  @override
  String get aiModelHint => 'e.g. llama3.1 or gpt-4o-mini';

  @override
  String get aiKey => 'API key (optional)';

  @override
  String get aiKeyHelper =>
      'Your own Ollama on the home network and the instance proxy need no key.';

  @override
  String get aiKeyHide => 'Hide key';

  @override
  String get aiKeyShow => 'Show key';

  @override
  String get aiSentTitle => 'What leaves the phone';

  @override
  String get aiSentBody =>
      '• your sentence (“a curvy 200 km loop from Kielce”),\n• numbers of the computed route: distance, time, curviness, stop names.';

  @override
  String get aiNotDoneTitle => 'What the model does not do';

  @override
  String get aiNotDoneBody =>
      '• it gives no coordinates — they come from this instance\'s OpenStreetMap database,\n• it does not describe a route the engine did not compute.';

  @override
  String get instanceBadAddress =>
      'This does not look like an instance address.';

  @override
  String instanceConnectFailed(String error) {
    return 'Could not connect: $error';
  }

  @override
  String get instanceTitle => 'Instance';

  @override
  String get instanceSubtitle =>
      'The app has no default server — run your own (docker compose) or enter a public one you trust.';

  @override
  String get instanceRemembered =>
      'The address was saved — try connecting again.';

  @override
  String get instanceAddress => 'Instance address';

  @override
  String get instanceCheck => 'Check connection';

  @override
  String get instanceCheckHint =>
      'Check the address and whether the instance answers on /instance.json.';

  @override
  String get instanceUseCached => 'Work with the saved instance';

  @override
  String instanceRegion(String region) {
    return 'Region: $region';
  }

  @override
  String instanceDataDate(String date) {
    return 'Data from: $date';
  }

  @override
  String get instanceNoInfo => 'no information';

  @override
  String instancePrivacy(String model) {
    return 'Privacy declaration: $model';
  }

  @override
  String get instanceUse => 'Use this instance';

  @override
  String get trackSaved => 'Ride saved';

  @override
  String get trackExportGpx => 'Export GPX';

  @override
  String get trackDeleted => 'Recording deleted.';

  @override
  String get trackRename => 'Rename';

  @override
  String get nameLabel => 'Name';

  @override
  String get trackDeleteTitle => 'Delete recording?';

  @override
  String trackLive(String km, int points) {
    return '$km km · $points points';
  }

  @override
  String get trackLocalOnly => 'Phone only — nothing goes to a server';

  @override
  String get trackNone => 'No recordings. Turn recording on before you ride.';

  @override
  String get busyRoute => 'Calculating route…';

  @override
  String busyLoop(int done, int total) {
    return 'Building loop… $done/$total';
  }

  @override
  String get poiCastle => 'Castle';

  @override
  String get poiRuins => 'Ruins';

  @override
  String get poiMonument => 'Monument';

  @override
  String get poiViewpoint => 'Viewpoint';

  @override
  String get poiAttraction => 'Attraction';

  @override
  String get poiMuseum => 'Museum';

  @override
  String get poiArt => 'Art';

  @override
  String get poiPeak => 'Peak';

  @override
  String get poiWaterfall => 'Waterfall';

  @override
  String get poiFuel => 'Fuel station';

  @override
  String get poiCafe => 'Café';

  @override
  String get poiFood => 'Food';

  @override
  String get poiCamping => 'Campsite';

  @override
  String get poiLodging => 'Lodging';

  @override
  String get gpxImportTitle => 'Import a GPX file';

  @override
  String get gpxImportPlanHint =>
      'Load the waypoints and recalculate the route with your profile.';

  @override
  String get gpxImportTrack => 'Track as is';

  @override
  String get gpxImportTrackHint =>
      'Navigate along the file\'s geometry — no recalculation by the engine.';

  @override
  String get librarySaveTitle => 'Save route';

  @override
  String get librarySaved => 'Route saved locally.';

  @override
  String get libraryImportGpx => 'Import GPX';

  @override
  String get libraryOpenLink => 'Open link';

  @override
  String get librarySaveCurrent => 'Save current';

  @override
  String get libraryEmpty =>
      'Recent routes and the ones you star will appear here. Everything stays on the phone.';

  @override
  String get libraryStarred => 'Starred';

  @override
  String get libraryRecent => 'Recent';

  @override
  String libraryPoints(int count) {
    return '$count points';
  }

  @override
  String get libraryWithGeometry => 'with geometry';

  @override
  String get libraryUnstar => 'Remove from starred';

  @override
  String get libraryStar => 'Add to starred';

  @override
  String get poiSheetTitle => 'Places on the map';

  @override
  String get poiSheetHint =>
      'Data from the instance (OpenStreetMap). No account, your route is not sent.';

  @override
  String get explorerRidden => 'Light = ridden';

  @override
  String get explorerNotYet => 'Dark = not yet';

  @override
  String get explorerZoomHint => 'Zoom in to see the gaps';

  @override
  String get chartElevation => 'Elevation profile';

  @override
  String get chartCurviness => 'Curviness profile';

  @override
  String get curvyHigh => 'very curvy';

  @override
  String get curvyMedium => 'curvy';

  @override
  String get curvyLow => 'slightly curvy';
}
