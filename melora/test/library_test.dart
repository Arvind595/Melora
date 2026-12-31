import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/core/format.dart';
import 'package:melora/core/hybrid_clock.dart';
import 'package:melora/core/ids.dart';
import 'package:melora/core/text.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/exporters.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';
import 'package:melora/players/services.dart';

import 'support/device.dart' show TestClock, song;

const bohemian = Song(
  mbid: 'b1a9c0e9-d987-4042-ae91-78d6a3267d69',
  title: 'Bohemian Rhapsody',
  credit: 'Queen',
  artists: [ArtistRef('0383dadf-2a4e-4d10-a46a-e9e041da8eb3', 'Queen')],
  album: 'A Night at the Opera',
  albumMbid: 'f8e4c5c4-2d2c-3b54-9b36-2ef6e3b3e8ad',
  date: '1975-10-31',
  lengthMs: 354320,
  genres: ['rock'],
);

void main() {
  late MeloraDatabase db;
  late RecordStore records;
  late Library library;

  setUp(() {
    db = MeloraDatabase.memory();
    records = RecordStore(db, wallMillis: TestClock().call);
    library = Library(records);
  });
  tearDown(() => db.close());

  group('text', () {
    test('normalises accents and punctuation but keeps other scripts whole', () {
      expect(normalize('Beyoncé — Halo!'), 'beyonce halo');
      expect(normalize("Don't Stop Me Now"), 'dont stop me now');
      expect(normalize('Simon & Garfunkel'), 'simon and garfunkel');
      expect(normalize('Sigur Rós, Mø, Björk, Łona'), 'sigur ros mo bjork lona');
      expect(normalize('e\u0301te\u0301 ＡＢＣ'), 'ete abc');
      expect(normalize('கண்ணான கண்ணே'), 'கண்ணான கண்ணே');
      expect(normalize('तुम ही हो'), 'तुम ही हो');
      expect(normalize('宇多田ヒカル'), '宇多田ヒカル');
    });

    test('matches words in any order and measures similarity', () {
      expect(matchesQuery('Bohemian Rhapsody Queen A Night at the Opera', 'queen opera'), isTrue);
      expect(matchesQuery('Bohemian Rhapsody Queen', 'queen bowie'), isFalse);
      expect(matchesQuery('anything', '  '), isTrue);
      expect(similarity('Bohemian Rhapsody', 'bohemian rhapsody'), 1);
      expect(similarity('Bohemian Rhapsody', 'Bohemian Rapsody'), greaterThan(0.85));
      expect(similarity('Bohemian Rhapsody', 'Under Pressure'), lessThan(0.3));
    });

    test('strips edition noise only', () {
      expect(baseTitle('Bohemian Rhapsody (Remastered 2011)'), 'Bohemian Rhapsody');
      expect(baseTitle('Heroes - 2017 Remaster'), 'Heroes');
      expect(baseTitle('Kun Faya Kun (From "Rockstar")'), 'Kun Faya Kun (From "Rockstar")');
      expect(baseTitle('Hey Jude - Take 2'), 'Hey Jude - Take 2');
    });

    test('reads pasted lists', () {
      final lines = parseImportText(
        '# mine\n1. Queen - Bohemian Rhapsody (5:55)\n- A.R. Rahman – Jai Ho\nColdplay\tYellow\n\nJust A Title 3:20',
      );
      expect(lines.map((l) => (l.artist, l.title)), [
        ('Queen', 'Bohemian Rhapsody'),
        ('A.R. Rahman', 'Jai Ho'),
        ('Coldplay', 'Yellow'),
        (null, 'Just A Title'),
      ]);
      expect(parseImportText('Yellow - Coldplay', order: LineOrder.titleArtist).single.artist, 'Coldplay');
      expect(parseImportText('1. First - Second\n• Artist 4:20', order: null).map((l) => l.title), [
        'First - Second',
        'Artist 4:20',
      ]);
      expect(parseSmartQuery('jay-z').artist, isNull);
    });

    test('makes monograms', () {
      expect(monogram('The Beatles'), 'B');
      expect(monogram('A Night at the Opera'), 'NA');
      expect(monogram('(What’s the Story) Morning Glory?'), 'MG');
      expect(monogram('…'), '♪');
    });

    test('formats numbers, times and dates', () {
      expect([formatDuration(354320), formatDuration(3725000), formatDuration(null)], ['5:54', '1:02:05', '']);
      expect(
        [formatTotalDuration(43 * 60000), formatTotalDuration(72 * 60000), formatTotalDuration(7200000)],
        ['43 min', '1 hr 12 min', '2 hr'],
      );
      expect(
        [formatDate('1975-10-31'), formatDate('1975-10'), formatDate('1975'), formatDate('1975-99')],
        ['31 Oct 1975', 'Oct 1975', '1975', '1975'],
      );
      expect(
        [formatNumber(1234567), formatCompact(1234567), formatCompact(999), formatCompact(2000)],
        ['1,234,567', '1.2M', '999', '2K'],
      );
      final now = DateTime(2026, 12, 25, 12);
      String ago(Duration d) => relativeTime(now.subtract(d).millisecondsSinceEpoch, now: now);
      expect(
        [
          ago(const Duration(seconds: 5)),
          ago(const Duration(hours: 1)),
          ago(const Duration(days: 1)),
          ago(const Duration(days: 15)),
        ],
        ['just now', '1 hour ago', 'yesterday', '2 weeks ago'],
      );
      expect(safeFileName('Chill / Late: night?'), 'Chill Late night');
      expect(safeFileName('கண்ணே 2026'), 'கண்ணே 2026');
      expect(safeFileName('///'), 'melora-set');
    });
  });

  test('clock stamps sort as text, never repeat and never go back', () {
    var wall = 1000;
    final clock = HybridClock(node: 'aaaaaa', wallMillis: () => wall);
    final stamps = [for (var i = 0; i < 50000; i++) clock.tick()];
    wall = 10;
    stamps.add(clock.tick());
    expect([...stamps]..sort(), stamps);
    expect(stamps.toSet(), hasLength(stamps.length));
    final ahead = HybridClock(node: 'bbbbbb', wallMillis: () => 99999999).tick();
    clock.observe(ahead);
    expect(clock.tick().compareTo(ahead), greaterThan(0));
    clock.observe('nonsense');
  });

  group('library', () {
    test('saves with tags and survives a restart', () {
      final item = library.save(bohemian, tags: [' Road Trip ', 'road trip']);
      library
        ..rate(item.key, 9)
        ..setNotes(item.key, 'Wembley');
      final reopened = Library(RecordStore(db));
      final copy = reopened.item(item.key)!;
      expect(
        [copy.tags, copy.rating, copy.notes, copy.entity.toJson()],
        [
          ['road trip'],
          5,
          'Wembley',
          bohemian.toJson(),
        ],
      );
    });

    test('keeps richer details and user edits when saved again', () {
      final key = library.save(bohemian).key;
      library.setNotes(key, 'Mine');
      library.save(Song(mbid: bohemian.mbid, title: bohemian.title, credit: 'Queen', isrcs: const ['X']));
      final entity = library.item(key)!.entity as Song;
      expect(
        [entity.album, entity.genres, entity.isrcs, library.item(key)!.notes],
        [
          'A Night at the Opera',
          ['rock'],
          ['X'],
          'Mine',
        ],
      );
    });

    test('undo keeps edits made since', () {
      final [a, b, c] = library.saveAll([song(1), song(2), song(3)]);
      final set = library.createSet('Original', itemKeys: [a, b]);
      final removal = library.remove([a]);
      library
        ..addToSet(set.id, [c])
        ..updateSet(set.id, name: 'Renamed');
      library.save(song(1), tags: ['new']);
      library.restore(removal);
      expect(library.item(a)!.tags, ['new']);
      expect(
        [library.set(set.id)!.name, library.set(set.id)!.itemKeys],
        [
          'Renamed',
          [a, b, c],
        ],
      );
    });

    test('orders sets exactly, even after hundreds of moves into one gap', () {
      final keys = library.saveAll([for (var i = 0; i < 6; i++) song(i)]);
      final id = library.createSet('S', itemKeys: keys).id;
      final expected = [...keys];
      for (var i = 0; i < 300; i++) {
        final from = i.isEven ? 5 : 2;
        const to = 1;
        library.moveInSet(id, from, to);
        expected.insert(to, expected.removeAt(from));
        expect(library.set(id)!.itemKeys, expected);
      }
      expect(library.addToSet(id, [keys.first]), 0);
      expect(library.toggleInSet(id, keys.first), isFalse);
      expect(library.set(id)!.itemKeys, isNot(contains(keys.first)));
    });

    test('renames, merges and deletes tags everywhere', () {
      final [a, b] = library.saveAll([song(1), song(2)], tags: ['classic']);
      library.addTags([a], ['rock']);
      expect(library.renameTag('classic', 'Rock'), 2);
      expect(
        [library.item(a)!.tags, library.item(b)!.tags],
        [
          ['rock'],
          ['rock'],
        ],
      );
      expect(library.tags, [(tag: 'rock', count: 2)]);
      expect(library.deleteTag('rock'), 2);
      expect(library.tags, isEmpty);
    });

    test('mood sets are added once', () {
      library.createSet('chill');
      expect(library.createMoodSets(), 7);
      expect(library.createMoodSets(), 0);
      expect(library.groupedSets.map((g) => g.group), ['Mood', '']);
    });

    test('finds the saved version behind a merged search result', () {
      final saved = library.save(song(2));
      expect(library.savedVersionOf(song(1).copyWith(versionIds: [song(1).mbid, song(2).mbid])), saved);
      expect(library.savedVersionOf(song(3)), isNull);
    });

    test('failed writes change nothing', () {
      library.save(song(1));
      final revision = records.revision;
      db.raw.execute('DROP TABLE records');
      expect(() => library.save(song(2)), throwsA(anything));
      expect([library.length, records.revision], [1, revision]);
    });
  });

  group('backups', () {
    test('round-trip everything', () {
      final [a, b] = library.saveAll([bohemian, song(2)], tags: ['fav']);
      library
        ..rate(a, 4)
        ..setCustomLinks(a, const [CustomLink(url: 'https://youtu.be/x', label: 'Live')])
        ..createSet('Mine', group: 'mood', description: 'd', itemKeys: [b, a]);
      final text = Backup.ofLibrary(library);
      final other = Library(RecordStore(MeloraDatabase.memory()));
      final backup = Backup.parse(text);
      expect(backup.skipped, 0);
      expect(other.importAll(backup.items, backup.sets).added, 2);
      expect(other.sets.single.itemKeys, [b, a]);
      expect(other.sets.single.group, 'Mood');
      final copy = other.item(a)!;
      expect(
        [copy.rating, copy.tags, copy.customLinks.single.label, copy.addedAt],
        [
          4,
          ['fav'],
          'Live',
          library.item(a)!.addedAt,
        ],
      );
      expect(jsonDecode(text), containsPair('format', 'melora-backup'));
    });

    test('read files from the native Android app', () {
      final backup = Backup.parse(
        jsonEncode({
          'format': 'melora-native',
          'version': 1,
          'items': [
            {
              'mbid': bohemian.mbid,
              'key': bohemian.key,
              'type': 'recording',
              'title': 'Bohemian Rhapsody',
              'artistCredit': 'Queen',
              'album': '',
              'albumMbid': '',
              'date': '',
              'lengthMs': 0,
              'tags': ['A', 'a'],
              'notes': 'n',
              'link': 'https://open.spotify.com/track/1',
              'rating': 7,
              'manual': true,
              'addedAt': 5,
            },
          ],
          'lists': [
            {
              'id': 'x',
              'name': 'Chill',
              'group': 'Mood',
              'description': '',
              'color': -3427585,
              'itemKeys': [bohemian.key],
            },
          ],
        }),
      );
      final item = backup.items.single;
      expect(
        [item.tags, item.rating, item.customLinks.single.url, item.addedAt],
        [
          ['a'],
          5,
          'https://open.spotify.com/track/1',
          5,
        ],
      );
      expect((item.entity as Song).album, isNull);
      expect(item.entity.manual, isTrue);
      expect(backup.sets.single.color, 0xffcbb2ff);
    });

    test('merge by most recent edit and combine tags', () {
      final a = library.save(bohemian, tags: ['local']);
      library.setNotes(a.key, 'local note');
      final current = library.item(a.key)!;
      LibraryItem remote(int updated, String notes) => LibraryItem(
        entity: bohemian,
        addedAt: a.addedAt - 5,
        updatedAt: updated,
        tags: const ['remote'],
        notes: notes,
      );
      library.importAll([remote(current.updatedAt - 1, 'older')], const []);
      expect(library.item(a.key)!.notes, 'local note');
      final summary = library.importAll([remote(current.updatedAt + 1000000, 'newer')], const []);
      expect(
        [summary.updated, library.item(a.key)!.notes, library.item(a.key)!.tags],
        [
          1,
          'newer',
          ['local', 'remote'],
        ],
      );
      expect(library.importAll([remote(0, '')], const []).unchanged, 1);
    });

    test('replace makes the backup the whole library', () {
      library.save(song(1));
      final backup = Backup.parse(Backup.ofLibrary(library));
      final extra = library.save(song(2)).key;
      library.createSet('Extra', itemKeys: [extra]);
      library.importAll(backup.items, backup.sets, replace: true);
      expect([library.length, library.sets.length], [1, 0]);
    });

    test('turn away foreign files and skip broken entries', () {
      for (final text in [
        'nope',
        '[]',
        '{"format":"other"}',
        '{"format":"melora-backup","version":9}',
        '{"format":"melora-backup","version":1}',
      ]) {
        expect(() => Backup.parse(text), throwsFormatException, reason: text);
      }
      final backup = Backup.parse(
        jsonEncode({
          'format': 'melora-backup',
          'version': 1,
          'items': [
            {'type': 'recording', 'mbid': 'not-an-id', 'title': 'x'},
            {
              ...bohemian.toJson(),
              'rating': 3,
              'links': {'spotify': 'javascript:alert(1)', 'youtube': 'https://youtu.be/x'},
            },
          ],
          'lists': [
            {
              'id': 'l',
              'name': 'ok',
              'itemKeys': ['a', 'a', 3],
            },
            {'id': 'bad', 'name': 'no entries'},
          ],
        }),
      );
      expect(
        [backup.skipped, backup.items.single.entity.links, backup.sets.single.itemKeys],
        [
          2,
          {'youtube': 'https://youtu.be/x'},
          ['a'],
        ],
      );
    });
  });

  group('services', () {
    final settings = Settings.fromJson(const {
      'region': 'in',
      'defaultService': 'youtube-music',
      'services': [
        {'id': 'spotify'},
        {'id': 'youtube-music'},
        {'id': 'deezer', 'enabled': false},
      ],
    });

    test('recognise links, preferring YouTube Music over YouTube', () {
      expect(serviceIdForUrl('https://music.youtube.com/watch?v=x'), 'youtube-music');
      expect(serviceIdForUrl('https://youtu.be/x'), 'youtube');
      expect(serviceIdForUrl('https://music.amazon.co.uk/albums/x'), 'amazon-music');
      expect(serviceIdForUrl('https://artist.bandcamp.com/album/x'), 'bandcamp');
      expect(serviceIdForUrl('https://notspotify.com/x'), isNull);
      expect(serviceIdForUrl('not a url'), isNull);
    });

    test('build searches, prefer exact links and respect the order', () {
      final links = linksFor(bohemian, settings.links, players: true);
      expect(links.take(2).map((l) => l.service.id), ['spotify', 'youtube-music']);
      expect(links.map((l) => l.service.id), isNot(contains('deezer')));
      expect(links.first.url, 'https://open.spotify.com/search/Bohemian%20Rhapsody%20Queen/tracks');
      expect(links.firstWhere((l) => l.service.id == 'amazon-music').url, startsWith('https://music.amazon.in/'));
      expect(primaryLink(bohemian, settings.links)!.service.id, 'youtube-music');
      final exact = linksFor(
        bohemian.withLinks({'spotify': 'https://open.spotify.com/intl-de/track/7tF?si=1'}),
        settings.links,
        players: true,
      ).first;
      expect([exact.exact, exact.appUri], [true, 'spotify:track:7tF']);
    });

    test('custom services fill their template and unsafe ones are refused', () {
      expect(CustomService.isValidTemplate('https://x.example/search?q={query}'), isTrue);
      expect(CustomService.isValidTemplate('https://x.example/search'), isFalse);
      expect(CustomService.isValidTemplate('javascript:alert({query})'), isFalse);
      const mine = CustomService(
        id: 'c',
        name: 'My Radio',
        template: 'https://r.example/?a={artist}&t={title}',
        color: 0xff123456,
      );
      expect(linkFor(mine.toService(), bohemian, 'in').url, 'https://r.example/?a=Queen&t=Bohemian%20Rhapsody');
      expect(mine.toService().short, 'My');
    });

    test('settings repair bad values', () {
      final s = Settings.fromJson(const {
        'theme': 'neon',
        'region': 'IND',
        'defaultService': 'nope',
        'services': [
          {'id': 'deezer', 'enabled': false},
          {'id': 'unknown'},
          {'id': 'deezer', 'enabled': true},
        ],
      });
      expect(s.theme, ThemeChoice.dark);
      expect(
        [s.services.first.id, s.services.first.enabled, s.services.length],
        ['deezer', false, builtInServices.length],
      );
      expect(s.defaultService, 'spotify');
      expect(s.region, matches(r'^[a-z]{2}$'));
    });
  });

  group('exports', () {
    late Exporter exporter;
    setUp(() {
      library.saveAll([
        bohemian,
        const Song(
          mbid: 'e4d5f6a7-0000-4042-ae91-78d6a3267d75',
          title: 'Under Pressure',
          credit: 'Queen & David Bowie',
          lengthMs: 248000,
          links: {'youtube-music': 'https://music.youtube.com/watch?v=abc'},
        ),
        const Album(mbid: 'f8e4c5c4-2d2c-3b54-9b36-2ef6e3b3e8ad', title: '=A Night, "live"', credit: 'Queen'),
      ]);
      exporter = Exporter(
        name: 'Chill & <Calm>',
        items: library.items.toList()..sort((a, b) => a.type.index.compareTo(b.type.index)),
        prefs: Settings.fromJson(const {'region': 'in'}).links,
        serviceId: 'youtube-music',
        now: DateTime.utc(2026, 12, 3, 10),
      );
    });

    test('M3U and XSPF hold songs with links to the chosen service', () {
      final m3u = exporter.build(ExportFormat.m3u);
      expect(
        m3u,
        contains(
          '#EXTINF:354,Queen - Bohemian Rhapsody\nhttps://music.youtube.com/search?q=Bohemian%20Rhapsody%20Queen',
        ),
      );
      expect(m3u, contains('https://music.youtube.com/watch?v=abc'));
      expect(m3u, isNot(contains('Night, ')));
      final xspf = exporter.build(ExportFormat.xspf);
      expect(xspf, contains('<title>Chill &amp; &lt;Calm&gt;</title>'));
      expect('<track>'.allMatches(xspf), hasLength(2));
      expect(xspf, contains('https://musicbrainz.org/recording/${bohemian.mbid}'));
    });

    test('CSV quotes cells and defuses formulas', () {
      final csv = exporter.build(ExportFormat.csv);
      expect(csv, contains('"\'=A Night, ""live"""'));
      expect(csv.split('\r\n').first, endsWith('Notes,Added,Page,Want to watch,Watched on'));
      expect(csv, contains('https://musicbrainz.org/recording/${bohemian.mbid},,\r\n'));
    });

    test('the links page is self-contained and escaped', () {
      final html = exporter.build(ExportFormat.html);
      expect('<li>'.allMatches(html), hasLength(3));
      expect(html, isNot(contains('<script')));
      expect(html, isNot(contains('spotify:')));
      expect(
        jsonDecode(exporter.build(ExportFormat.jspf)),
        containsPair('playlist', containsPair('title', 'Chill & <Calm>')),
      );
      expect(exporter.build(ExportFormat.links), contains('Queen - Bohemian Rhapsody\nhttps://'));
      expect(html, isNot(contains('TVmaze')));
    });

    test('movies and shows bring their own page, and what was watched', () {
      const imdb = 'https://www.imdb.com/title/tt1160419/', maze = 'https://www.tvmaze.com/shows/44933';
      final dune = library.save(
        ScreenTitle(
          type: ItemType.movie,
          mbid: TitleDb.imdb.idFor(1160419),
          title: 'Dune',
          credit: 'Denis Villeneuve',
          date: '2021-09-15',
          minutes: 155,
          links: const {'imdb': imdb},
        ),
      );
      final severance = library.save(
        ScreenTitle(
          type: ItemType.show,
          mbid: TitleDb.tvmaze.idFor(44933),
          title: 'Severance',
          credit: 'Apple TV',
          date: '2022-02-18',
          links: const {'tvmaze': maze},
        ),
      );
      final byHand = library.save(
        ScreenTitle(type: ItemType.movie, mbid: newUuid(), title: 'Our holiday', manual: true),
      );
      library
        ..setWatch(dune.key, const Watch(on: '2026-12-31'))
        ..setWatch(severance.key, const Watch(wanted: true));
      final titles = Exporter(
        name: 'To watch',
        items: [
          for (final one in [dune, severance, byHand]) library.item(one.key)!,
        ],
        prefs: Settings.fromJson(const {'region': 'in'}).links,
        serviceId: 'spotify',
        now: DateTime.utc(2026, 12, 3, 10),
      );

      final rows = titles.build(ExportFormat.csv).split('\r\n');
      expect(rows[1], startsWith('Movie,Dune,Denis Villeneuve,,2021,2:35:00,'));
      expect(rows[1], endsWith(',$imdb,,2026-12-31'));
      expect(rows[2], endsWith(',$maze,Yes,'));
      expect(rows[3], endsWith(',,,'));
      expect(
        titles.build(ExportFormat.links),
        startsWith(
          'To watch\n\nDune (2021)\n$imdb\n\nSeverance (2022)\n$maze\n\nOur holiday\nhttps://www.justwatch.com/in/',
        ),
      );
      expect(titles.build(ExportFormat.text), 'Dune (2021)\nSeverance (2022)\nOur holiday\n');
      final html = titles.build(ExportFormat.html);
      expect('class="art tall"'.allMatches(html), hasLength(3));
      expect(html, allOf(contains('href="$maze"'), contains('from TMDB, OMDb, TVmaze and Wikipedia.')));
      expect(html, isNot(contains('MusicBrainz')));
      expect('<track>'.allMatches(titles.build(ExportFormat.xspf)), isEmpty);
    });
  });
}
