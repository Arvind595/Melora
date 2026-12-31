import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/catalog/titles.dart' show TitleCatalog;
import 'package:melora/core/ids.dart';
import 'package:melora/core/titles.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/import/file_reader.dart';
import 'package:melora/import/import_center.dart';
import 'package:melora/import/import_job.dart';
import 'package:melora/import/link_reader.dart';
import 'package:melora/import/matcher.dart';
import 'package:melora/import/web_page.dart';
import 'package:melora/models/described.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';

Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

Song song(String title, String by, {String? remark, int? seconds, String? album}) => Song(
  mbid: newUuid(),
  title: title,
  credit: by,
  artists: [for (final name in splitNames(by)) ArtistRef(newUuid(), name)],
  disambiguation: remark,
  lengthMs: seconds == null ? null : seconds * 1000,
  album: album,
);

Described said(String title, String by, {int? seconds, String? album}) =>
    Described(title: title, artists: splitNames(by), lengthMs: seconds == null ? null : seconds * 1000, album: album);

void main() {
  group('titles', () {
    test('come apart into name, version and guests', () {
      final remix = SongTitle.parse('Hypnotic - Vanic Remix');
      expect([remix.base, ...remix.versions], ['Hypnotic', 'Vanic Remix']);
      final guests = SongTitle.parse('Off A Cliff (With Reo Cragun)');
      expect([guests.base, ...guests.guests], ['Off A Cliff', 'Reo Cragun']);
      expect(SongTitle.parse('Song feat. A & B').guests, ['A', 'B']);
      final live = SongTitle.parse('Teardrop (Live at Glastonbury) [2019 Remaster]');
      expect([live.base, ...live.versions], ['Teardrop', 'Live at Glastonbury']);
      expect(SongTitle.parse('Kesariya (From "Brahmastra")').base, 'Kesariya');
      expect(SongTitle.parse('Yellow', 'Dolby Atmos mix').edits, ['Dolby Atmos mix']);
    });

    test('keep what belongs to the name', () {
      expect(SongTitle.parse('Intro (Infected)').base, 'Intro (Infected)');
      expect(SongTitle.parse('Live and Let Die').versions, isEmpty);
      expect(SongTitle.parse('Live Forever - Remastered').base, 'Live Forever');
      expect(SongTitle.parse('1979 - Remastered 2012').base, '1979');
      expect(SongTitle.parse('(I Can’t Get No) Satisfaction').base, '(I Can’t Get No) Satisfaction');
    });
  });

  group('rating', () {
    void order(Described wanted, List<Song> bestFirst) {
      final rated = [for (final s in bestFirst) MusicMatcher.rate(wanted, s)];
      for (var i = 1; i < rated.length; i++) {
        expect(
          rated[i - 1],
          greaterThan(rated[i]),
          reason: '${bestFirst[i - 1].title} before ${bestFirst[i].title}: $rated',
        );
      }
    }

    test('the same song is recognised however it is written', () {
      for (final (wanted, found) in [
        (said('Empire State Of Mind', 'JAŸ-Z, Alicia Keys'), song('Empire State of Mind', 'Jay‐Z & Alicia Keys')),
        (said('Off A Cliff (With Reo Cragun)', 'Darci, Reo Cragun'), song('Off a Cliff', 'Darci & Reo Cragun')),
        (said('Hypnotic - Vanic Remix', 'Zella Day'), song('Hypnotic (Vanic remix)', 'Zella Day')),
        (said('Cravin\'', 'Stileto, Kendyle Paige'), song('Cravin’', 'Stileto & Kendyle Paige')),
        (
          said('Kesariya (From "Brahmastra")', 'Pritam, Arijit Singh'),
          song('Kesariya', 'Arijit Singh', remark: 'from the film "Brahmastra"'),
        ),
        (said('Dreams - 2004 Remaster', 'Fleetwood Mac'), song('Dreams', 'Fleetwood Mac')),
      ]) {
        expect(MusicMatcher.rate(wanted, found), greaterThanOrEqualTo(MusicMatcher.sure), reason: wanted.title);
      }
    });

    test('the original comes before other versions, unless one is asked for', () {
      order(said('Teardrop', 'Massive Attack'), [
        song('Teardrop', 'Massive Attack'),
        song('Teardrop', 'Massive Attack', remark: 'Dolby Atmos mix'),
        song('Teardrop (live)', 'Massive Attack'),
      ]);
      order(said('Teardrop (Live)', 'Massive Attack'), [
        song('Teardrop (live)', 'Massive Attack'),
        song('Teardrop', 'Massive Attack'),
      ]);
      order(said('Hypnotic - Vanic Remix', 'Zella Day'), [
        song('Hypnotic (Vanic remix)', 'Zella Day'),
        song('Hypnotic (Jai Wolf remix)', 'Zella Day'),
      ]);
    });

    test('length tells recordings apart', () {
      order(said('Yellow', 'Coldplay', seconds: 269), [
        song('Yellow', 'Coldplay', seconds: 268),
        song('Yellow', 'Coldplay', seconds: 290),
        song('Yellow', 'Coldplay', seconds: 340),
      ]);
    });

    test('someone else’s song of the same name is not a match', () {
      expect(
        MusicMatcher.rate(said('Molly (remix)', 'geekavery'), song('Molly', 'Wicked Lester')),
        lessThan(MusicMatcher.likely),
      );
      expect(
        MusicMatcher.rate(said('Real Love', 'Levianth'), song('Follow Me', 'Levianth')),
        lessThan(MusicMatcher.likely),
      );
      expect(
        MusicMatcher.rate(said('Hurt', 'Johnny Cash'), song('Hurt', 'Nine Inch Nails')),
        lessThan(MusicMatcher.likely),
      );
    });

    test('an artist named in another script still counts when all else fits', () {
      final match = MusicMatcher.rate(
        said('Lemon', 'Kenshi Yonezu', seconds: 255),
        song('Lemon', '米津玄師', seconds: 255),
      );
      expect(match, inInclusiveRange(MusicMatcher.likely, MusicMatcher.sure));
    });

    test('hints are enough to find the singer', () {
      const wanted = Described(title: 'Kesariya', hints: ['Brahmastra', 'Ranbir Kapoor', 'Pritam', 'Arijit Singh']);
      expect(MusicMatcher.rate(wanted, song('Kesariya', 'Arijit Singh')), greaterThan(MusicMatcher.sure));
      expect(MusicMatcher.rate(wanted, song('Kesariya', 'Somebody Else')), lessThan(0.75));
    });
  });

  group('links', () {
    LinkReader answering(Map<String, String> pages) => LinkReader(
      client: MockClient((request) async {
        for (final MapEntry(key: part, value: body) in pages.entries) {
          if ('${request.url}'.contains(part)) {
            return body.startsWith('->')
                ? http.Response('', 302, headers: {'location': body.substring(2)})
                : http.Response.bytes(utf8.encode(body), 200);
          }
        }
        return http.Response('', 404);
      }),
    );

    test('are found in what people share', () {
      expect(
        LinkReader.linkIn('Look: https://open.spotify.com/track/1?si=2, nice'),
        'https://open.spotify.com/track/1?si=2',
      );
      expect(LinkReader.linkIn('(https://youtu.be/abc)'), 'https://youtu.be/abc');
      expect(LinkReader.linkIn('no link'), isNull);
      expect(LinkReader.isLink('Song by Me\nhttps://youtu.be/abc'), isTrue);
      expect(LinkReader.plain('https://open.spotify.com/intl-de/track/1x?si=2'), 'https://open.spotify.com/track/1x');
      expect(
        LinkReader.plain('spotify:track:1lhLZGDYPwXeOjfpxMWtQZ'),
        'https://open.spotify.com/track/1lhLZGDYPwXeOjfpxMWtQZ',
      );
      expect(LinkReader.plain('https://youtu.be/abc?si=9'), 'https://www.youtube.com/watch?v=abc');
    });

    String spotify(Map<String, Object?> entity) =>
        '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode({
          'props': {
            'pageProps': {
              'state': {
                'data': {'entity': entity},
              },
            },
          },
        })}</script></html>';

    test('a Spotify playlist', () async {
      final page = spotify({
        'type': 'playlist',
        'name': 'Must have',
        'trackList': [
          {
            'uri': 'spotify:track:43nBJsVLjMDqL266IlPKif',
            'title': 'Stand Off',
            'subtitle': 'MEMBA,\u00a0Ehiorobo',
            'duration': 204794,
          },
          {
            'uri': 'spotify:track:1',
            'title': 'See You Again',
            'subtitle': 'Tyler, The Creator,\u00a0Kali Uchis',
            'duration': 180000,
          },
        ],
      });
      final list = await answering({'embed/playlist/0gb7YR1ZOJ2uv5xSTJ3fCA': page})
          .read('https://open.spotify.com/playlist/0gb7YR1ZOJ2uv5xSTJ3fCA?si=dd41');
      expect((list.title, list.source, list.isPlaylist), ('Must have', 'Spotify', true));
      expect(list.url, 'https://open.spotify.com/playlist/0gb7YR1ZOJ2uv5xSTJ3fCA');
      expect(list.items.first.artists, ['MEMBA', 'Ehiorobo']);
      expect(list.items.first.url, 'https://open.spotify.com/track/43nBJsVLjMDqL266IlPKif');
      expect(list.items.last.artists, ['Tyler, The Creator', 'Kali Uchis']);
    });

    test('looking for new songs leaves out those the set has under another link', () async {
      Map<String, Object?> track(String id, String title, String by, int ms) => {
        'uri': 'spotify:track:$id',
        'title': title,
        'subtitle': by,
        'duration': ms,
      };
      final db = MeloraDatabase.memory();
      final library = Library(RecordStore(db));
      Song saved(String id, String title, String credit, int ms, String link) => Song(
        mbid: '00000000-0000-4000-8000-00000000000$id',
        title: title,
        credit: credit,
        lengthMs: ms,
        links: {'spotify': 'https://open.spotify.com/track/$link'},
      );
      final keys = library.saveAll([
        saved('1', 'Yellow', 'Coldplay', 266000, 'yellow'),
        saved('2', 'Stand Off', 'MEMBA feat. Ehiorobo', 205000, 'on-the-album'),
        saved('3', 'Alive', 'Somebody', 240000, 'studio'),
      ]);
      final set = library.createSet('Must have', itemKeys: keys);
      final imports = ImportCenter(
        library: library,
        matcher: MusicMatcher(
          Catalog(ApiClient(db, retryDelay: Duration.zero, client: MockClient((_) async => http.Response('{}', 404)))),
        ),
        links: answering({
          'embed/playlist/0gb7YR1ZOJ2uv5xSTJ3fCA': spotify({
            'type': 'playlist',
            'name': 'Must have',
            'trackList': [
              track('yellow', 'Yellow', 'Coldplay', 266000),
              track('the-single', 'Stand Off', 'MEMBA,\u00a0Ehiorobo', 204794),
              track('new', 'See You Again', 'Tyler, The Creator,\u00a0Kali Uchis', 180000),
              // Another version of one it has is new.
              track('live', 'Alive - Live at Wembley', 'Somebody', 305000),
            ],
          }),
        }),
      );
      addTearDown(imports.dispose);
      await imports.openLink('https://open.spotify.com/playlist/0gb7YR1ZOJ2uv5xSTJ3fCA', into: set);
      expect([for (final row in imports.job!.rows) row.source.title], ['See You Again', 'Alive - Live at Wembley']);
      expect(imports.job!.target?.id, set.id);
    });

    test('several links at once are a list, and one with words around it is a link', () {
      const a = 'https://open.spotify.com/track/1', b = 'https://open.spotify.com/track/2';
      expect(LinkReader.isLink('$a\n$b\n'), isFalse);
      expect(LinkReader.isListOfLinks('$a\r\n$b\r\n'), isTrue);
      expect(LinkReader.isLink('Listen to this!\n\n$a'), isTrue);
      expect(LinkReader.isListOfLinks('Listen to this!\n\n$a'), isFalse);
      expect(LinkReader.isLink(a), isTrue);
      final lines = FileReader().fromLines('$a\n$b');
      expect([for (final one in lines.items) one.url], [a, b]);
    });

    test('to movies and shows are read by the number in them', () async {
      final reader = answering(const {});
      for (final (link, type, db, number) in const [
        ('https://www.imdb.com/title/tt1160419/?ref_=nv_sr_1', ItemType.movie, TitleDb.imdb, 1160419),
        ('https://m.imdb.com/de/title/tt31193180/', ItemType.movie, TitleDb.imdb, 31193180),
        ('https://www.themoviedb.org/movie/438631-dune', ItemType.movie, TitleDb.tmdb, 438631),
        ('https://www.themoviedb.org/tv/70523-dark/season/1?language=de-DE', ItemType.show, TitleDb.tmdb, 70523),
        ('https://www.tvmaze.com/shows/17861/dark', ItemType.show, TitleDb.tvmaze, 17861),
        ('https://www.wikidata.org/wiki/Q60834962', ItemType.movie, TitleDb.wikidata, 60834962),
      ]) {
        final list = await reader.read(link);
        final one = list.items.single;
        expect((one.type, one.mbid, one.title), (type, db.idFor(number), ''), reason: link);
        expect((list.source, LinkReader.nameOf(link), list.isPlaylist), (db.label, db.label, false));
      }
      for (final link in const [
        'https://www.imdb.com/name/nm0898288/',
        'https://www.imdb.com.example.org/title/tt1160419/',
        'https://example.org/www.imdb.com/title/tt1160419/',
        'https://www.themoviedb.org/person/137427',
      ]) {
        expect(TitleDb.ofPage(link), isNull, reason: link);
      }
    });

    test('Last.fm names with a percent sign, or escaped twice', () async {
      final reader = answering(const {});
      final odd = await reader.read('https://www.last.fm/music/Crystal+Waters/_/100%25+Pure+Love');
      expect(odd.items.single.fullName, 'Crystal Waters - 100% Pure Love');
      final twice = await reader.read('https://www.last.fm/music/Florence+%252B+the+Machine/_/Dog+Days+Are+Over');
      expect(twice.items.single.artists, ['Florence + the Machine']);
    });

    test('a link to a huge file is given up early', () async {
      var sent = 0;
      final reader = LinkReader(
        client: MockClient.streaming((_, _) async {
          Stream<List<int>> film() async* {
            for (; sent < 200; sent++) {
              yield Uint8List(1024 * 1024);
            }
          }

          return http.StreamedResponse(film(), 200);
        }),
      );
      await expectLater(
        reader.read('https://example.com/film.mp4'),
        throwsA(isA<LinkException>().having((e) => e.message, 'message', contains('large file'))),
      );
      expect(sent, lessThan(12));
    });

    test('a private Spotify playlist says what to do', () async {
      await expectLater(
        answering({'embed': '<html></html>'}).read('https://open.spotify.com/playlist/0gb7YR1ZOJ2uv5xSTJ3fCA'),
        throwsA(isA<LinkException>().having((e) => e.message, 'message', contains('public'))),
      );
    });

    test('a short link is followed', () async {
      final page = spotify({
        'type': 'track',
        'title': 'Yellow',
        'duration': 266000,
        'artists': [
          {'name': 'Coldplay'},
        ],
        'releaseDate': {'isoString': '2000-07-10T00:00:00Z'},
      });
      final list = await answering({
        'spotify.link/xyz': '->https://open.spotify.com/track/3AJwUDP919kvQ9QcozQPxg?si=1',
        'embed/track/3AJwUDP919kvQ9QcozQPxg': page,
      }).read('https://spotify.link/xyz');
      final one = list.items.single;
      expect((one.title, one.credit, one.date, one.lengthMs), ('Yellow', 'Coldplay', '2000-07-10', 266000));
    });

    test('a YouTube playlist', () async {
      final page =
          '<script>var ytInitialData = ${jsonEncode({
            'contents': [
              {
                'lockupViewModel': {
                  'contentId': 'v1',
                  'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
                  'metadata': {
                    'lockupMetadataViewModel': {
                      'title': {'content': 'Coldplay - Yellow (Official Video)'},
                      'metadata': {
                        'text': {'content': 'Coldplay'},
                      },
                    },
                  },
                },
              },
            ],
            'metadata': {
              'playlistMetadataRenderer': {'title': 'Old favourites'},
            },
          })};</script>';
      final list = await answering({'/playlist?list=PL1': page})
          .read('https://music.youtube.com/playlist?list=PL1&si=x');
      expect((list.title, list.source), ('Old favourites', 'YouTube Music'));
      final one = list.items.single;
      expect((one.title, one.credit, one.url), ('Yellow', 'Coldplay', 'https://music.youtube.com/watch?v=v1'));
    });

    test('video titles are understood', () {
      Described video(String title, [String? channel]) => LinkReader.describeVideo(title, channel);
      final queen = video('Queen – Bohemian Rhapsody (Official Video Remastered)', 'Queen Official');
      expect((queen.title, queen.credit), ('Bohemian Rhapsody', 'Queen'));
      final flipped = video('BELLAKEO (Video Oficial) - Peso Pluma, Anitta', 'Peso Pluma');
      expect([flipped.title, ...flipped.artists], ['BELLAKEO', 'Peso Pluma', 'Anitta']);
      final topic = video('Yellow', 'Coldplay - Topic');
      expect((topic.title, topic.credit), ('Yellow', 'Coldplay'));
      final film = video('Kesariya - Brahmāstra | Ranbir Kapoor | Pritam | Arijit Singh', 'Sony Music India');
      expect(film.title, 'Kesariya');
      expect(film.hints, containsAll(['Pritam', 'Arijit Singh']));
      expect(video('Artist - Song [Official Audio]', 'x').title, 'Song');
    });

    test('pages of other services describe themselves', () {
      Described? page(String title, {String type = 'music.song', String about = ''}) => LinkReader.describePage(
        WebPage(
          '<meta property="og:title" content="$title"><meta property="og:type" content="$type">'
          '<meta content="$about" property="og:description">',
        ),
        'https://example.com',
      );
      expect(page('Kesariya - Song by Pritam, Arijit Singh | JioSaavn')!.artists, ['Pritam', 'Arijit Singh']);
      expect(page('Michael Jackson - Billie Jean')!.title, 'Billie Jean');
      expect(page('In Rainbows, by Radiohead', type: 'album')!.type, ItemType.album);
      expect(page('Queen – Bohemian Rhapsody Lyrics | Genius Lyrics')!.credit, 'Queen');
      expect(page('Just a website', type: 'website'), isNull);
    });

    test('the words around a link help when the page says nothing', () async {
      final reader = answering({'amazon': '<html></html>'});
      final named = (await reader.read('Listen to Kesariya on Amazon Music https://music.amazon.in/albums/B0'))
          .items
          .single;
      expect((named.title, named.credit), ('Kesariya', ''));
      final both = (await reader.read('“Yellow” by Coldplay https://music.amazon.in/albums/B0')).items.single;
      expect((both.title, both.credit), ('Yellow', 'Coldplay'));
      await expectLater(reader.read('https://music.amazon.in/albums/B0'), throwsA(isA<LinkException>()));
    });
  });

  group('files', () {
    List<DescribedList> read(String name, String text) => FileReader().read(name, bytes(text)).lists;

    test('Exportify', () {
      final list = read(
        'road_trip.csv',
        '\ufeff"Track URI","Track Name","Album Name","Artist Name(s)","Release Date","Duration (ms)","ISRC"\r\n'
            '"spotify:track:1lhLZGDYPwXeOjfpxMWtQZ","Yes, ""quoted""","An, album","Simon;Garfunkel","1970-01-26","296000","USSM17000001"\r\n',
      ).single;
      final one = list.items.single;
      expect(list.title, 'road trip');
      expect([one.title, one.album, ...one.artists], ['Yes, "quoted"', 'An, album', 'Simon', 'Garfunkel']);
      expect((one.lengthMs, one.isrc, one.date), (296000, 'USSM17000001', '1970-01-26'));
      expect(one.url, 'https://open.spotify.com/track/1lhLZGDYPwXeOjfpxMWtQZ');
    });

    test('a transfer service with several playlists in one table', () {
      final lists = read(
        'My Playlists.csv',
        'Track name,Artist name,Album,Playlist name,Type,ISRC,Spotify - id\n'
            'Yellow,Coldplay,Parachutes,Calm,Playlist,GBAYE0000351,3AJwUDP919kvQ9QcozQPxg\n'
            'Clocks,Coldplay,,Piano,Playlist,,\n',
      );
      expect([for (final l in lists) l.title], ['Calm', 'Piano']);
      expect(lists.first.items.single.url, 'https://open.spotify.com/track/3AJwUDP919kvQ9QcozQPxg');
    });

    test('YouTube Music and YouTube from Google Takeout', () {
      final songs = read(
        'music library songs.csv',
        'Video ID,Song Title,Album Title,Artist Name 1,Artist Name 2\nabc,Yellow,Parachutes,Coldplay,\n',
      ).single.items.single;
      expect([songs.title, ...songs.artists, songs.url], ['Yellow', 'Coldplay', 'https://www.youtube.com/watch?v=abc']);
      final playlist = read(
        'Mix-videos.csv',
        'Video ID,Playlist Video Creation Timestamp\nabc,2024-01-01\nxyz,2024-01-02\n',
      );
      expect(
        [for (final one in playlist.single.items) one.url],
        ['https://www.youtube.com/watch?v=abc', 'https://www.youtube.com/watch?v=xyz'],
      );
    });

    test('IMDb, and the movies in a table from Melora', () {
      final imdb = read(
        'ratings.csv',
        'Const,Your Rating,Date Rated,Title,Original Title,URL,Title Type,IMDb Rating,Runtime (mins),Year,Genres,'
            'Num Votes,Release Date,Directors\n'
            'tt1160419,8,2022-01-01,Dune: Part One,Dune: Part One,https://www.imdb.com/title/tt1160419/,Movie,8.0,155,'
            '2021,"Action, Drama",900000,2021-09-03,Denis Villeneuve\n'
            'tt7366338,10,2022-01-01,Chernobyl,Chernobyl,https://www.imdb.com/title/tt7366338/,TV Mini Series,9.3,330,'
            '2019,Drama,900000,2019-05-06,Johan Renck\n'
            'tt0000012,5,2022-01-01,A Trip,A Trip,https://www.imdb.com/title/tt0000012/,Short,7.4,1,1896,Short,9,'
            '1896-01-25,\n',
      ).single.items;
      expect(
        [for (final one in imdb) (one.type, one.title, one.date, one.credit, one.mbid)],
        [
          (ItemType.movie, 'Dune: Part One', '2021-09-03', 'Denis Villeneuve', TitleDb.imdb.idFor(1160419)),
          (ItemType.show, 'Chernobyl', '2019-05-06', 'Johan Renck', TitleDb.imdb.idFor(7366338)),
          (ItemType.movie, 'A Trip', '1896-01-25', '', TitleDb.imdb.idFor(12)),
        ],
      );
      final own = read(
        'Weekend.csv',
        '\ufeffType,Title,Artist,Album,Year,Length,Rating,Tags,Genres,Notes,Added,Page,Want to watch,Watched on\r\n'
            'Song,Yellow,Coldplay,Parachutes,2000,4:26,,,,,2026-12-31,https://musicbrainz.org/recording/x,,\r\n'
            'TV show,Dark,Netflix,,2017,56:00,,,,,2026-12-31,https://www.tvmaze.com/shows/17861,Yes,\r\n'
            'Movie,Our holidays,,,2019,1:30:00,,,,,2026-12-31,,,2026-12-31\r\n',
      ).single.items;
      expect(
        [for (final one in own) (one.type, one.asEntity().fullName, one.mbid, one.url)],
        [
          (ItemType.song, 'Coldplay - Yellow', null, null),
          (ItemType.show, 'Dark (2017)', TitleDb.tvmaze.idFor(17861), null),
          (ItemType.movie, 'Our holidays (2019)', null, null),
        ],
      );
    });

    test('iTunes, as text in UTF-16', () {
      const text = 'Name\tArtist\tComposer\tAlbum\tTime\nJóga\tBjörk\t\tHomogenic\t305\n';
      final utf16 = Uint8List.fromList([
        0xff,
        0xfe,
        for (final c in text.codeUnits) ...[c & 255, c >> 8],
      ]);
      final one = FileReader().read('Playlist.txt', utf16).lists.single.items.single;
      expect((one.title, one.credit, one.album, one.lengthMs), ('Jóga', 'Björk', 'Homogenic', 305000));
    });

    test('iTunes, as a library', () {
      final lists = read('Library.xml', '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple Computer//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Tracks</key><dict>
<key>10</key><dict><key>Track ID</key><integer>10</integer><key>Name</key><string>Rock &amp; Roll</string><key>Artist</key><string>Led Zeppelin</string><key>Total Time</key><integer>220000</integer><key>Year</key><integer>1971</integer></dict>
<key>11</key><dict><key>Track ID</key><integer>11</integer><key>Name</key><string>Yellow</string><key>Artist</key><string>Coldplay</string></dict>
</dict><key>Playlists</key><array>
<dict><key>Name</key><string>Library</string><key>Master</key><true/><key>Playlist Items</key><array/></dict>
<dict><key>Name</key><string>Loud</string><key>Playlist Items</key><array><dict><key>Track ID</key><integer>10</integer></dict></array></dict>
</array></dict></plist>''');
      expect([for (final l in lists) (l.title, l.items.length)], [('Loud', 1), ('All songs', 2)]);
      final one = lists.first.items.single;
      expect((one.title, one.lengthMs, one.date), ('Rock & Roll', 220000, '1971'));
    });

    test('Spotify’s own data', () {
      final playlists = read(
        'Playlist1.json',
        jsonEncode({
          'playlists': [
            {
              'name': 'Gym',
              'items': [
                {
                  'track': {
                    'trackName': 'Stronger',
                    'artistName': 'Kanye West',
                    'albumName': 'Graduation',
                    'trackUri': 'spotify:track:4fzsfWzRhPawzqhX8Qt9F3',
                  },
                },
                {'track': null},
              ],
            },
          ],
        }),
      );
      expect((playlists.single.title, playlists.single.items.single.title), ('Gym', 'Stronger'));
      final library = read(
        'YourLibrary.json',
        jsonEncode({
          'tracks': [
            {
              'artist': 'Coldplay',
              'album': 'Parachutes',
              'track': 'Yellow',
              'uri': 'spotify:track:3AJwUDP919kvQ9QcozQPxg',
            },
          ],
          'albums': [
            {'artist': 'Queen', 'album': 'Jazz', 'uri': 'spotify:album:1'},
          ],
          'artists': [
            {'name': 'Björk', 'uri': 'spotify:artist:1'},
          ],
        }),
      );
      expect([for (final l in library) l.items.single.type], ItemType.music);
      final plays = read(
        'StreamingHistory_music_0.json',
        jsonEncode([
          {'endTime': '2024-01-01', 'artistName': 'A', 'trackName': 'Once', 'msPlayed': 1000},
          {'endTime': '2024-01-01', 'artistName': 'B', 'trackName': 'Often', 'msPlayed': 900},
          {'endTime': '2024-01-02', 'artistName': 'B', 'trackName': 'Often', 'msPlayed': 900},
        ]),
      ).single;
      expect([plays.title, for (final one in plays.items) one.title], ['Most played', 'Often', 'Once']);
    });

    test('playlist files', () {
      final m3u = read(
        'x.m3u8',
        '#EXTM3U\n#PLAYLIST:Mix\n#EXTINF:269,Coldplay - Yellow\nyellow.mp3\nMusic/Queen/Jazz/03 - Bicycle Race.flac\n',
      ).single;
      expect(m3u.title, 'Mix');
      expect((m3u.items[0].title, m3u.items[0].credit, m3u.items[0].lengthMs), ('Yellow', 'Coldplay', 269000));
      expect([m3u.items[1].title, ...m3u.items[1].hints], ['Bicycle Race', 'Jazz', 'Queen']);
      final xspf = read(
        'x.xspf',
        '''<playlist version="1" xmlns="http://xspf.org/ns/0/"><title>Mix</title><trackList><track>
        <title>Yellow</title><creator>Coldplay</creator><duration>269000</duration>
        <identifier>https://musicbrainz.org/recording/b1a9c0e9-d987-4042-ae91-78d6a3267d69</identifier></track></trackList></playlist>''',
      ).single;
      expect(
        (xspf.title, xspf.items.single.credit, xspf.items.single.mbid),
        ('Mix', 'Coldplay', 'b1a9c0e9-d987-4042-ae91-78d6a3267d69'),
      );
      final pls = read(
        'x.pls',
        '[playlist]\nFile1=a.mp3\nTitle1=Coldplay - Yellow\nLength1=269\nNumberOfEntries=1\n',
      ).single;
      expect(pls.items.single.lengthMs, 269000);
      final wpl = read(
        'x.wpl',
        r'<?wpl version="1.0"?><smil><head><title>Mix</title></head><body><seq><media src="..\Coldplay\Parachutes\05 Yellow.mp3"/></seq></body></smil>',
      ).single;
      expect((wpl.title, wpl.items.single.title), ('Mix', 'Yellow'));
    });

    test('lines of text and of links', () {
      final lines = FileReader().fromLines(
        '1. Coldplay - Yellow (4:29)\nhttps://open.spotify.com/track/1lhLZGDYPwXeOjfpxMWtQZ?si=1\nQueen - Jazz\n',
      );
      expect([for (final one in lines.items) one.title], ['Yellow', '', 'Jazz']);
      expect(lines.items[1].url, 'https://open.spotify.com/track/1lhLZGDYPwXeOjfpxMWtQZ');
    });

    test('lines with movies, where only brackets make a year of a number', () {
      final lines = FileReader().fromLines(
        '1. Dune (2021)\n2. Blade Runner 2049\n1917 (2019)\n3 Idiots\n12 Angry Men (1957)\n'
        '2001: A Space Odyssey\nMission: Impossible - Fallout\n',
        type: ItemType.movie,
      );
      expect(
        [for (final one in lines.items) (one.title, one.date, one.credit)],
        const [
          ('Dune', '2021', ''),
          ('Blade Runner 2049', null, ''),
          ('1917', '2019', ''),
          ('3 Idiots', null, ''),
          ('12 Angry Men', '1957', ''),
          ('2001: A Space Odyssey', null, ''),
          ('Mission: Impossible - Fallout', null, ''),
        ],
      );
      // Saved by hand, movies of the same name are still two.
      final both = FileReader().fromLines('Dune (1984)\nDune (2021)', type: ItemType.movie).items;
      expect({for (final one in both) one.asEntity().key}, hasLength(2));
      expect(both.first.asEntity().fullName, 'Dune (1984)');
    });

    test('a zip with everything in it', () {
      final json = bytes(
        jsonEncode({
          'playlists': [
            {
              'name': 'Gym',
              'items': [
                {
                  'track': {'trackName': 'Stronger', 'artistName': 'Kanye West'},
                },
              ],
            },
          ],
        }),
      );
      final lists = FileReader()
          .read('my_spotify_data.zip', zip({'Spotify/Playlist1.json': json, 'Spotify/Read_Me.pdf': bytes('x')}))
          .lists;
      expect((lists.single.title, lists.single.items.single.title), ('Gym', 'Stronger'));
    });

    test('something else is refused with a reason', () {
      expect(() => read('photo.json', '{"a": 1}'), throwsFormatException);
      expect(() => read('page.html', '<html><body>hi</body></html>'), throwsFormatException);
    });
  });

  test('an import from start to end', () async {
    final db = MeloraDatabase.memory();
    final library = Library(RecordStore(db));
    const known = 'b1a9c0e9-d987-4042-ae91-78d6a3267d69', other = '5c2d3e4f-0000-4000-8000-000000000001';
    Map<String, Object?> recording(String id, String title, String artist, int ms) => {
      'id': id,
      'title': title,
      'length': ms,
      'artist-credit': [
        {
          'name': artist,
          'artist': {'id': '00000000-0000-4000-8000-0000000000aa', 'name': artist},
        },
      ],
    };
    final asked = <String>[];
    final catalog = Catalog(
      ApiClient(
        db,
        retryDelay: const Duration(milliseconds: 1),
        client: MockClient((request) async {
          final query = request.url.queryParameters['query'] ?? request.url.path;
          asked.add(query);
          Object answer = {'recordings': <Object>[]};
          if (request.url.path.endsWith('/url')) {
            answer = {
              'urls': [
                {
                  'resource': 'https://open.spotify.com/track/3AJwUDP919kvQ9QcozQPxg',
                  'relations': [
                    {
                      'recording': {'id': known},
                    },
                  ],
                },
              ],
            };
          } else if (query.startsWith('rid:')) {
            answer = {
              'recordings': [recording(known, 'Yellow', 'Coldplay', 266000)],
            };
          } else if (query.contains('Dreams')) {
            answer = {
              'recordings': [recording(other, 'Dreams', 'Fleetwood Mac', 257000)],
            };
          }
          return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
        }),
      ),
    );
    final job = ImportJob(
      [
        const DescribedList(
          [
            Described(
              title: 'Yellow',
              artists: ['Coldplay'],
              lengthMs: 266000,
              url: 'https://open.spotify.com/track/3AJwUDP919kvQ9QcozQPxg',
            ),
            Described(
              title: 'Dreams',
              artists: ['Fleetwood Mac'],
              lengthMs: 257800,
              url: 'https://open.spotify.com/track/0ofHAoxe9vBkTCp2UQIavz',
            ),
            Described(
              title: 'Made at home',
              artists: ['Nobody'],
              url: 'https://open.spotify.com/track/1lhLZGDYPwXeOjfpxMWtQZ',
            ),
            Described(title: 'Just a remark in the list'),
          ],
          title: 'Mix',
          url: 'https://open.spotify.com/playlist/x',
        ),
      ],
      matcher: MusicMatcher(catalog),
      links: LinkReader(client: MockClient((_) async => http.Response('', 404))),
    );
    await job.run();
    expect(
      [for (final row in job.rows) row.certainty],
      [Certainty.sure, Certainty.sure, Certainty.asWritten, Certainty.asWritten],
    );
    expect([for (final row in job.rows) row.include], [true, true, true, false]);
    final saved = job.save(library, makeSets: true);
    final keys = saved.keys, set = saved.sets.single;
    expect([for (final item in library.itemsIn(set)) item.title], ['Yellow', 'Dreams', 'Made at home']);
    // The link it came with is kept, so it opens exactly there.
    expect(library.item(keys[1])!.entity.links['spotify'], 'https://open.spotify.com/track/0ofHAoxe9vBkTCp2UQIavz');
    expect(library.item(keys[2])!.entity.manual, isTrue);
    expect(library.set(set.id)!.link, 'https://open.spotify.com/playlist/x');
    // Importing it again changes nothing.
    final again = ImportJob(job.lists, matcher: job.matcher, links: job.links);
    await again.run();
    expect(again.save(library).keys, keys);
    expect(library.length, 3);
    expect(asked.where((q) => q.contains('Yellow')), isEmpty, reason: 'known by its link, so never searched for');
  });

  test('an import of movies and shows', () async {
    final db = MeloraDatabase.memory(), library = Library(RecordStore(db));
    const dark = {
      'id': 17861,
      'name': 'Dark',
      'premiered': '2017-12-01',
      'externals': {'imdb': 'tt5753856'},
    };
    Map<String, Object?> film(int place, String title, String item) => {
      'index': place,
      'title': title,
      'pageprops': {'wikibase_item': item},
    };
    final catalog = Catalog(
      ApiClient(
        db,
        retryDelay: const Duration(milliseconds: 1),
        client: MockClient((request) async {
          final asked = request.url.queryParameters;
          if (asked['srsearch']?.contains('tt8888888') ?? false) return http.Response('', 500);
          final Object? answer = switch ((request.url.host, request.url.path)) {
            ('api.tvmaze.com', '/lookup/shows') when asked['imdb'] == 'tt5753856' => dark,
            ('api.tvmaze.com', '/shows/17861') => dark,
            ('api.tvmaze.com', '/search/shows') => [
              if (asked['q'] == 'Dark') {'score': 1, 'show': dark},
            ],
            ('en.wikipedia.org', _) => {
              'query': {
                'pages': [
                  if (asked['gsrsearch']!.endsWith(' Dune')) ...[
                    film(1, 'Dune (1984 film)', 'Q114819'),
                    film(2, 'Dune: Part Two', 'Q109228991'),
                    film(3, 'Dune (2021 film)', 'Q60834962'),
                  ],
                ],
              },
            },
            ('www.wikidata.org', _) => const <String, Object?>{},
            _ => null,
          };
          return http.Response(answer == null ? '' : jsonEncode(answer), answer == null ? 404 : 200);
        }),
      ),
    );
    final files = FileReader();
    final job = ImportJob(
      [
        files.fromLines(
          'Dune (2021)\nhttps://www.imdb.com/title/tt5753856/\nhttps://www.imdb.com/title/tt9999999/\nNobody Knows It\n',
          type: ItemType.movie,
        ),
        files.fromLines('Dark 2017', type: ItemType.show),
        // Out of a shared code, where only the ids are.
        DescribedList([
          Described(type: ItemType.movie, title: '', mbid: TitleDb.imdb.idFor(9999999)),
          const Described(title: '', mbid: 'b1a9c0e9-d987-4042-ae91-78d6a3267d69'),
          Described(type: ItemType.movie, title: '', mbid: TitleDb.imdb.idFor(8888888)),
          const Described(type: ItemType.movie, title: 'Our holidays'),
        ]),
      ],
      matcher: MusicMatcher(catalog),
      links: LinkReader(client: MockClient((_) async => http.Response('', 404))),
    );
    await job.run();
    expect(
      [for (final row in job.rows) (row.entity?.fullName, row.certainty, row.include)],
      const [
        ('Dune (2021)', Certainty.sure, true),
        // The link was of a show, which nobody could know before.
        ('Dark (2017)', Certainty.sure, true),
        (null, Certainty.asWritten, false),
        ('Nobody Knows It', Certainty.asWritten, false),
        ('Dark (2017)', Certainty.sure, true),
        (null, Certainty.asWritten, false),
        (null, Certainty.asWritten, false),
        (null, Certainty.asWritten, false),
        ('Our holidays', Certainty.asWritten, true),
      ],
    );
    expect(
      [for (final row in job.rows) row.problem],
      [
        ...[null, null, TitleCatalog.unknown.message, null, null],
        ...[TitleCatalog.unknown.message, contains('no longer'), startsWith('Wikipedia had a problem'), null],
      ],
    );
    expect(job.save(library).keys, [
      'movie:${TitleDb.wikidata.idFor(60834962)}',
      'tv:${TitleDb.imdb.idFor(5753856)}',
      job.rows.last.entity!.key,
    ]);
    catalog.close();
    db.close();
  });
}

