// Reads a shared link the way the app does and shows what it makes of it.
//
//   flutter test tool/read_link_test.dart --dart-define=LINK=https://open.spotify.com/playlist/...
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/core/format.dart';
import 'package:melora/data/database.dart';
import 'package:melora/import/link_reader.dart';
import 'package:melora/import/matcher.dart';
import 'package:melora/models/music.dart';

const _link = String.fromEnvironment('LINK');

void main() => test('link', () async {
  HttpOverrides.global = null;
  final db = MeloraDatabase.memory();
  final catalog = Catalog(ApiClient(db));
  final matcher = MusicMatcher(catalog);
  final clock = Stopwatch()..start();
  final list = await LinkReader().read(_link);
  stdout.writeln('${list.source}: ${list.title ?? '-'}, ${list.items.length} of ${list.total ?? list.items.length}');
  final known = await matcher.recognise(list.items);
  stdout.writeln('recognised ${known.length} after ${clock.elapsed.inSeconds} s');
  for (final one in list.items) {
    final exact = known[one];
    List<MatchCandidate> found = const [];
    if (exact == null) {
      try {
        found = await matcher.find(one);
      } on CatalogException catch (error) {
        stdout.writeln('       $error');
      }
    }
    final best = exact ?? found.firstOrNull?.entity;
    final sure = exact != null ? 'exact' : (found.firstOrNull?.confidence ?? 0).toStringAsFixed(2);
    final length = best is Song ? best.lengthMs : null;
    stdout.writeln(
      '${sure.padLeft(5)}  ${one.fullName} (${one.lengthMs == null ? '-' : formatDuration(one.lengthMs)})'
      '\n       ${best == null ? 'nothing' : '${best.fullName} [${best.disambiguation ?? ''}] ${best.year ?? ''} '
                '(${length == null ? '-' : formatDuration(length)}) ${best is Song ? best.album ?? '' : ''}'}',
    );
  }
  stdout.writeln('done in ${clock.elapsed.inSeconds} s');
  catalog.close();
  db.close();
}, timeout: const Timeout(Duration(minutes: 3)));
