/// Takes song titles apart, so that one song can be recognised however an app
/// writes it.
library;

import 'text.dart';

/// "Hypnotic - Vanic Remix (feat. Somebody)" is the song Hypnotic, in a version
/// called Vanic Remix, with Somebody as a guest.
class SongTitle {
  const SongTitle(
    this.base, {
    this.short = '',
    this.versions = const [],
    this.edits = const [],
    this.guests = const [],
  });

  /// What the song is called.
  final String base;

  /// The same without anything in brackets.
  final String short;

  /// Makes it a different recording: a remix, a live take, a cover.
  final List<String> versions;

  /// Makes it sound a little different at most: a radio edit, a surround mix.
  final List<String> edits;
  final List<String> guests;

  static final _guest = RegExp(r'^(?:feat|ft|featuring|with|w/)\b\.?\s*(.+)$', caseSensitive: false);
  static final _inlineGuest = RegExp(r'\s(?:feat|ft|featuring)\b\.?\s+(.+)$', caseSensitive: false);
  static final _version = RegExp(
    r'\b(remix|rmx|live|acoustic|unplugged|instrumental|karaoke|demo|cover|covered|sped up|slowed|reverb|nightcore|bootleg|'
    r'mash ?up|flip|vip|orchestral|symphonic|a ?cappella|reprise|sessions?|remake|re-?recorded|taylors version|version|'
    r'\w+ mix|rehearsal|dub|lo-?fi|8d)\b',
    caseSensitive: false,
  );
  static final _edit = RegExp(
    r'\b(edit|extended|radio|album version|single version|original mix|original version|main version|club mix|'
    r'(\d\.\d|dolby|atmos|surround|stereo|mono|spatial).*mix|(stereo|mono) version|short|long)\b',
    caseSensitive: false,
  );
  static final _noise = RegExp(
    r'\b(remaster(ed)?|explicit|clean|deluxe|bonus|official|audio|video|visuali[sz]er|lyrics?|hd|hq|4k|mv|m/v|soundtrack|ost|'
    r'stereo|mono|anniversary|original motion picture|from (the )?(film|movie|motion picture|album|game|series|soundtrack|original)|'
    r'music from|original score|title track|theme song|full song|new song)\b|^from\s+["“‘„«]|^\d{4}$',
    caseSensitive: false,
  );
  static final _names = RegExp(r'\s*(?:,|&|\+|\band\b|\bx\b)\s*', caseSensitive: false);

  /// Reads a title, together with the remark a database puts beside it.
  factory SongTitle.parse(String title, [String? remark]) {
    final versions = <String>[], edits = <String>[], guests = <String>[];

    /// Returns true when [part] is about the recording and not in the name.
    bool sort(String part) {
      final text = part.trim();
      final guest = _guest.firstMatch(text);
      if (guest != null) {
        guests.addAll(guest[1]!.split(_names).where((n) => n.isNotEmpty));
        return true;
      }
      if (_edit.hasMatch(text)) {
        edits.add(text);
        return true;
      }
      // "Remastered live version" is a live version, "2011 remaster" is nothing.
      final noise = _noise.hasMatch(text);
      if (_version.hasMatch(text) &&
          !(noise && !RegExp(r'\b(live|remix|acoustic|demo|cover)\b', caseSensitive: false).hasMatch(text))) {
        versions.add(text);
        return true;
      }
      return noise;
    }

    var rest = title.trim();
    var short = rest;
    // Brackets first, the innermost of them.
    final bracket = RegExp(r'\s*[(\[]([^()\[\]]*)[)\]]');
    rest = rest.replaceAllMapped(bracket, (m) => sort(m[1]!) ? '' : m[0]!);
    // "Song - Live at Wembley". The first part is always the name.
    final parts = rest.split(RegExp(r'\s+[-–—]\s+', unicode: true));
    rest = [
      parts.first,
      for (final part in parts.skip(1))
        if (!sort(part)) part,
    ].join(' - ');
    final guest = _inlineGuest.firstMatch(rest);
    if (guest != null) {
      guests.addAll(guest[1]!.split(_names).where((n) => n.isNotEmpty));
      rest = rest.substring(0, guest.start);
    }
    short = rest.replaceAll(bracket, '').trim();
    if (remark != null && remark.isNotEmpty) sort(remark);
    return SongTitle(
      rest.trim().isEmpty ? title.trim() : rest.trim(),
      short: short.isEmpty ? rest.trim() : short,
      versions: versions,
      edits: edits,
      guests: guests,
    );
  }

  /// For searching: the name and what makes this recording its own.
  String get searchText => [base, ...versions].join(' ');

  /// How likely [other] is the same recording judging by the words, 0 to 1.
  double similarityTo(SongTitle other) {
    var score = similarity(base, other.base);
    if (score < 0.95 && short.isNotEmpty && other.short.isNotEmpty) {
      final shorter = similarity(short, other.short) * 0.94;
      if (shorter > score) score = shorter;
    }
    score -= 0.24 * _missing(versions, other.versions).clamp(0, 2);
    score -= 0.05 * _missing(edits, other.edits).clamp(0, 2);
    return score.clamp(0, 1);
  }

  /// How many descriptions on either side have no counterpart on the other.
  static int _missing(List<String> a, List<String> b) {
    bool found(String wanted, List<String> among) => among.any((other) {
      final x = normalize(wanted), y = normalize(other);
      return similarity(x, y) > 0.6 || (x.length > 3 && y.length > 3 && (x.contains(y) || y.contains(x)));
    });
    return [
          for (final v in a)
            if (!found(v, b)) v,
        ].length +
        [
          for (final v in b)
            if (!found(v, a)) v,
        ].length;
  }
}

/// Splits "A, B & C" into names, where the source gives them as one text.
List<String> splitNames(String names) => [
  for (final name in names.split(RegExp(r'\s*(?:,|;|&|\+| feat\.? | ft\.? | x )\s*', caseSensitive: false)))
    if (name.trim().isNotEmpty) name.trim(),
];
