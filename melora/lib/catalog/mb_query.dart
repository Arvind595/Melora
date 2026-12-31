import '../core/text.dart';
import '../models/music.dart';

/// Builds MusicBrainz (Lucene) queries from what the user typed.
class SearchQuery {
  const SearchQuery(this.text, {this.simple = false, this.title, this.artist, this.source, this.year});

  final String text;

  /// Ask MusicBrainz to treat the text like its own website's search box, where
  /// special characters need no escaping. Queries naming fields can't use it.
  final bool simple;

  /// How "Artist - Title" input was understood, to tell the user.
  final String? title, artist;

  /// Which database of movies and shows answered, and the year it was asked for
  /// besides the [text]. The next page has to come from the same question.
  final String? source;
  final int? year;
}

final _special = RegExp(r'[+\-&|!(){}\[\]^"~*?:\\/]');

String escapeLucene(String value) => value
    .replaceAllMapped(_special, (m) => '\\${m[0]}')
    .replaceAllMapped(RegExp(r'\b(AND|OR|NOT)\b'), (m) => m[0]!.toLowerCase());

String _field(String name, String value) => '$name:(${escapeLucene(value.trim().replaceAll(RegExp(r'\s+'), ' '))})';

String _titleField(ItemType type) => type == ItemType.song ? 'recording' : 'releasegroup';

SearchQuery buildSearchQuery(ItemType type, String input) {
  final (:text, :artist, :title) = parseSmartQuery(input);
  // "Queen - Bohemian Rhapsody" among artists means "Queen".
  if (type == ItemType.artist) return SearchQuery(artist ?? text, simple: true);
  if (artist == null || title == null) return SearchQuery(text, simple: true);
  return SearchQuery(
    '${_field(_titleField(type), title)} AND ${_field('artist', artist)}',
    title: title,
    artist: artist,
  );
}

/// Used when a simple search finds nothing, which helps very short names.
SearchQuery plainQuery(SearchQuery query) => SearchQuery(escapeLucene(query.text.trim()));
