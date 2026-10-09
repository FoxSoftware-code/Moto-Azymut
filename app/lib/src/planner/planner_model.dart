import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moto_core/moto_core.dart';

import '../data/instance_compatibility.dart';
import '../text/phrases.dart';
import '../text/pl_phrases.dart';

/// Stan planera. Trzyma punkty, profil, suwaki i ostatnio policzoną trasę.
///
/// Nie zna Fluttera poza [ChangeNotifier], nie zna HTTP i nie zna mapy —
/// dzięki temu daje się testować bez emulatora.
class PlannerModel extends ChangeNotifier {
  PlannerModel({
    required this.routing,
    required List<RouteProfile> profiles,
    String profileId = 'curvy',
    ProfileTuning tuning = ProfileTuning.neutral,
    LoopPlanner? loopPlanner,
    this.corridors,
    this.places,
    this.tripPlanner,
    this.aiBlockReason,
  })  : _loopPlanner = loopPlanner,
        _profiles = profiles,
        _tuning = tuning,
        _profile = profiles.firstWhere(
          (p) => p.id == profileId,
          orElse: () => profiles.first,
        );

  final RoutingProvider routing;

  /// Baza krętych korytarzy. `null`, gdy instancja jej nie wystawia —
  /// planer pętli działa wtedy dalej, tylko snapuje do surowych punktów
  /// okręgu (i mówi o tym w [loopWarning]).
  final CorridorSource? corridors;

  /// Indeks miejscowości do pętli „przez miejscowości”. `null`, gdy
  /// instancja nie wystawia `/geocode/near` — tryb jest wtedy w arkuszu
  /// wyszarzony, a nie ukryty.
  final PlaceSource? places;

  /// Ostatnio wybrany sposób obsadzania okręgu. Pamiętany, bo kto raz
  /// wybrał pętlę przez miejscowości, ten zwykle chce jej znowu.
  LoopAnchors loopAnchors = LoopAnchors.corridors;

  /// Planowanie zdaniem. `null`, gdy warstwa AI jest wyłączona albo
  /// instancja nie ma czym jej obsłużyć — wtedy wejścia do niej po prostu
  /// nie ma w UI, zamiast pokazywać martwy przycisk.
  final TripPlanner? tripPlanner;

  /// Dlaczego „Zdaniem” nie działa mimo że instancja odpowiada — np. starsza
  /// wersja API. `null`, gdy brak planera z innego powodu albo działa.
  final ApiCompatibility? aiBlockReason;

  bool get canPlanWithAi => tripPlanner != null;

  final LoopPlanner? _loopPlanner;

  /// Własny generator pętli z rdzenia. Wbudowany `algorithm=round_trip`
  /// GraphHoppera jest fallbackiem, nie pierwszym wyborem — losuje punkty
  /// na okręgu, nie oglądając się na to, czy prowadzi tamtędy cokolwiek
  /// ciekawego (ARCHITECTURE.md → „Trasa pętlowa").
  ///
  /// Kandydatów jest mniej niż domyślne 16: każdy to osobne zapytanie do
  /// silnika, a to ma działać na telefonie w terenie, nie na serwerze.
  late final LoopPlanner _loops = _loopPlanner ??
      LoopPlanner(
        routing: routing,
        corridors: corridors,
        places: places,
        candidateCount: 8,
      );

  final List<RouteProfile> _profiles;

  List<RouteProfile> get profiles => List.unmodifiable(_profiles);

  final List<Waypoint> _waypoints = [];
  List<Waypoint> get waypoints => List.unmodifiable(_waypoints);

  RouteProfile _profile;
  RouteProfile get profile => _profile;

  ProfileTuning _tuning;
  ProfileTuning get tuning => _tuning;

  Avoidances _avoid = const Avoidances();
  Avoidances get avoid => _avoid;

