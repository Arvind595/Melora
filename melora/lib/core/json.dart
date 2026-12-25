/// Tolerant readers for JSON that came from a file, another app or the network.
/// Each returns null (or an empty collection) when the value has another type.
library;

String? asString(Object? v) => v is String ? v : null;

/// A string with something in it, trimmed.
String? asText(Object? v) {
  final text = v is String ? v.trim() : '';
  return text.isEmpty ? null : text;
}

int? asInt(Object? v) => switch (v) {
  int() => v,
  double() when v.isFinite => v.round(),
  _ => null,
};

double? asDouble(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

bool? asBool(Object? v) => v is bool ? v : null;

Map<String, Object?>? asMap(Object? v) => v is Map ? v.cast<String, Object?>() : null;

List<Object?> asList(Object? v) => v is List ? v : const [];

List<String> asStrings(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is String) e,
];

/// Milliseconds since 1970 that a [DateTime] can represent.
int? asTimestamp(Object? v) {
  final ms = asInt(v);
  return ms != null && ms.abs() <= 8640000000000000 ? ms : null;
}

bool isWebUrl(String value) {
  if (value.contains('\n') || value.contains('\r')) return false;
  final uri = Uri.tryParse(value.trim());
  return uri != null && (uri.isScheme('https') || uri.isScheme('http')) && uri.host.isNotEmpty;
}
