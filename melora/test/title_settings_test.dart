import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/catalog/title_sources.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/models/music.dart';
import 'package:melora/ui/pages/settings_page.dart';
import 'package:melora/ui/pages/title_page.dart';
import 'package:melora/ui/panels/title_form.dart';
import 'package:melora/ui/shell/shell_controller.dart';
import 'package:melora/ui/widgets/panel.dart';

import 'support/shots.dart';

/// Made up, in the shape of TMDB's.
const _old = '0123456789abcdef0123456789abcdef', _new = 'fedcba9876543210fedcba9876543210';

void main() {
  setUpAll(Stage.load);

  /// What TMDB answers. Null is no connection.
  int? status;
  final asked = <Uri>[];

  Future<Stage> open(WidgetTester tester) => Stage.open(
    tester,
    client: MockClient((request) async {
      if (!request.url.path.startsWith('/3/')) {
        return http.Response('{}', request.url.host.endsWith('wikipedia.org') ? 200 : 404);
      }
      asked.add(request.url);
      return status == null ? throw const SocketException('') : http.Response('{}', status!);
    }),
    coverClient: MockClient((_) async => http.Response('', 404)),
  );

  group('a key for TMDB', () {
    setUp(asked.clear);

    Future<(Stage, KeyedSource)> settings(WidgetTester tester, {String? key}) async {
      final stage = await open(tester);
      stage.app.api.setKey('tmdb', key);
      stage.shell.go(Section.settings);
      await stage.wait();
      await Scrollable.ensureVisible(tester.element(find.text('TMDB', skipOffstage: false).first), alignment: 0.4);
      await stage.wait(100);
      return (stage, stage.app.catalog.titles.withKeys.first);
    }

    Future<void> paste(WidgetTester tester, String text) async {
      await tester.enterText(
        find.descendant(of: find.byType(SettingsPage), matching: find.byType(TextField)).first,
        text,
      );
      await tester.pump();
      await tester.tap(find.text('Save key'));
      await tester.pump();
    }

    testWidgets('is tried, kept on this device and not shown again', (tester) async {
      status = 200;
      final (stage, tmdb) = await settings(tester);
      expect(find.text('Get a free key'), findsNWidgets(2));
      await paste(tester, ' $_new ');
      expect(find.byType(CircularProgressIndicator), findsOne);
      await stage.wait();
      expect(find.text('Your TMDB key works'), findsOne);
      expect(find.textContaining('Your key is in place.'), findsOne);
      expect(find.textContaining(_new, skipOffstage: false), findsNothing);
      expect(tmdb.key, _new);
      expect(asked.single.queryParameters, {'api_key': _new});

      final app = stage.app;
      app.library.save(const Song(mbid: '6b9d8b4e-0000-4000-8000-000000000001', title: 'Teardrop'));
      app.settings.update((s) => s.copyWith(region: 'fr'));
      final synced = jsonEncode([for (final record in app.records.snapshot().values) record.toJson()]);
      for (final text in [Backup.ofLibrary(app.library, settings: app.settings.value), synced]) {
        expect(text, allOf(contains('Teardrop'), contains('"fr"'), isNot(contains(_new))));
      }
      await stage.close();
    });

    testWidgets('that is refused leaves the one before in place', (tester) async {
      status = 401;
      final (stage, tmdb) = await settings(tester, key: _old);
      await paste(tester, _new);
      await stage.wait();
      expect(find.textContaining('TMDB didn’t accept your key.'), findsOne);
      expect(find.textContaining('Your key is in place.'), findsOne);
      expect(find.text(_new), findsOne, reason: 'to correct it');
      expect(tmdb.key, _old);
      await stage.close();
    });

    testWidgets('that is refused in a search says so there and in the settings', (tester) async {
      status = 401;
      final stage = await open(tester);
      stage.app.api.setKey('tmdb', _old);
      stage.shell
        ..searchFor('Dune')
        ..search.show(ItemType.movie);
      await stage.wait();
      final why = find.textContaining('TMDB didn’t accept your key.');
      expect(why, findsOne);
      await tester.tap(find.text('Check the key'));
      await stage.wait();
      await Scrollable.ensureVisible(tester.element(find.text('TMDB', skipOffstage: false).first), alignment: 0.4);
      await stage.wait(100);
      expect(why, findsOne);

      status = 200;
      await paste(tester, _new);
      await stage.wait();
      expect(why, findsNothing);
      await stage.close();
    });

    testWidgets('is kept without a connection, which it says', (tester) async {
      status = null;
      final (stage, tmdb) = await settings(tester);
      await paste(tester, _new);
      await stage.wait();
      expect(find.text('Your TMDB key is saved. There was no connection to try it.'), findsOne);
      expect(asked.map((url) => url.host), ['api.themoviedb.org', 'api.tmdb.org']);
      expect(tmdb.key, _new);
      await stage.close();
    });

    testWidgets('can be removed, and that undone', (tester) async {
      status = 200;
      final (stage, tmdb) = await settings(tester, key: _old);
      await tester.tap(find.text('Remove key'));
      await stage.wait();
      expect(tmdb.isReady, isFalse);
      expect(find.text('Get a free key'), findsNWidgets(2));
      await tester.tap(find.text('Undo'));
      await stage.wait();
      expect(tmdb.key, _old);
      expect(find.text('Remove key'), findsOne);
      await stage.close();
    });

    testWidgets('comes from its page, and nothing but the key is taken', (tester) async {
      final (stage, tmdb) = await settings(tester);
      final opened = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('melora/platform'), (
        call,
      ) async {
        opened.add((call.arguments as Map)['url']);
        return true;
      });
      await tester.tap(find.text('Get a free key').first);
      await tester.pump();
      expect(opened, ['https://www.themoviedb.org/settings/api']);

      await paste(tester, 'Here is your key: $_new');
      expect(find.textContaining('Copy only the key'), findsOne);
      expect(tmdb.isReady, isFalse);
      expect(asked, isEmpty);
      await stage.close();
    });
  });

  group('the form for a title', () {
    Finder field(String label) =>
        find.descendant(of: find.widgetWithText(Labelled, label), matching: find.byType(TextField));
    String text(WidgetTester tester, String label) => tester.widget<TextField>(field(label)).controller!.text;

    testWidgets('takes the year from behind the title', (tester) async {
      final stage = await open(tester);
      unawaited(showTitleForm(stage.context, ItemType.movie, title: 'Dune (2021)'));
      await stage.wait();
      expect([text(tester, 'Title'), text(tester, 'Year (optional)')], ['Dune', '2021']);
      await tester.enterText(field('Director (optional)'), 'Denis Villeneuve');
      await tester.enterText(field('Link to watch (optional)'), 'https://example.org/dune');
      await tester.tap(find.text('Save movie'));
      await stage.wait();
      final item = stage.app.library.items.single;
      final movie = item.entity as ScreenTitle;
      expect(
        [movie.type, movie.title, movie.year, movie.credit, movie.manual],
        [ItemType.movie, 'Dune', 2021, 'Denis Villeneuve', true],
      );
      expect(item.customLinks.single.url, 'https://example.org/dune');
      expect(find.byType(TitlePage), findsOne);
      await stage.close();
    });

    testWidgets('says what is wrong, and does without a year', (tester) async {
      final stage = await open(tester);
      unawaited(showTitleForm(stage.context, ItemType.show));
      await stage.wait();
      await tester.enterText(field('Year (optional)'), '201');
      await tester.enterText(field('Link to watch (optional)'), 'example.org');
      await tester.tap(find.text('Save TV show'));
      await stage.wait();
      for (final problem in ['A TV show needs a title', 'A year has four digits', 'Links start with https://']) {
        expect(find.text(problem), findsOne);
      }
      expect(stage.app.library.isEmpty, isTrue);

      await tester.enterText(field('Title'), 'Dark (2017)');
      expect([text(tester, 'Title'), text(tester, 'Year (optional)')], ['Dark', '2017']);
      await tester.enterText(field('Year (optional)'), '');
      await tester.enterText(field('Link to watch (optional)'), '');
      await tester.tap(find.text('Save TV show'));
      await stage.wait();
      final show = stage.app.library.items.single.entity;
      expect([show.type, show.title, show.date], [ItemType.show, 'Dark', null]);
      await stage.close();
    });
  });
}