  /// Profil realnie wysyłany do silnika: plik z `profiles/` plus zakazy
  /// z panelu „Unikaj”. Sam [profile] zostaje nietknięty, żeby przełączenie
  /// zakazu nie kasowało tego, co użytkownik wybrał jako charakter trasy.
  RouteProfile get effectiveProfile => _avoid.applyTo(_profile);

  Route? _route;
  Route? get route => _route;

  /// Strefy zakazu wokół odcinków trasy — tylko silnik online.
  final List<BlockedArea> _blockedAreas = [];
  List<BlockedArea> get blockedAreas => List.unmodifiable(_blockedAreas);

  /// Warianty A→B z ostatniego liczenia alternatyw.
  List<Route> _alternatives = const [];
  List<Route> get alternatives => List.unmodifiable(_alternatives);

  int _alternativeIndex = 0;
  int get alternativeIndex => _alternativeIndex;

  bool get hasAlternatives => _alternatives.length > 1;

  /// Czy ostatni wynik to pętla z generatora. UI mówi o niej inaczej
  /// („Pętla 100 km”), a nie udaje, że użytkownik sam wyklikał punkty.
  bool _loop = false;
  bool get isLoop => _loop;

  /// Warianty pętli z ostatniego generowania, od najlepszego. Użytkownik
  /// wybiera między nimi bez liczenia od nowa — to samo kilkanaście
  /// zapytań do silnika, więc marnowanie ich byłoby grzechem.
  List<LoopCandidate> _loopVariants = const [];
  List<LoopCandidate> get loopVariants => List.unmodifiable(_loopVariants);

  int _loopVariant = 0;
  int get loopVariant => _loopVariant;

  /// Postęp generowania pętli: (policzone, wszystkie). `null`, gdy nic
  /// się nie liczy. Kilkanaście zapytań to kilkanaście sekund — bez tego
  /// ekran wygląda na zawieszony.
  (int, int)? _loopProgress;
  (int, int)? get loopProgress => _loopProgress;

  /// Ostrzeżenie o gorszej jakości pętli. Bez bazy korytarzy punkty
  /// lądują tam, gdzie wypadnie okrąg, a nie na krętej drodze.
  String Function(Phrases)? _loopWarning;
  String? get loopWarning => _loopWarning?.call(phrases);

  /// Co warstwa AI zrobiła inaczej, niż brzmiało zdanie. Pokazywane wprost:
  /// „prosiłeś o wodospady, w tej okolicy nie ma ani jednego” jest
  /// informacją, a cicha podmiana na coś innego — nie.
  List<TripNote> _aiNotes = const [];
  List<String> get aiNotes =>
      List.unmodifiable([for (final n in _aiNotes) phrases.messages.tripNote(n)]);

  /// Przystanki z ostatniego planowania zdaniem — z nazwami z OSM.
  List<Poi> _aiStops = const [];
  List<Poi> get aiStops => List.unmodifiable(_aiStops);

  bool _busy = false;
  bool get busy => _busy;

  /// Komunikaty trzymane jako przepis na zdanie, nie gotowe zdanie:
  /// przełączenie języka ma przełożyć także to, co już wisi na ekranie.
  /// Model dalej nie zna Fluttera — [phrases] ustawia aplikacja.
  Phrases phrases = plPhrases;

  String Function(Phrases)? _error;
  String? get error => _error?.call(phrases);

  /// Rodzaj bledu, nie tylko jego tresc. UI moze dzieki temu potraktowac
  /// „punkt poza regionem" inaczej niz zerwana siec.
  RoutingErrorKind? _errorKind;
  RoutingErrorKind? get errorKind => _errorKind;

  /// Rośnie przy każdej zmianie wejścia. Odpowiedź na nieaktualne żądanie
  /// jest odrzucana — bez tego szybkie przesuwanie punktu potrafi wrócić
  /// starszą trasą i „cofnąć” to, co użytkownik właśnie zrobił.
  int _generation = 0;

  bool get canRoute => _waypoints.length >= 2;

