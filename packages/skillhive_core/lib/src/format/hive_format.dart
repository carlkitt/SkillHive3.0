import 'package:intl/intl.dart';

/// How both apps write money, dates and times. Times are shown on Manila's clock (UTC+8, no
/// daylight saving), the business clock, whatever the computer's own time zone is.
abstract final class HiveFormat {
  static const manilaOffset = Duration(hours: 8);

  static final _int = NumberFormat.decimalPattern('en_US');
  static final _pesos = NumberFormat.currency(locale: 'en_US', symbol: '₱', decimalDigits: 2);
  static final _dateTime = DateFormat('MMM d, y · h:mm a', 'en_US');
  static final _date = DateFormat('MMM d, y', 'en_US');
  static final _weekdayDate = DateFormat('EEE, MMM d', 'en_US');
  static final _time = DateFormat('h:mm a', 'en_US');

  /// 1234 → "1,234".
  static String count(num n) => _int.format(n);

  /// 150 → "150 Honey".
  static String honey(num n) => '${_int.format(n)} Honey';

  /// 1234.5 → "₱1,234.50".
  static String pesos(num n) => _pesos.format(n);

  /// "09000000587" → "0900 000 0587", grouped as GCash shows it; anything else is left as it is.
  static String gcash(String number) {
    final digits = number.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 11) return number;
    return '${digits.substring(0, 4)} ${digits.substring(4, 7)} ${digits.substring(7)}';
  }

  /// The Manila wall-clock time of [at], as a DateTime whose fields read as Manila time.
  static DateTime manila(DateTime at) => at.toUtc().add(manilaOffset);

  static DateTime? parse(String? iso) => iso == null || iso.isEmpty ? null : DateTime.tryParse(iso);

  /// "Dec 6, 2026 · 9:05 AM" (Manila).
  static String dateTime(DateTime? at) => at == null ? '—' : _dateTime.format(manila(at));

  /// "Dec 6, 2026" (Manila).
  static String date(DateTime? at) => at == null ? '—' : _date.format(manila(at));

  /// "9:05 AM" (Manila).
  static String time(DateTime? at) => at == null ? '—' : _time.format(manila(at));

  /// A calendar date the server sends as "2026-12-13" → "Sun, Dec 13".
  static String calendarDay(String? ymd) {
    final d = ymd == null ? null : DateTime.tryParse('${ymd}T00:00:00Z');
    return d == null ? (ymd ?? '—') : _weekdayDate.format(d);
  }

  /// "just now", "5 min ago", "3 h ago", "2 days ago", else the date.
  static String ago(DateTime? at, {DateTime? now}) {
    if (at == null) return '—';
    final diff = (now ?? DateTime.now()).difference(at);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    if (diff.inDays < 7) return diff.inDays == 1 ? 'yesterday' : '${diff.inDays} days ago';
    return date(at);
  }

  /// Today's date on the Manila clock, "YYYY-MM-DD" (what the API's ?from&to take).
  static String manilaYmd(DateTime at) {
    final m = manila(at);
    return '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}-${m.day.toString().padLeft(2, '0')}';
  }
}
