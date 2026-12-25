/// Text utilities for matching search input against music metadata.
library;

/// Lower-case letters that fold to plain ASCII. Dart has no Unicode
/// normalisation built in, and music metadata only needs the Latin blocks.
const _foldGroups = {
  'a': 'àáâãäåāăąǎǟǡǻȁȃȧḁẚạảấầẩẫậắằẳẵặ',
  'ae': 'æǣǽ',
  'b': 'ḃḅḇ',
  'c': 'çćĉċčḉ',
  'd': 'ďḋḍḏḑḓđð',
  'e': 'èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ',
  'f': 'ḟ',
  'g': 'ĝğġģǧǵḡ',
  'h': 'ĥȟḣḥḧḩḫẖħ',
  'i': 'ìíîïĩīĭįǐȉȋḭḯỉịı',
  'j': 'ĵǰ',
  'k': 'ķǩḱḳḵ',
  'l': 'ĺļľŀḷḹḻḽł',
  'm': 'ḿṁṃ',
  'n': 'ñńņňŉǹṅṇṉṋ',
  'o': 'òóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợøǿ',
  'oe': 'œ',
  'p': 'ṕṗ',
  'r': 'ŕŗřȑȓṙṛṝṟ',
  's': 'śŝşšșṡṣṥṧṩſ',
  'ss': 'ß',
  't': 'ţťțṫṭṯṱẗŧ',
  'th': 'þ',
  'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự',
  'v': 'ṽṿ',
  'w': 'ŵẁẃẅẇẉẘ',
  'x': 'ẋẍ',
  'y': 'ýÿŷȳẏẙỳỵỷỹ',
  'z': 'źżžẑẓẕ',
};

final Map<int, String> _folds = {
  for (final MapEntry(key: plain, value: letters) in _foldGroups.entries)
    for (final rune in letters.runes) rune: plain,
};

