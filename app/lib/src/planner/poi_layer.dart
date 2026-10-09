import 'dart:async';

import 'package:flutter/material.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';
import 'package:moto_core/moto_core.dart';

import '../ui/ui.dart';

/// Warstwa POI na mapie planera. Dane z instancji — ten sam kontrakt co AI,
/// ale bez modelu językowego.
class PoiLayerController extends ChangeNotifier {
  PoiLayerController({
    required this.source,
    this.enabledCategories = const {'paliwo', 'widok', 'kawa', 'jedzenie'},
  });

  final PoiSource source;
  Set<String> enabledCategories;

  List<Poi> _pois = const [];
  List<Poi> get pois => List.unmodifiable(_pois);

  bool _loading = false;
  bool get loading => _loading;

  /// Czy ostatnie wczytanie się nie udało. Sam fakt — zdanie, jeśli
  /// kiedyś będzie potrzebne, składa UI.
  bool _failed = false;
  bool get failed => _failed;

  LatLng? _center;
  Timer? _debounce;
  int _generation = 0;

  static const defaultCategories = {
    'paliwo',
    'widok',
    'kawa',
    'jedzenie',
    'zamek',
    'nocleg',
  };

  void setCategories(Set<String> categories) {
    enabledCategories = Set.of(categories);
    if (_center != null) {
      unawaited(refresh(_center!));
    } else {
      notifyListeners();
    }
  }

  void scheduleRefresh(LatLng center, {double radiusM = 25000}) {
    _center = center;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      unawaited(refresh(center, radiusM: radiusM));
    });
  }

  Future<void> refresh(LatLng center, {double radiusM = 25000}) async {
    if (enabledCategories.isEmpty) {
      _pois = const [];
      _failed = false;
      notifyListeners();
      return;
    }
    final generation = ++_generation;
    _loading = true;
    _failed = false;
    notifyListeners();
    try {
      final found = await source.near(
        center,
        radiusM,
        categories: enabledCategories.toList(),
        limit: 80,
      );
      if (generation != _generation) return;
      _pois = found;
    } on Object catch (_) {
      if (generation != _generation) return;
      _pois = const [];
      _failed = true;
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void clear() {
    _debounce?.cancel();
    _generation++;
    _pois = const [];
    _failed = false;
    _loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

/// Etykiety kategorii POI. Klucze to nazwy z pipeline'u (po polsku, bo tak
/// stoją w danych instancji); nieznana kategoria zostaje kluczem.
String poiCategoryLabel(AppLocalizations l, String category) =>
    switch (category) {
      'zamek' => l.poiCastle,
      'ruiny' => l.poiRuins,
      'pomnik' => l.poiMonument,
      'widok' => l.poiViewpoint,
      'atrakcja' => l.poiAttraction,
      'muzeum' => l.poiMuseum,
      'sztuka' => l.poiArt,
      'szczyt' => l.poiPeak,
      'wodospad' => l.poiWaterfall,
      'paliwo' => l.poiFuel,
      'kawa' => l.poiCafe,
      'jedzenie' => l.poiFood,
      'kemping' => l.poiCamping,
      'nocleg' => l.poiLodging,
      _ => category,
    };

/// Znacznik POI na mapie planera.
class PoiMarker extends StatelessWidget {
  const PoiMarker({
    super.key,
    required this.category,
    required this.label,
    required this.onTap,
    this.closedHint,
  });

  final String category;
  final String label;
  final VoidCallback onTap;
  final String? closedHint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = switch (category) {
      'paliwo' => Icons.local_gas_station,
      'widok' => Icons.landscape,
      'kawa' => Icons.local_cafe,
      'jedzenie' => Icons.restaurant,
      'zamek' => Icons.castle,
      'nocleg' => Icons.hotel,
      _ => Icons.place,
    };
    final tooltip = closedHint == null ? label : '$label\n$closedHint';
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.outline, width: 1.5),
            boxShadow: [
              BoxShadow(blurRadius: 3, color: context.tokens.markerShadow),
            ],
          ),
          child: Icon(icon, size: 16, color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
