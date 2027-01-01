/// Supplies the current time. Injected so tests can control the calendar.
typedef Clock = DateTime Function();

final _datePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// The local calendar day of [time] as `YYYY-MM-DD`.
String dateKey(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-'
    '${time.month.toString().padLeft(2, '0')}-'
    '${time.day.toString().padLeft(2, '0')}';

/// Parses a strict `YYYY-MM-DD` key, or returns null for anything that is not
/// a real calendar day (for example `2026-02-30`).
DateTime? tryParseDateKey(String value) {
  final match = _datePattern.firstMatch(value.trim());
  if (match == null) return null;
  final date = DateTime(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
  return dateKey(date) == value.trim() ? date : null;
}

/// Current UTC time in epoch milliseconds.
int epochMillis(Clock clock) => clock().toUtc().millisecondsSinceEpoch;