String _fold(String value) {
  final out = StringBuffer();
  for (var rune in value.runes) {
    // Combining accents of Latin text. Marks of other scripts are kept, so
    // Tamil or Hindi titles still match.
    if (rune >= 0x300 && rune <= 0x36f) continue;
    if (rune >= 0xff01 && rune <= 0xff5e) rune -= 0xfee0;
    final plain = rune > 0x7f ? _folds[rune] : null;
    if (plain != null) {
      out.write(plain);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

final _apostrophes = RegExp("[’'`]");
final _separators = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Lower-cases, strips accents and punctuation, and collapses spaces.
String normalize(String value) =>
    _fold(value.toLowerCase())
        .toLowerCase()
        .replaceAll(_apostrophes, '')
        .replaceAll('&', ' and ')
        .replaceAll(_separators, ' ')
        .trim();

/// True when every word of [query] occurs somewhere in [normalizedHaystack],
/// which must already be [normalize]d.
bool containsWords(String normalizedHaystack, String query) {
  final words = normalize(query);
  if (words.isEmpty) return true;
  return words.split(' ').every(normalizedHaystack.contains);
}

bool matchesQuery(String haystack, String query) => containsWords(normalize(haystack), query);

Map<String, int> _bigrams(String value) {
  final out = <String, int>{};
  for (var i = 0; i < value.length - 1; i++) {
    out.update(value.substring(i, i + 2), (n) => n + 1, ifAbsent: () => 1);
  }
  return out;
}

/// Sørensen–Dice similarity of two strings after normalisation, 0 to 1.
double similarity(String a, String b) {
  final x = normalize(a).replaceAll(' ', '');
  final y = normalize(b).replaceAll(' ', '');
  if (x.isEmpty || y.isEmpty) return 0;
  if (x == y) return 1;
  if (x.length < 2 || y.length < 2) return 0;
  final bx = _bigrams(x);
  final by = _bigrams(y);
  var overlap = 0;
  bx.forEach((pair, count) {
    final other = by[pair] ?? 0;
    overlap += count < other ? count : other;
  });
  return 2 * overlap / (x.length - 1 + y.length - 1);
}

final _versionHint = RegExp(
  r'\b(remaster(ed)?|live|version|edit|mix|mono|stereo|demo|acoustic|instrumental|bonus|deluxe|explicit|clean)\b',
  caseSensitive: false,
);
final _bracketed = RegExp(r'\s*[(\[][^)\]]*[)\]]\s*');
final _trailingDash = RegExp(r'\s+[-–—]\s+[^-–—]*$', unicode: true);

/// Removes edition noise so versions of one song can be grouped:
/// "Song (Remastered 2011)" and "Song - 2011 Remaster" both become "Song".
String baseTitle(String title) => title
    .replaceAllMapped(_bracketed, (m) => _versionHint.hasMatch(m[0]!) ? ' ' : m[0]!)
    .replaceAllMapped(_trailingDash, (m) => _versionHint.hasMatch(m[0]!) ? '' : m[0]!)
    .trim();

final _dash = RegExp(r'\s+[-–—]\s+', unicode: true);
final _spaces = RegExp(r'\s+');

typedef SmartQuery = ({String text, String? artist, String? title});

/// Recognises "Artist - Title" so a search can match both fields.
SmartQuery parseSmartQuery(String input) {
  final text = input.trim().replaceAll(_spaces, ' ');
  final parts = text.split(_dash);
  if (parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
    return (text: text, artist: parts[0].trim(), title: parts[1].trim());
  }
  return (text: text, artist: null, title: null);
}

typedef ParsedLine = ({String raw, String title, String? artist});

enum LineOrder {
  artistTitle('artist-title', 'Artist - Title'),
  titleArtist('title-artist', 'Title - Artist');

  const LineOrder(this.id, this.label);
  final String id, label;
}

final _numbered = RegExp(r'^\d{1,3}[.)]\s+');
final _bullet = RegExp(r'^[-*•]\s+');
final _trailingTime = RegExp(r'\s*[(\[]?\b\d{1,2}:\d{2}\b[)\]]?\s*$');

/// Parses pasted text, one entry per line. Understands "Artist - Title",
/// tab-separated columns, numbered and bulleted lists, and trailing durations.
/// Pass a null [order] when each line is a name on its own.
List<ParsedLine> parseImportText(String text, {LineOrder? order = LineOrder.artistTitle}) {
  final out = <ParsedLine>[];
  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    final raw = rawLine.trim();
    if (raw.isEmpty || raw.startsWith('#') || raw.startsWith('//')) continue;
    final entry = raw.replaceFirst(_numbered, '').replaceFirst(_bullet, '').trim();
    if (order == null) {
      if (entry.isNotEmpty) out.add((raw: raw, title: entry, artist: null));
      continue;
    }
    final line = entry.replaceFirst(_trailingTime, '').trim();
    if (line.isEmpty) continue;
    var parts = <String>[];
    if (line.contains('\t')) {
      parts = [
        for (final p in line.split('\t'))
          if (p.trim().isNotEmpty) p.trim(),
      ];
    } else {
      final split = line.split(_dash);
      if (split.length >= 2) parts = [split.first, split.skip(1).join(' - ')];
    }
    if (parts.length >= 2) {
      final artistFirst = order == LineOrder.artistTitle;
      out.add((raw: raw, title: artistFirst ? parts[1] : parts[0], artist: artistFirst ? parts[0] : parts[1]));
    } else {
      out.add((raw: raw, title: line, artist: null));
    }
  }
  return out;
}

/// Tags are stored lower-case with single spaces.
String normalizeTag(String tag) {
  final clean = tag.trim().replaceAll(_spaces, ' ').toLowerCase();
  return clean.length > 40 ? clean.substring(0, 40).trimRight() : clean;
}

List<String> parseTags(String input) => {
  for (final part in input.split(RegExp(r'[,\n]')))
    if (normalizeTag(part).isNotEmpty) normalizeTag(part),
}.toList();

/// "mood" becomes "Mood", so groups typed differently still line up.
String normalizeGroup(String group) {
  var clean = group.trim().replaceAll(_spaces, ' ');
  if (clean.length > 40) clean = clean.substring(0, 40).trimRight();
  return clean.isEmpty ? '' : clean[0].toUpperCase() + clean.substring(1);
}

final _asides = RegExp(r'[(\[{].*?[)\]}]');
final _leadingSymbols = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);
final _article = RegExp(r'^(the|a|an)$', caseSensitive: false);

/// One or two letters standing in for a title on a generated sleeve.
String monogram(String title) {
  final words = [
    for (final w in title.replaceAll(_asides, ' ').split(_spaces))
      if (w.replaceFirst(_leadingSymbols, '').isNotEmpty) w.replaceFirst(_leadingSymbols, ''),
  ];
  final meaningful = words.length > 1 && _article.hasMatch(words.first) ? words.skip(1) : words;
  final letters = meaningful.take(2).map((w) => String.fromCharCode(w.runes.first)).join();
  return letters.isEmpty ? '♪' : letters.toUpperCase();
}