  void addWaypoint(LatLng position, {String? name}) {
    if (_waypoints.length >= 2) {
      // Nowy punkt trafia przed metę, a nie na koniec — kolejność
      // klikania na mapie ma odpowiadać kolejności jazdy.
      final finish = _waypoints.removeLast();
      _waypoints
        ..add(Waypoint(position, name: name, kind: WaypointKind.via))
        ..add(finish);
    } else {
      final kind = _waypoints.isEmpty ? WaypointKind.start : WaypointKind.finish;
      _waypoints.add(Waypoint(position, name: name, kind: kind));
    }
    _invalidate();
    if (name == null) unawaited(_resolveWaypointNames());
  }

  void moveWaypoint(int index, LatLng position) {
    if (index < 0 || index >= _waypoints.length) return;
    _waypoints[index] = _waypoints[index].copyWith(position: position);
    _invalidate();
    unawaited(_resolveWaypointNames());
  }

  /// Wstawia punkt w konkretne miejsce. Potrzebne do cofniecia skasowania:
  /// bez tego „Cofnij" dokladalby punkt na koncu i zmienial kolejnosc trasy.
  void insertWaypoint(int index, LatLng position, {String? name}) {
    final at = index.clamp(0, _waypoints.length);
    _waypoints.insert(at, Waypoint(position, name: name, kind: WaypointKind.via));
    _renumber();
    _invalidate();
  }

  void removeWaypoint(int index) {
    if (index < 0 || index >= _waypoints.length) return;
    _waypoints.removeAt(index);
    _renumber();
    _invalidate();
  }

