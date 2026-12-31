import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../models/music.dart';
import '../players/services.dart';
import 'app_scope.dart';
import 'panels/set_picker.dart';
import 'panels/share_panel.dart';
import 'panels/song_form.dart';
import 'panels/title_form.dart';
import 'widgets/menu.dart';
import 'widgets/service_badge.dart';
import 'widgets/watch.dart';

/// What can be added without a database that knows it.
const typesByHand = [ItemType.song, ItemType.movie, ItemType.show];

/// What can be done with an item from anywhere in the app.
extension ItemActions on BuildContext {
  /// The saved copy when there is one, since it knows more exact links.
  MusicEntity _best(MusicEntity entity) => app.library.savedVersionOf(entity)?.entity ?? entity;

  void toggleSaved(MusicEntity entity) {
    final saved = app.library.savedVersionOf(entity);
    if (saved != null) {
      removeItems([saved.key], '“${saved.title}”');
      return;
    }
    final item = app.library.save(entity);
    app
      ..confirm()
      ..enricher.add([item.key]);
    final where = this;
    shell.say(
      'Saved “${entity.title}”',
      action: 'Add to set',
      onAction: () {
        if (where.mounted) unawaited(where.addToSets([entity]));
      },
    );
  }

  /// Changes what the user has seen of a movie or a show, or wants to see. That
  /// saves it too, since there is no other place to keep it.
  void setWatch(ScreenTitle title, Watch Function(Watch now) change) {
    final library = app.library;
    var item = library.savedVersionOf(title);
    if (item == null) {
      item = library.save(title);
      app
        ..confirm()
        ..enricher.add([item.key]);
      shell.say('Saved “${title.title}”');
    } else {
      app.tick();
    }
    library.setWatch(item.key, change(item.watch));
  }

  void removeItems(Iterable<String> keys, String what) {
    final library = app.library;
    final removal = library.remove(keys);
    if (removal.isEmpty) return;
    shell.say('Removed $what', action: 'Undo', onAction: () => library.restore(removal));
  }

  Future<void> openIn(MusicEntity entity, [ServiceLink? link]) async {
    final target = link ?? primaryLink(_best(entity), app.settings.value.links);
    final say = shell.say;
    if (target == null) {
      say('Turn on a music service in Settings first', isError: true);
      return;
    }
    final opened = await app.bridge.openLink(target, preferApp: app.settings.value.preferApps);
    if (!opened) say('Couldn’t open ${target.service.name}', isError: true);
  }

  Future<void> openWeb(String url) async {
    final say = shell.say;
    if (!await app.bridge.openUrl(url)) say('Couldn’t open that link', isError: true);
  }

  Future<void> copyText(String text, String done) async {
    final say = shell.say;
    await Clipboard.setData(ClipboardData(text: text));
    say(done);
  }

  Future<void> addToSets(List<MusicEntity> entities) => showSetPicker(this, entities);

  /// Adds something by hand. Asks for the kind first when there is no [type].
  Future<void> addByHand({ItemType? type, String title = ''}) => switch (type) {
    null => showMeloraMenu(
      this,
      entries: [
        for (final type in typesByHand)
          MenuEntry(LucideIcons.plus, 'Add a ${type.word}', () => addByHand(type: type, title: title)),
      ],
    ),
    ItemType.movie || ItemType.show => showTitleForm(this, type, title: title),
    _ => showSongForm(this, title: title),
  };

  /// The menu behind the three dots, a long press or a right click.
  Future<void> showItemMenu(MusicEntity entity, {Offset? at, List<MenuEntry> extra = const []}) {
    final best = _best(entity);
    final saved = app.library.savedVersionOf(entity);
    final prefs = app.settings.value.links;
    final players = linksFor(best, prefs, players: true), info = linksFor(best, prefs, players: false);
    final lead = entity.artists.firstOrNull;
    return showMeloraMenu(
      this,
      at: at,
      subject: entity,
      services: players,
      onService: (link) => openIn(entity, link),
      entries: [
        MenuEntry(LucideIcons.listPlus, 'Add to set', () => addToSets([entity])),
        if (saved == null) MenuEntry(LucideIcons.heart, 'Save to library', () => toggleSaved(entity)),
        if (entity is ScreenTitle)
          for (final mark in WatchMark.values)
            MenuEntry(
              mark.icon,
              mark.label,
              () => setWatch(entity, mark.flip),
              checked: saved != null && mark.isOn(saved.watch),
            ),
        MenuEntry(LucideIcons.info, 'Details', () => shell.openEntity(best)),
        if (lead != null) MenuEntry(LucideIcons.micVocal, 'Go to ${lead.name}', () => shell.openArtist(lead)),
        if (entity case Song(albumMbid: final album?, album: final title?))
          MenuEntry(
            LucideIcons.disc3,
            'Go to album',
            () => shell.openEntity(Album(mbid: album, title: title, credit: entity.credit, artists: entity.artists)),
          ),
        for (final link in info) MenuEntry(LucideIcons.externalLink, link.service.name, () => openIn(entity, link)),
        MenuEntry(LucideIcons.copy, switch (entity) {
          Artist() => 'Copy name',
          ScreenTitle() => 'Copy title',
          _ => 'Copy artist and title',
        }, () => copyText(entity.fullName, 'Copied “${entity.fullName}”')),
        MenuEntry(LucideIcons.qrCode, 'Share', () => shareEntity(this, best)),
        ...extra,
        if (saved != null)
          MenuEntry(
            LucideIcons.trash2,
            'Remove from library',
            () => removeItems([saved.key], '“${entity.title}”'),
            danger: true,
          ),
      ],
    );
  }

  /// Picks a player for one item.
  Future<void> showPlayers(MusicEntity entity, {Offset? at}) {
    final links = linksFor(_best(entity), app.settings.value.links, players: true);
    return showMeloraMenu(
      this,
      at: at,
      subject: entity,
      entries: [
        for (final link in links)
          MenuEntry(
            null,
            link.service.name,
            () => openIn(entity, link),
            leading: ServiceBadge(link.service, size: 24),
            note: link.exact ? 'Exact link' : 'Search',
          ),
      ],
    );
  }
}

/// "Song, 1975" style facts under a title.
String describe(MusicEntity entity) => switch (entity) {
  Artist(:final artistType, :final year) => [
    artistType ?? ItemType.artist.one,
    if (year != null) 'since $year',
  ].join(', '),
  _ => [
    if (entity.credit.isNotEmpty) entity.credit else entity.type.one,
    if (entity.year != null) '${entity.year}',
  ].join(', '),
};

String describeCount(Iterable<LibraryItem> items) {
  int count(ItemType type) => items.where((i) => i.type == type).length;
  return joinList([
    for (final type in ItemType.values)
      if (count(type) > 0) plural(count(type), type.word),
  ]);
}
