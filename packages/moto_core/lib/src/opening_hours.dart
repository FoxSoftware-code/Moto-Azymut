/// Prosty parser `opening_hours` z OSM — wystarczy na sezonowe godziny
/// i typowe „Jun-Aug Mo-Su 09:00-17:00”.
abstract final class OpeningHours {
  /// Czy obiekt jest otwarty w [when] (czas lokalny urządzenia).
  static bool isOpen(String? raw, DateTime when) {
    if (raw == null || raw.trim().isEmpty) return true;
    final rules = _parseRules(raw);
    if (rules.isEmpty) return true;
    return rules.any((r) => r.matches(when));
  }

  static String? closedUntilMessage(String? raw, DateTime when) {
    if (raw == null || raw.trim().isEmpty) return null;
    if (isOpen(raw, when)) return null;
    return 'Zamknięte teraz ($raw)';
  }
}

class _Rule {
  _Rule({
    required this.months,
    required this.weekdays,
    required this.openMin,
    required this.closeMin,
  });

  final Set<int> months;
  final Set<int> weekdays;
  final int openMin;
  final int closeMin;

  bool matches(DateTime when) {
    if (months.isNotEmpty && !months.contains(when.month)) return false;
    if (weekdays.isNotEmpty && !weekdays.contains(when.weekday)) return false;
    final mins = when.hour * 60 + when.minute;
    return mins >= openMin && mins <= closeMin;
  }
}

List<_Rule> _parseRules(String raw) {
  final out = <_Rule>[];
  for (final part in raw.split(';')) {
    final rule = _parsePart(part.trim());
    if (rule != null) out.add(rule);
  }
  return out;
}

_Rule? _parsePart(String part) {
  if (part.isEmpty) return null;
  final off = RegExp(r'off|closed|24/7', caseSensitive: false);
  if (off.hasMatch(part)) {
    if (part.toLowerCase().contains('24/7')) {
      return _Rule(
        months: {},
        weekdays: {},
        openMin: 0,
        closeMin: 24 * 60,
      );
    }
    return null;
  }

  final months = <int>{};
  final monthMatch = RegExp(
    r'((Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)(-(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec))?)',
    caseSensitive: false,
  ).firstMatch(part);
  if (monthMatch != null) {
    months.addAll(_expandMonths(monthMatch.group(1)!));
  }

  final weekdays = <int>{};
  final dayMatch = RegExp(r'(Mo|Tu|We|Th|Fr|Sa|Su)(-(Mo|Tu|We|Th|Fr|Sa|Su))?')
      .firstMatch(part);
  if (dayMatch != null) {
    weekdays.addAll(_expandWeekdays(dayMatch.group(0)!));
  }

  final timeMatch =
      RegExp(r'(\d{1,2}):(\d{2})-(\d{1,2}):(\d{2})').firstMatch(part);
  if (timeMatch == null) {
    if (months.isNotEmpty || weekdays.isNotEmpty) {
      return _Rule(
        months: months,
        weekdays: weekdays,
        openMin: 0,
        closeMin: 24 * 60,
      );
    }
    return null;
  }

  final openMin =
      int.parse(timeMatch.group(1)!) * 60 + int.parse(timeMatch.group(2)!);
  final closeMin =
      int.parse(timeMatch.group(3)!) * 60 + int.parse(timeMatch.group(4)!);
  return _Rule(
    months: months,
    weekdays: weekdays,
    openMin: openMin,
    closeMin: closeMin,
  );
}

const _monthNames = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

Set<int> _expandMonths(String spec) {
  final parts = spec.split('-');
  if (parts.length == 1) {
    return {_monthNames[parts[0].toLowerCase().substring(0, 3)]!};
  }
  final start = _monthNames[parts[0].toLowerCase().substring(0, 3)]!;
  final end = _monthNames[parts[1].toLowerCase().substring(0, 3)]!;
  final out = <int>{};
  var m = start;
  while (true) {
    out.add(m);
    if (m == end) break;
    m = m == 12 ? 1 : m + 1;
  }
  return out;
}

const _dayNames = {
  'mo': DateTime.monday,
  'tu': DateTime.tuesday,
  'we': DateTime.wednesday,
  'th': DateTime.thursday,
  'fr': DateTime.friday,
  'sa': DateTime.saturday,
  'su': DateTime.sunday,
};

Set<int> _expandWeekdays(String spec) {
  final parts = spec.split('-');
  if (parts.length == 1) {
    return {_dayNames[parts[0].toLowerCase()]!};
  }
  final start = _dayNames[parts[0].toLowerCase()]!;
  final end = _dayNames[parts[1].toLowerCase()]!;
  final out = <int>{};
  var d = start;
  while (true) {
    out.add(d);
    if (d == end) break;
    d = d == 7 ? 1 : d + 1;
  }
  return out;
}
