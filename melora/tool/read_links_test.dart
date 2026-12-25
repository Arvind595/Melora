// Tries one link of every service, reading only.
//
//   flutter test tool/read_links_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/core/format.dart';
import 'package:melora/import/link_reader.dart';

const _links = [
  'https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb',
  'https://music.apple.com/in/album/bohemian-rhapsody/1440650428?i=1440650711',
  'https://www.youtube.com/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI',
  'https://youtu.be/fJ9rUzIMcZQ?si=abc',
  'https://music.youtube.com/watch?v=lYBUbBu4W08&si=abc',
  'https://soundcloud.com/octobersveryown/drake-back-to-back-freestyle',
  'https://tidal.com/browse/track/1781887',
  'https://www.jiosaavn.com/song/kesariya/OgEcZCJ-d0E',
  'https://www.deezer.com/track/3135556',
  'https://musicbrainz.org/recording/b1a9c0e9-d987-4042-ae91-78d6a3267d69',
  'https://www.last.fm/music/Coldplay/_/Yellow',
  'https://gaana.com/song/kesariya-from-brahmastra',
  'https://open.spotify.com/intl-de/album/4LH4d3cOWNNsVw41Gqt2kv?si=1',
  'spotify:track:1lhLZGDYPwXeOjfpxMWtQZ',
  'https://radiohead.bandcamp.com/album/in-rainbows',
  'https://genius.com/Queen-bohemian-rhapsody-lyrics',
  'I used Shazam to discover Yellow by Coldplay. https://www.shazam.com/track/3112911/yellow',
  'Listen to Kesariya on Amazon Music https://music.amazon.in/albums/B0B6TWX1VJ?trackAsin=B0B6TV5YQK',
];

void main() => test('links', () async {
  HttpOverrides.global = null;
  final reader = LinkReader(region: 'in');
  final lines = await Future.wait(
    _links.map((link) async {
      try {
        final list = await reader.read(link);
        final first = list.items.take(list.isPlaylist ? 3 : 1).map((one) {
          final more = [
            ?one.album,
            ?one.date,
            if (one.lengthMs != null) formatDuration(one.lengthMs),
            if (one.hints.isNotEmpty) 'hints ${one.hints}',
          ];
          return '${one.type.one}: ${one.title} / ${one.credit} (${more.join(', ')}) ${one.url}';
        });
        return '${list.source}: ${list.isPlaylist ? '${list.title}, ${list.items.length} of ${list.total}' : 'single'}\n     ${first.join('\n     ')}';
      } on LinkException catch (error) {
        return 'x    $link\n     $error';
      }
    }),
  );
  stdout.writeln(lines.join('\n'));
}, timeout: const Timeout(Duration(minutes: 1)));
