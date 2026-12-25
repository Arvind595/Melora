import '../models/music.dart';

const _archive = 'https://coverartarchive.org';

/// Places to look for a picture of [entity], best first. The Cover Art Archive
/// answers 404 where it has none, and the app falls back to a drawn sleeve.
List<String> coverUrls(MusicEntity entity, {int size = 250}) => switch (entity) {
  Artist(:final imageUrl) => [?imageUrl],
  Album(:final mbid, :final releaseMbid) => _covers(mbid, releaseMbid, size),
  Song(:final albumMbid, :final releaseMbid) => _covers(albumMbid, releaseMbid, size),
};

List<String> _covers(String? group, String? release, int size) => [
  if (group != null) '$_archive/release-group/$group/front-$size',
  if (release != null) '$_archive/release/$release/front-$size',
];
