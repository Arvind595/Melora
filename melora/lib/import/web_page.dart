import 'dart:convert';

import '../core/json.dart';

/// What a web page says about itself, for link previews and search engines.
class WebPage {
  WebPage(this.html);
  final String html;

  static final _tag = RegExp(r'<meta\s[^>]*>', caseSensitive: false);
  static final _attribute = RegExp(r'''([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''');

  late final Map<String, List<String>> _meta = () {
    final found = <String, List<String>>{};
    for (final tag in _tag.allMatches(html)) {
      final attributes = {
        for (final a in _attribute.allMatches(tag[0]!)) a[1]!.toLowerCase(): a[2] ?? a[3] ?? a[4] ?? '',
      };
      final name = attributes['property'] ?? attributes['name'], content = attributes['content'];
      if (name != null && content != null) (found[name.toLowerCase()] ??= []).add(unescapeHtml(content));
    }
    return found;
  }();

  String? meta(String name) => _meta[name]?.map((v) => v.trim()).where((v) => v.isNotEmpty).firstOrNull;
  List<String> all(String name) => _meta[name] ?? const [];

  String? get title {
    final found = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false).firstMatch(html)?[1];
    return found == null ? null : unescapeHtml(found).trim();
  }

  /// The JSON inside the script tag with this [id].
  Object? script(String id) {
    final found = RegExp('<script[^>]*\\bid=["\']?$id["\']?[^>]*>([\\s\\S]*?)</script>').firstMatch(html)?[1];
    return found == null ? null : tryJson(found);
  }

  /// The JSON assigned to a variable, such as `var data = {...};`.
  Object? variable(String name) {
    final start = RegExp('\\b$name["\']?\\]?\\s*=\\s*(?=[{\\[])').firstMatch(html);
    if (start == null) return null;
    final end = html.indexOf('</script>', start.end);
    if (end < 0) return null;
    return tryJson(html.substring(start.end, end).trim().replaceFirst(RegExp(r';+$'), ''));
  }

  /// Descriptions in the schema.org vocabulary.
  late final List<Map<String, Object?>> linkedData = [
    for (final script in RegExp(
      r'<script[^>]*application/ld\+json[^>]*>([\s\S]*?)</script>',
      caseSensitive: false,
    ).allMatches(html))
      ..._objects(tryJson(script[1]!)),
  ];

  static Iterable<Map<String, Object?>> _objects(Object? json) sync* {
    if (json is List) {
      for (final entry in json) {
        yield* _objects(entry);
      }
    } else if (asMap(json) case final map?) {
      yield map;
      if (map['@graph'] case final List<Object?> graph) yield* _objects(graph);
    }
  }
}

Object? tryJson(String text) {
  try {
    return jsonDecode(text.trim());
  } on FormatException {
    return null;
  }
}

/// Every map inside [json] that [test] accepts, in order. What is inside an
/// accepted one is not looked at again.
Iterable<Map<String, Object?>> findMaps(Object? json, bool Function(Map<String, Object?> map) test) sync* {
  if (json is List) {
    for (final entry in json) {
      yield* findMaps(entry, test);
    }
  } else if (asMap(json) case final map?) {
    if (test(map)) {
      yield map;
    } else {
      for (final value in map.values) {
        yield* findMaps(value, test);
      }
    }
  }
}

const _entities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'ndash': '–',
  'mdash': '—',
  'middot': '·',
  'hellip': '…',
  'rsquo': '’',
  'lsquo': '‘',
  'rdquo': '”',
  'ldquo': '“',
  'eacute': 'é',
};

String unescapeHtml(String text) => text.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|\w+);'), (m) {
  final name = m[1]!;
  if (!name.startsWith('#')) return _entities[name.toLowerCase()] ?? m[0]!;
  final code = name.startsWith('#x') ? int.tryParse(name.substring(2), radix: 16) : int.tryParse(name.substring(1));
  return code == null || code > 0x10ffff ? m[0]! : String.fromCharCode(code);
});

/// "PT3M20S" in milliseconds.
int? isoDuration(Object? value) {
  final m = value is String
      ? RegExp(r'^P(?:\d+D)?T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)(?:\.\d+)?S)?$').firstMatch(value)
      : null;
  if (m == null) return null;
  int part(int i) => int.tryParse(m[i] ?? '') ?? 0;
  final seconds = part(1) * 3600 + part(2) * 60 + part(3);
  return seconds == 0 ? null : seconds * 1000;
}

/// "2007-12-28T00:00:00Z" and "28 Dec 2007 00:00 GMT" as a date the app stores.
String? plainDate(Object? value) {
  final text = value is num ? '$value' : value;
  if (text is! String) return null;
  final iso = RegExp(r'^(\d{4})(-\d{2}(-\d{2})?)?').firstMatch(text.trim());
  if (iso != null) return iso[0];
  return RegExp(r'\b(19|20)\d{2}\b').firstMatch(text)?[0];
}
