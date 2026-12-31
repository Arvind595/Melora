import 'music.dart';

/// The databases that know movies and shows, each by a number of its own.
///
/// The place of each is part of the ids of saved titles, so new ones go to the end.
enum TitleDb {
  imdb('IMDb'),
  tmdb('TMDB'),
  tvmaze('TVmaze'),
  wikidata('Wikidata');

  const TitleDb(this.label);
  final String label;

  /// A number as an id of the shape MusicBrainz uses, so that titles are saved,
  /// synced and shared like everything else.
  String idFor(int number) => '00000000-000${index + 1}-8000-8000-${'$number'.padLeft(12, '0')}';

  static final _id = RegExp(r'^00000000-000([1-9])-8000-8000-(\d{12})$');

  /// The other way round. Null for a title that was added by hand.
  static ({TitleDb db, int number})? ofId(String id) {
    final m = _id.firstMatch(id);
    final place = m == null ? 0 : int.parse(m[1]!);
    return place < 1 || place > values.length ? null : (db: values[place - 1], number: int.parse(m![2]!));
  }

  String pageOf(ItemType type, int number) => switch (this) {
    imdb => 'https://www.imdb.com/title/tt${'$number'.padLeft(7, '0')}/',
    tmdb => 'https://www.themoviedb.org/${type.id}/$number',
    tvmaze => 'https://www.tvmaze.com/shows/$number',
    wikidata => 'https://www.wikidata.org/wiki/Q$number',
  };

  static final _page = RegExp(
    r'^(?:(?:www|m)\.)?(?:'
    r'(imdb)\.com(?:/[a-z]{2}(?:-[a-z]{2})?)?/title/tt|'
    r'(themoviedb)\.org/(movie|tv)/|'
    r'(tvmaze)\.com/shows/|'
    r'(wikidata)\.org/wiki/Q'
    r')(\d{1,12})(?!\d)',
    caseSensitive: false,
  );

  /// The title a web address belongs to. Only two of them say in it what kind it is.
  static ({TitleDb db, int number, ItemType? type})? ofPage(String url) {
    final uri = Uri.tryParse(url);
    final m = uri == null ? null : _page.firstMatch('${uri.host}${uri.path}');
    if (m == null) return null;
    final db = m[1] != null
        ? imdb
        : m[2] != null
        ? tmdb
        : m[4] != null
        ? tvmaze
        : wikidata;
    return (db: db, number: int.parse(m[6]!), type: db == tvmaze ? ItemType.show : ItemType.parse(m[3]?.toLowerCase()));
  }
}
