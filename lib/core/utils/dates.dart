import 'package:intl/intl.dart';

class Fmt {
  const Fmt._();

  static final DateFormat _date = DateFormat('dd MMM yyyy');
  static final DateFormat _dateTime = DateFormat('dd MMM yyyy, hh:mm a');
  static final DateFormat _day = DateFormat('yyyy-MM-dd');

  static String date(DateTime d) => _date.format(d.toLocal());
  static String dateTime(DateTime d) => _dateTime.format(d.toLocal());
  static String isoDay(DateTime d) => _day.format(d.toLocal());

  static DateTime startOfDay(DateTime d) {
    final l = d.toLocal();
    return DateTime(l.year, l.month, l.day);
  }

  static DateTime endOfDay(DateTime d) =>
      startOfDay(d).add(const Duration(days: 1));

  /// Indian financial year label, e.g. 2026-27 (April to March).
  static String fy(DateTime d) {
    final l = d.toLocal();
    final start = l.month >= 4 ? l.year : l.year - 1;
    final end = (start + 1) % 100;
    return '$start-${end.toString().padLeft(2, '0')}';
  }
}
