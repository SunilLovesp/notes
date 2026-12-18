/// Lightweight date formatting so the app doesn't need the intl package.
abstract final class Fmt {
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static String time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  static String shortDate(DateTime d) => '${_months[d.month - 1]} ${d.day}';

  /// "Fri, Dec 18, 2026".
  static String longDate(DateTime d) => '${_weekdays[d.weekday - 1].substring(0, 3)}, ${shortDate(d)}, ${d.year}';

  /// "Today", "Tomorrow", "Yesterday", weekday within a week, otherwise "Mar 4".
  static String relativeDay(DateTime d) {
    final diff = _day(d).difference(_day(DateTime.now())).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    if (diff == -1) return 'Yesterday';
    if (diff > 1 && diff < 7) return _weekdays[d.weekday - 1];
    return shortDate(d);
  }

  static String dayAndTime(DateTime d) => '${relativeDay(d)}, ${time(d)}';

  /// "Just now", "5m ago", "3h ago", then relative day.
  static String ago(DateTime d) {
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24 && _day(d) == _day(DateTime.now())) return '${diff.inHours}h ago';
    return relativeDay(d);
  }

  static String longToday() {
    final n = DateTime.now();
    return '${_weekdays[n.weekday - 1]}, ${_months[n.month - 1]} ${n.day}';
  }

  static String greeting() {
    final h = DateTime.now().hour;
    if (h < 5) return 'Good evening';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }
}