/// A small archive, compressed the usual way.
Uint8List zip(Map<String, Uint8List> files) {
  final out = BytesBuilder(), index = BytesBuilder();
  List<int> n(int value, int size) => [for (var i = 0; i < size; i++) value >> (8 * i) & 255];
  files.forEach((name, content) {
    final path = utf8.encode(name), packed = ZLibEncoder(raw: true).convert(content);
    final facts = [
      ...n(20, 2),
      ...n(0, 2),
      ...n(8, 2),
      ...n(0, 4),
      ...n(0, 4),
      ...n(packed.length, 4),
      ...n(content.length, 4),
      ...n(path.length, 2),
    ];
    index
      ..add([
        ...n(0x02014b50, 4),
        ...n(20, 2),
        ...facts,
        ...n(0, 2),
        ...n(0, 2),
        ...n(0, 2),
        ...n(0, 2),
        ...n(0, 4),
        ...n(out.length, 4),
      ])
      ..add(path);
    out
      ..add([...n(0x04034b50, 4), ...facts, ...n(0, 2)])
      ..add(path)
      ..add(packed);
  });
  final start = out.length, entries = index.toBytes();
  out
    ..add(entries)
    ..add([
      ...n(0x06054b50, 4),
      ...n(0, 4),
      ...n(files.length, 2),
      ...n(files.length, 2),
      ...n(entries.length, 4),
      ...n(start, 4),
      ...n(0, 2),
    ]);
  return out.toBytes();
}
