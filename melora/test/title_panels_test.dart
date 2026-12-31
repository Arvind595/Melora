import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/core/ids.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';
import 'package:melora/share/share_code.dart';
import 'package:melora/ui/panels/export_panel.dart';
import 'package:melora/ui/panels/incoming_panel.dart';
import 'package:melora/ui/panels/share_panel.dart';
import 'package:melora/ui/shell/shell_controller.dart';
import 'package:melora/ui/widgets/cover.dart';
import 'package:melora/ui/widgets/qr_art.dart';

import 'support/shots.dart';

final _dune = ScreenTitle(
  type: ItemType.movie,
  mbid: TitleDb.imdb.idFor(1160419),
  title: 'Dune',
  credit: 'Denis Villeneuve',
  date: '2021-10-22',
  links: const {'tmdb': 'https://www.themoviedb.org/movie/438631', 'imdb': 'https://www.imdb.com/title/tt1160419/'},
);
final _byHand = ScreenTitle(type: ItemType.show, mbid: newUuid(), title: 'Our holidays', manual: true);
const _song = Song(mbid: '6b9d8b4e-0000-4000-8000-000000000001', title: 'Teardrop', credit: 'Massive Attack');

http.Response _json(Object? body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

/// OMDb knows two movies called Dune. Nobody knows anything else.
final _web = MockClient((request) async {
  final ask = request.url.queryParameters;
  if (request.url.host != 'www.omdbapi.com') return _json(const {});
  const old = {'Title': 'Dune', 'Year': '1984', 'imdbID': 'tt0087182', 'Type': 'movie', 'Poster': 'N/A'};
  const dune = {'Title': 'Dune', 'Year': '2021', 'imdbID': 'tt1160419', 'Type': 'movie', 'Poster': 'N/A'};
  return _json(switch (ask) {
    {'i': 'tt1160419'} => {...dune, 'Director': 'Denis Villeneuve', 'Runtime': '155 min', 'Response': 'True'},
    {'s': 'Dune'} => const {
      'Search': [dune, old],
      'totalResults': '2',
      'Response': 'True',
    },
    _ => const {'Response': 'False', 'Error': 'Movie not found!'},
  });
});

void main() {
  setUpAll(Stage.load);

  Future<Stage> open(WidgetTester tester, {http.Client? client}) async {
    final stage = await Stage.open(
      tester,
      size: const Size(393, 852),
      client: client ?? _web,
      coverClient: MockClient((_) async => http.Response('', 404)),
    );
    stage.app.api.setKey('omdb', 'k');
    return stage;
  }

  Future<void> press(Stage stage, Finder what) async {
    await stage.tester.ensureVisible(what);
    await stage.tester.tap(what);
    await stage.wait();
  }

  testWidgets('a movie is shared by its page, and what was added by hand as a code', (tester) async {
    final stage = await open(tester);
    String code() => tester.widget<QrArt>(find.byType(QrArt).last).text;
    Future<void> close() async {
      Navigator.of(tester.element(find.byType(QrArt))).pop();
      await stage.wait();
    }

    unawaited(shareEntity(stage.context, _dune));
    await stage.wait();
    expect(find.text('Share movie'), findsOne);
    expect(code(), 'https://www.imdb.com/title/tt1160419/', reason: 'the page its id is from comes first');
    expect(find.textContaining('opens its page'), findsOne);
    expect(find.text('Copy link'), findsOne);
    expect(find.text('MusicBrainz'), findsNothing);
    final cover = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Cover));
    expect(tester.getSize(cover).aspectRatio, closeTo(Cover.ratioOf(ItemType.movie), 0.01));
    await press(stage, find.text('TMDB'));
    expect(code(), 'https://www.themoviedb.org/movie/438631');
    await close();

    unawaited(shareEntity(stage.context, _byHand));
    await stage.wait();
    expect(find.text('Share TV show'), findsOne);
    expect(find.text('Copy link'), findsNothing);
    final own = ShareCode.read(code())!.toLists().single.items.single;
    expect((own.type, own.title, own.asEntity().manual), (ItemType.show, 'Our holidays', true));
    await close();

    final library = stage.app.library..saveAll([_song, _dune]);
    final set = library.createSet('Evening', itemKeys: [_song.key, _dune.key]);
    unawaited(shareSet(stage.context, set, library.itemsIn(set)));
    await stage.wait();
    expect(find.text('1 song and 1 movie'), findsOne);
    expect(find.textContaining('Everything is in the code itself.'), findsOne);
    expect([for (final one in ShareCode.read(code())!.items) one.entity.type], [ItemType.song, ItemType.movie]);
    await stage.close();
  });

  testWidgets('an export of movies starts with what can hold them', (tester) async {
    final stage = await open(tester);
    final library = stage.app.library..saveAll([_song, _dune, _byHand]);
    List<LibraryItem> items(List<MusicEntity> of) => [for (final one in of) library.item(one.key)!];

    unawaited(showExportPanel(stage.context, name: 'Titles', items: items([_dune, _byHand])));
    await stage.wait();
    expect(find.textContaining('One web page'), findsOne);
    await press(stage, find.text('Links list'));
    expect(find.text('Links go to'), findsNothing, reason: 'no music service has movies');
    Navigator.of(tester.element(find.text('Links list'))).pop();
    await stage.wait();

    unawaited(showExportPanel(stage.context, name: 'All', items: items([_song, _dune, _byHand])));
    await stage.wait();
    expect(find.textContaining('Playlists hold songs only, so 2 other items will be left out.'), findsOne);
    expect(find.text('Links go to'), findsOne);
    await stage.close();
  });

  testWidgets('a link from IMDb is found and saved', (tester) async {
    final stage = await open(tester);
    const text = 'Dune: Part One on IMDb\nhttps://www.imdb.com/title/tt1160419/?ref_=ext_shr_lnk';
    unawaited(receiveShared(stage.context, text));
    await tester.pump();
    await tester.pump();
    expect(find.text('From IMDb'), findsOne);
    await stage.wait();
    expect(find.text('Save to Melora'), findsOne);
    expect(find.text('Denis Villeneuve, 2021'), findsOne);
    await press(stage, find.text('Save'));
    final saved = stage.app.library.item(_dune.key)!.entity as ScreenTitle;
    expect((saved.title, saved.minutes), ('Dune', 155));
    expect(find.text('Saved “Dune”'), findsOne);

    // In playlist mode it goes straight into the set.
    final set = stage.app.library.createSet('Evening');
    stage.app.settings.update((s) => s.copyWith(shareSetId: () => set.id));
    unawaited(receiveShared(stage.context, text));
    await stage.wait();
    expect(stage.app.library.set(set.id)!.itemKeys, [_dune.key]);
    await stage.close();
  });

  testWidgets('a link from IMDb that can’t be looked up says why', (tester) async {
    for (final (client, why) in [
      (_web, 'None of the movie and TV databases knows this one.'),
      (MockClient((_) async => throw http.ClientException('no network')), 'Check your connection.'),
    ]) {
      final stage = await open(tester, client: client);
      unawaited(receiveShared(stage.context, 'https://www.imdb.com/title/tt9999999/'));
      await stage.wait(2400);
      expect(find.text('Couldn’t look it up'), findsOne);
      expect(find.textContaining(why), findsOne);
      await press(stage, find.text('Close'));
      expect(find.text('Couldn’t look it up'), findsNothing);
      expect(stage.app.library.length, 0);
      await stage.close();
    }
  });

  testWidgets('a pasted list of movies can be checked before it is saved', (tester) async {
    final stage = await open(tester);
    stage.shell.go(Section.import);
    await stage.wait();
    await tester.enterText(find.byType(TextField).last, 'Dune (2021)\nDune\nOur holidays (2019)');
    await stage.wait();
    await press(stage, find.text('Movies'));
    expect(find.textContaining('One movie per line'), findsNWidgets(2), reason: 'the field hides its own hint');
    await press(stage, find.text('Look up 3 movies'));
    expect(find.text('Check the list'), findsOne);
    expect(find.text('Is this “Dune”?'), findsOne);
    expect(find.text('Not found. Left out.'), findsOne);
    expect(find.text('Movie, 2021'), findsNWidgets(2));

    // The second line meant the old one.
    await press(stage, find.text('Change').last);
    await press(stage, find.text('Movie, 1984'));
    await press(stage, find.text('Save 2 items'));
    expect(find.text('Saved 2 movies'), findsOne);
    expect({for (final item in stage.app.library.items) item.entity.fullName}, {'Dune (2021)', 'Dune (1984)'});
    await stage.close();
  });
}