  void reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _waypoints.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, _waypoints.length - 1);
    final w = _waypoints.removeAt(oldIndex);
    _waypoints.insert(target, w);
    _renumber();
    _invalidate();
  }

  void clear() {
    _waypoints.clear();
    _clearLoop();
    _route = null;
    _error = null;
    _generation++;
    notifyListeners();
  }

  void selectProfile(String id) {
    final next = _profiles.firstWhere((p) => p.id == id, orElse: () => _profile);
    if (next.id == _profile.id) return;
    _profile = next;
    _invalidate();
  }

  void setTuning(ProfileTuning tuning) {
    _tuning = tuning;
    _invalidate();
  }

  void setAvoid(Avoidances avoid) {
    if (avoid == _avoid) return;
    _avoid = avoid;
    _invalidate();
  }

  void _renumber() {
    for (var i = 0; i < _waypoints.length; i++) {
      final kind = i == 0
          ? WaypointKind.start
          : (i == _waypoints.length - 1 ? WaypointKind.finish : WaypointKind.via);
      _waypoints[i] = _waypoints[i].copyWith(kind: kind);
    }
  }

  void _clearAi() {
    _aiNotes = const [];
    _aiStops = const [];
  }

  void _clearLoop() {
    _loop = false;
    _loopVariants = const [];
    _loopVariant = 0;
    _loopWarning = null;
  }

  void _invalidate() {
    _generation++;
    _clearLoop();
    _clearAi();
    _alternatives = const [];
    _alternativeIndex = 0;
    _route = null;
    _error = null;
    _errorKind = null;
    notifyListeners();
  }

  /// Blokuje odcinek trasy w pobliżu [tap] — wymusza objazd przy przeliczeniu.
  void blockSegmentNear(LatLng tap) {
    final pts = _route?.points;
    if (pts == null || pts.length < 2) return;
    final hit = nearestSegment(tap, pts);
    if (hit.distanceM > 150) return;
    final i = hit.segmentIndex;
    _blockedAreas.add(
      BlockedArea.fromSegment(pts[i], pts[i + 1]),
    );
    _invalidate();
  }

  void clearBlockedAreas() {
    if (_blockedAreas.isEmpty) return;
    _blockedAreas.clear();
    _invalidate();
  }

  void selectAlternative(int index) {
    if (index < 0 || index >= _alternatives.length) return;
    if (index == _alternativeIndex && _route != null) return;
    _alternativeIndex = index;
    _route = _alternatives[index];
    notifyListeners();
  }

  /// Warianty A→B z tego samego zestawu punktów.
  Future<bool> calculateAlternatives() async {
    if (!canRoute || _busy) return false;
    final generation = ++_generation;
    _busy = true;
    _error = null;
    _errorKind = null;
    notifyListeners();
    try {
      final variants = await routing.alternatives(
        List.of(_waypoints),
        effectiveProfile,
        tuning: _tuning,
        blockedAreas: _blockedAreas,
      );
      if (generation != _generation) return false;
      if (variants.isEmpty) return false;
      _alternatives = variants;
      _alternativeIndex = 0;
      _route = variants.first;
      _clearLoop();
      return true;
    } on RoutingException catch (e) {
      if (generation != _generation) return false;
      _error = (p) => p.messages.routing(e.reason);
      _errorKind = e.kind;
      return false;
    } finally {
      if (generation == _generation) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  /// Liczy trasę. Zwraca `false`, gdy się nie udało — komunikat siedzi
  /// w [error] i jest gotowy do pokazania użytkownikowi.
  Future<bool> calculate() async {
    if (!canRoute || _busy) return false;
    final generation = ++_generation;
    _busy = true;
    _error = null;
    _errorKind = null;
    notifyListeners();
    try {
      final result = await routing.route(
        List.of(_waypoints),
        effectiveProfile,
        tuning: _tuning,
        blockedAreas: _blockedAreas,
      );
      if (generation != _generation) return false; // wynik już nieaktualny
      _route = result;
      _alternatives = const [];
      _alternativeIndex = 0;
      return true;
    } on RoutingException catch (e) {
      if (generation != _generation) return false;
      _error = (p) => p.messages.routing(e.reason);
      _errorKind = e.kind;
      return false;
    } finally {
      if (generation == _generation) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  /// Planowanie zdaniem („kręta pętla 200 km z Kielc, zamki po drodze").
  ///
  /// Model językowy zamienia zdanie na pola i opisuje **policzoną** trasę.
  /// Współrzędne pochodzą z bazy POI instancji, kolejność z geometrii,
  /// geometria z silnika (ARCHITECTURE.md → „Warstwa AI").
  ///
  /// [near] to punkt odniesienia: pozycja z odbiornika albo środek mapy.
  Future<bool> planFromPrompt(String prompt, {required LatLng near}) async {
    final planner = tripPlanner;
    if (planner == null || _busy) return false;
    final generation = ++_generation;
    _busy = true;
    _error = null;
    _errorKind = null;
    _clearLoop();
    _clearAi();
    notifyListeners();
    try {
      final plan = await planner.plan(
        prompt,
        near: near,
        tuning: _tuning,
        fallbackProfileId: _profile.id,
      );
      if (generation != _generation) return false;
      final id = plan.route.profileId;
      if (id != null) {
        final known = _profiles.where((p) => p.id == id);
        if (known.isNotEmpty) _profile = known.first;
      }
      _avoid = Avoidances.fromTokens(plan.intent.avoid);
      _waypoints
        ..clear()
        ..addAll(plan.waypoints);
      _route = plan.route;
      _aiStops = plan.stops;
      _aiNotes = List.of(plan.notes);
      // Pętlę z warstwy AI meldujemy jako pętlę: karta ma mówić „Pętla",
      // a nie udawać, że użytkownik wyklikał te punkty sam.
      _loop = plan.intent.roundTrip;
      return true;
    } on AiException catch (e) {
      if (generation != _generation) return false;
      _error = (p) => p.messages.ai(e.reason);
      _errorKind = null;
      return false;
    } on RoutingException catch (e) {
      if (generation != _generation) return false;
      _error = (p) => p.messages.routing(e.reason);
      _errorKind = e.kind;
      return false;
    } finally {
      if (generation == _generation) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  /// Pętla wracająca do punktu startu — odpowiednik „trasy okrężnej”
  /// z aplikacji zamkniętych.
  ///
  /// Liczy ją [LoopPlanner] z rdzenia: kilka wariantów okręgu, snap do
  /// krętych korytarzy (o ile instancja je wystawia), routing i ocena.
  /// Wynikiem są trzy warianty — pierwszy wchodzi na mapę, reszta czeka
  /// w [loopVariants]. Punkty kotwiczące zostają w [waypoints], więc
  /// pętlę da się potem przesunąć palcem i przeliczyć jak każdą inną.
  ///
  /// Wbudowany `algorithm=round_trip` GraphHoppera zostaje **fallbackiem**:
  /// wchodzi dopiero wtedy, gdy własny generator nie ułoży niczego.
  /// Co jest nie tak z tą pętlą — jednym zdaniem, albo `null`.
  ///
  /// Kolejność jest celowa: powtórki dotyczą **wyniku**, a brak bazy tylko
  /// sposobu jego liczenia. Kierowcy, który dostał trasę w połowie
  /// przejechaną dwa razy, nie interesuje, której bazy zabrakło.
  String Function(Phrases)? _ostrzezenieDoPetli(
      List<LoopCandidate> variants, LoopAnchors anchors) {
    if (variants.any((v) => v.overRepeatLimit)) {
      final najlepsza = variants
          .map((v) => v.score.repeatShare)
          .reduce((a, b) => a < b ? a : b);
      return (p) => p.messages.loopRepeats(najlepsza);
    }
    if (anchors == LoopAnchors.corridors && corridors == null) {
      return (p) => p.messages.loopWithoutCorridors;
    }
    if (anchors == LoopAnchors.places && places == null) {
      return (p) => p.messages.loopWithoutPlaces;
    }
    return null;
  }

  Future<bool> planLoopByDuration({
    required LatLng start,
    required int durationS,
    LoopAnchors anchors = LoopAnchors.corridors,
    int? seed,
  }) async {
    if (_busy) return false;
    final generation = ++_generation;
    _busy = true;
    _error = null;
    _errorKind = null;
    _clearLoop();
    notifyListeners();
    try {
      loopAnchors = anchors;
      final variants = await _loops.planByDuration(
        start: start,
        durationS: durationS,
        profile: effectiveProfile,
        tuning: _tuning,
        anchors: anchors,
        seed: seed,
        onProgress: (done, total) {
          if (generation != _generation) return;
          _loopProgress = (done, total);
          notifyListeners();
        },
      );
      if (generation != _generation) return false;
      _loopVariants = variants;
      _loopWarning = _ostrzezenieDoPetli(variants, anchors);
      _applyVariant(0);
      return true;
    } on RoutingException catch (e) {
      if (generation != _generation) return false;
      _error = (p) => p.messages.routing(e.reason);
      _errorKind = e.kind;
      return false;
    } finally {
      if (generation == _generation) {
        _busy = false;
        _loopProgress = null;
        notifyListeners();
      }
    }
  }

  Future<bool> planLoop({
    required LatLng start,
    required int distanceM,
    LoopAnchors anchors = LoopAnchors.corridors,
    int? seed,
  }) async {
    if (_busy) return false;
    final generation = ++_generation;
    _busy = true;
    _error = null;
    _errorKind = null;
    _clearLoop();
    notifyListeners();
    try {
      loopAnchors = anchors;
      final variants = await _loops.plan(
        start: start,
        distanceM: distanceM,
        profile: effectiveProfile,
        tuning: _tuning,
        anchors: anchors,
        seed: seed,
        onProgress: (done, total) {
          if (generation != _generation) return;
          _loopProgress = (done, total);
          notifyListeners();
        },
      );
      if (generation != _generation) return false;
      _loopVariants = variants;
      _loopWarning = _ostrzezenieDoPetli(variants, anchors);
      _applyVariant(0);
      return true;
    } on RoutingException catch (e) {
      if (generation != _generation) return false;
      // Fallback: silnikowy round_trip. Ma sens tylko wtedy, gdy problemem
      // był układ dróg, a nie zerwana sieć albo punkt poza regionem —
      // te same warunki wywrócą każde kolejne zapytanie.
      if (e.kind == RoutingErrorKind.noConnection && routing.supportsRoundTrip) {
        final ok = await _fallbackLoop(
          generation: generation,
          start: start,
          distanceM: distanceM,
          seed: seed,
        );
        if (ok) return true;
      }
      _error = (p) => p.messages.routing(e.reason);
      _errorKind = e.kind;
      return false;
    } finally {
      if (generation == _generation) {
        _busy = false;
        _loopProgress = null;
        notifyListeners();
      }
    }
  }

  /// Wbudowany `algorithm=round_trip`. Gorszy — losuje punkty na okręgu,
  /// nie oglądając się na krętość — ale lepszy niż komunikat o porażce.
  Future<bool> _fallbackLoop({
    required int generation,
    required LatLng start,
    required int distanceM,
    int? seed,
  }) async {
    try {
      final variants = await routing.roundTrip(
        start,
        distanceM,
        effectiveProfile,
        tuning: _tuning,
        seed: seed,
      );
      if (generation != _generation || variants.isEmpty) return false;
      final route = variants.first;
      _route = route;
      _waypoints
        ..clear()
        ..addAll(_anchorsOf(route));
      _loop = true;
      _loopVariants = const [];
      _loopWarning = (p) => p.messages.loopFromEngine;
      return true;
    } on RoutingException catch (_) {
      return false;
    }
  }

  /// Przełączenie na inny wariant pętli. Bez liczenia od nowa — warianty
  /// są już policzone, a użytkownik ma je porównywać, a nie czekać.
  void selectLoopVariant(int index) {
    if (index < 0 || index >= _loopVariants.length) return;
    if (index == _loopVariant && _route != null) return;
    _applyVariant(index);
    notifyListeners();
  }

  void _applyVariant(int index) {
    final candidate = _loopVariants[index];
    _loopVariant = index;
    _route = candidate.route;
    _waypoints
      ..clear()
      ..addAll([
        Waypoint(candidate.route.points.first, kind: WaypointKind.start),
        for (final p in candidate.anchors) Waypoint(p),
        Waypoint(candidate.route.points.last, kind: WaypointKind.finish),
      ]);
    _loop = true;
    unawaited(_resolveWaypointNames());
  }

  /// Uzupełnia brakujące nazwy punktów z lokalnego indeksu miejscowości.
  Future<void> _resolveWaypointNames() async {
    final src = places;
    if (src == null) return;
    var changed = false;
    for (var i = 0; i < _waypoints.length; i++) {
      final w = _waypoints[i];
      if (w.name != null && w.name!.trim().isNotEmpty) continue;
      try {
        final near =
            await src.near(w.position, 15000, limit: 1, maxRank: 4);
        if (near.isEmpty) continue;
        final hit = near.first;
        _waypoints[i] = w.copyWith(
          name: isAtPlace(w.position, hit)
              ? hit.name
              : phrases.messages.nearPlace(hit.name),
        );
        changed = true;
      } on Object catch (_) {
        // Brak nazwy zostaje — chip pokaże rolę punktu.
      }
    }
    if (changed) notifyListeners();
  }

  /// Plan gotowy do podania dalej. Idzie w nim **plan, nie geometria** —
  /// odbiorca przelicza trasę na swojej instancji (patrz [SharedPlan]).
  SharedPlan? toSharedPlan({String? name}) {
    if (_waypoints.length < 2) return null;
    return SharedPlan(
      waypoints: [for (final w in _waypoints) w.position],
      profileId: _profile.id,
      tuning: _tuning,
      avoid: _avoid.toTokens(),
      name: name,
      loopDistanceM: _loop ? _route?.distanceM.round() : null,
    );
  }

  /// Odwraca kolejność punktów — powrót tą samą drogą albo odwrotnie.
  void reverseWaypoints() {
    if (_waypoints.length < 2) return;
    _waypoints.setAll(0, _waypoints.reversed.toList());
    _renumber();
    _invalidate();
  }

  /// Wczytuje zapis lokalny. Geometria, jeśli jest, wchodzi od razu.
  void applySavedRoute(SavedRoute saved) {
    _generation++;
    _clearLoop();
    _clearAi();
    _error = null;
    _errorKind = null;
    _waypoints
      ..clear()
      ..addAll(saved.toWaypoints());
    final id = saved.profileId;
    if (id != null) {
      final known = _profiles.where((p) => p.id == id);
      if (known.isNotEmpty) _profile = known.first;
    }
    _tuning = saved.tuning;
    _avoid = Avoidances.fromTokens(saved.avoid);
    _route = saved.toRoute();
    _loop = saved.isLoop;
    notifyListeners();
    unawaited(_resolveWaypointNames());
  }

  /// Import GPX jako plan — punkty na mapę, trasę liczy użytkownik.
  void applyGpxPlan(GpxDocument doc, {GpxImporter importer = const GpxImporter()}) {
    _generation++;
    _clearLoop();
    _clearAi();
    _error = null;
    _errorKind = null;
    _route = null;
    _waypoints
      ..clear()
      ..addAll(importer.toPlannerWaypoints(doc));
    notifyListeners();
    unawaited(_resolveWaypointNames());
  }

  /// Import GPX jako gotowa geometria — nawigacja po śladzie.
  void applyGpxTrack(GpxDocument doc, {GpxImporter importer = const GpxImporter()}) {
    _generation++;
    _clearLoop();
    _clearAi();
    _error = null;
    _errorKind = null;
    _route = importer.toTrackRoute(doc);
    _waypoints
      ..clear()
      ..addAll(importer.toPlannerWaypoints(doc, maxPoints: 8));
    notifyListeners();
    unawaited(_resolveWaypointNames());
  }

  /// Zapis do lokalnej biblioteki.
  SavedRoute? toSavedRoute({required String id, String? name, bool starred = false}) {
    if (_waypoints.length < 2) return null;
    return SavedRoute(
      id: id,
      name: name ?? _defaultSavedName(),
      savedAt: DateTime.now().toUtc(),
      starred: starred,
      waypoints: [
        for (final w in _waypoints)
          SavedWaypoint(
            position: w.position,
            name: w.name,
            kind: w.kind,
          ),
      ],
      profileId: _profile.id,
      tuning: _tuning,
      avoid: _avoid.toTokens(),
      loopDistanceM: _loop ? _route?.distanceM.round() : null,
      routePoints: _route == null ? const [] : List.of(_route!.points),
    );
  }

  String _defaultSavedName() {
    return phrases.messages.routeName(
      start: _waypoints.first.name,
      finish: _waypoints.last.name,
      km: _route == null ? null : (_route!.distanceM / 1000).round(),
      points: _waypoints.length,
    );
  }

  /// Wczytuje plan z linku. Trasy **nie liczy** — o tym decyduje ekran,
  /// bo to zapytanie do sieci, a link potrafi przyjść w tunelu.
  ///
  /// Profil z linku bierzemy tylko wtedy, gdy ta instancja go zna: nadawca
  /// mógł jechać na profilu, którego tu nie ma, a cicha podmiana na cudzy
  /// „gravel” wysłałaby kogoś w pole.
  void applySharedPlan(SharedPlan plan) {
    _generation++;
    _clearLoop();
    _route = null;
    _error = null;
    _errorKind = null;
    _waypoints
      ..clear()
      ..addAll(plan.toWaypoints());
    final id = plan.profileId;
    if (id != null) {
      final known = _profiles.where((p) => p.id == id);
      if (known.isNotEmpty) _profile = known.first;
    }
    _tuning = plan.tuning;
    _avoid = Avoidances.fromTokens(plan.avoid);
    notifyListeners();
    unawaited(_resolveWaypointNames());
  }

  /// Kotwice pętli: start, trzy punkty rozłożone po długości geometrii
  /// i meta. Bez nich lista punktów byłaby pusta, a każde „przelicz”
  /// zamieniałoby pętlę w trasę o zerowej długości.
  List<Waypoint> _anchorsOf(Route route) {
    final points = route.points;
    if (points.length < 4) {
      return [
        Waypoint(points.first, kind: WaypointKind.start),
        Waypoint(points.last, kind: WaypointKind.finish),
      ];
    }
    return [
      Waypoint(points.first, kind: WaypointKind.start),
      for (final f in const [0.25, 0.5, 0.75])
        Waypoint(points[(points.length * f).round()]),
      Waypoint(points.last, kind: WaypointKind.finish),
    ];
  }
}

/// Zakazy nakładane na profil — odpowiednik panelu „Unikaj”.
///
/// Nie są osobnym profilem, tylko dopiskiem do custom modelu: charakter
/// trasy wybiera się raz, a zakazy przełącza się w trakcie planowania.
class Avoidances {
  const Avoidances({
    this.motorways = false,
    this.mainRoads = false,
    this.unpaved = false,
    this.ferries = false,
  });

  final bool motorways;
  final bool mainRoads;
  final bool unpaved;
  final bool ferries;

  bool get isEmpty => !motorways && !mainRoads && !unpaved && !ferries;

  bool get isNotEmpty => !isEmpty;

  int get count =>
      (motorways ? 1 : 0) +
      (mainRoads ? 1 : 0) +
      (unpaved ? 1 : 0) +
      (ferries ? 1 : 0);

  /// Tokeny do linku. Nazwy są częścią formatu — zmiana zepsuje linki,
  /// które ktoś już komuś wysłał.
  List<String> toTokens() => [
        if (motorways) 'motorways',
        if (mainRoads) 'main_roads',
        if (unpaved) 'unpaved',
        if (ferries) 'ferries',
      ];

  /// Nieznane tokeny są **ignorowane po cichu**: link z nowszej aplikacji
  /// ma otworzyć trasę, a nie odbić się o zakaz, którego ta wersja nie zna.
  static Avoidances fromTokens(Iterable<String> tokens) {
    final set = tokens.toSet();
    return Avoidances(
      motorways: set.contains('motorways'),
      mainRoads: set.contains('main_roads'),
      unpaved: set.contains('unpaved'),
      ferries: set.contains('ferries'),
    );
  }

  Avoidances copyWith({
    bool? motorways,
    bool? mainRoads,
    bool? unpaved,
    bool? ferries,
  }) =>
      Avoidances(
        motorways: motorways ?? this.motorways,
        mainRoads: mainRoads ?? this.mainRoads,
        unpaved: unpaved ?? this.unpaved,
        ferries: ferries ?? this.ferries,
      );

  /// Reguły dokładamy na **koniec** listy `priority`. GraphHopper mnoży
  /// wszystkie pasujące `if`, więc mnożnik 0 wygrywa z każdą wcześniejszą
  /// premią — zakaz zostaje zakazem niezależnie od profilu.
  RouteProfile applyTo(RouteProfile profile) {
    if (isEmpty) return profile;
    final base = Map<String, Object?>.of(profile.baseModel);
    final priority = <Object?>[
      ...?(base['priority'] as List?),
      if (motorways)
        {'if': 'road_class == MOTORWAY || road_class == TRUNK', 'multiply_by': '0'},
      if (mainRoads)
        {'if': 'road_class == PRIMARY || road_class == SECONDARY', 'multiply_by': '0.05'},
      if (unpaved) {'if': 'surface == UNPAVED || surface == DIRT', 'multiply_by': '0'},
      if (ferries) {'if': 'road_environment == FERRY', 'multiply_by': '0'},
    ];
    base['priority'] = priority;
    return RouteProfile(
      id: profile.id,
      label: profile.label,
      baseModel: base,
      needsWarning: profile.needsWarning,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Avoidances &&
      other.motorways == motorways &&
      other.mainRoads == mainRoads &&
      other.unpaved == unpaved &&
      other.ferries == ferries;

  @override
  int get hashCode => Object.hash(motorways, mainRoads, unpaved, ferries);
}
