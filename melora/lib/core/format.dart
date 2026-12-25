/// Formatting helpers. All pure functions.
library;

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "5:54" or "1:02:05". Empty when unknown.
String formatDuration(int? ms) {
  if (ms == null || ms <= 0) return '';
  final total = (ms / 1000).round();
  final hours = total ~/ 3600, minutes = total % 3600 ~/ 60;
  final seconds = (total % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds' : '$minutes:$seconds';
}

/// "1 hr 12 min", for running times of albums and sets.
String formatTotalDuration(int ms) {
  if (ms <= 0) return '';
  final minutes = (ms / 60000).round();
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} hr' : '${minutes ~/ 60} hr $rest min';
}

/// A MusicBrainz date (YYYY, YYYY-MM or YYYY-MM-DD) as "31 Oct 1975".
String formatDate(String? date) {
  if (date == null || date.isEmpty) return '';
  final parts = date.split('-');
  final month = parts.length > 1 ? int.tryParse(parts[1]) : null;
  if (month == null || month < 1 || month > 12) return parts.first;
  final day = parts.length > 2 ? int.tryParse(parts[2]) : null;
  return [if (day != null && day > 0) '$day', _months[month - 1], parts.first].join(' ');
}

String formatDay(DateTime t) => '${t.day} ${_months[t.month - 1]} ${t.year}';

/// "just now", "5 minutes ago", "yesterday", "3 weeks ago".
String relativeTime(int millis, {DateTime? now}) {
  final elapsed = (now ?? DateTime.now()).difference(DateTime.fromMillisecondsSinceEpoch(millis));
  String ago(int n, String unit) => n == 1 ? '1 $unit ago' : '$n ${unit}s ago';
  if (elapsed.inMinutes < 1) return 'just now';
  if (elapsed.inHours < 1) return ago(elapsed.inMinutes, 'minute');
  if (elapsed.inDays < 1) return ago(elapsed.inHours, 'hour');
  if (elapsed.inDays == 1) return 'yesterday';
  if (elapsed.inDays < 7) return ago(elapsed.inDays, 'day');
  if (elapsed.inDays < 30) return ago(elapsed.inDays ~/ 7, 'week');
  if (elapsed.inDays < 365) return ago(elapsed.inDays ~/ 30, 'month');
  return ago(elapsed.inDays ~/ 365, 'year');
}

/// 1234567 as "1,234,567".
String formatNumber(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// 1234567 as "1.2M".
String formatCompact(int n) {
  for (final (size, suffix) in const [(1000000000, 'B'), (1000000, 'M'), (1000, 'K')]) {
    if (n < size) continue;
    final value = n / size;
    final text = value >= 100 ? value.round().toString() : value.toStringAsFixed(1);
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}$suffix';
  }
  return '$n';
}

/// "1 song", "3 songs".
String plural(int n, String one, [String? many]) => '${formatNumber(n)} ${n == 1 ? one : many ?? '${one}s'}';

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// "3 songs, 2 albums and 1 artist".
String joinList(List<String> parts) => switch (parts.length) {
  0 => '',
  1 => parts.single,
  _ => '${parts.take(parts.length - 1).join(', ')} and ${parts.last}',
};

/// A file name safe on every system, keeping letters of any language.
String safeFileName(String name, {String fallback = 'melora-set'}) {
  var clean = name
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N} ._-]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (clean.length > 60) clean = clean.substring(0, 60).trimRight();
  return clean.isEmpty ? fallback : clean;
}
