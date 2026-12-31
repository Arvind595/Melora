import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/cover_art.dart';
import '../data/cover_loader.dart';
import '../data/library.dart';
import '../data/settings.dart';
import '../models/music.dart';
import '../players/services.dart';
import 'actions.dart' show describe;
import 'widgets/cover.dart';
import 'widgets/disc.dart';
import 'widgets/sleeve_art.dart';

/// Keeps what Android shows outside the app in step with the library: the
/// widgets on the home screen, and the sets in the share sheet.
///
/// Widgets.kt draws the widgets from the files written here and nothing else,
/// so they work while the app is closed.
class HomeScreen {
  HomeScreen({
    required this._library,
    required this._settings,
    required this._covers,
    required this._folder,
    required this._refresh,
    required this._offerSets,
  });

  final Library _library;
  final SettingsStore _settings;
  final CoverLoader _covers;
  final Directory _folder;
  final Future<void> Function() _refresh;
  final Future<void> Function(List<({String id, String name, int color})> sets) _offerSets;

  static const _records = 14, _onShelf = 8;

  /// Sides of the pictures in pixels.
  static const _large = 330.0, _small = 220.0;

  Timer? _soon;
  bool _busy = false, _again = false;
  String? _offered;

  void start() {
    _library.addListener(_later);
    _settings.addListener(_later);
    _later();
  }

  /// Waits until a run of changes is over, such as an import.
  void _later() {
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), () => unawaited(update()));
  }

  /// Does what is still waiting at once, before the app goes out of sight.
  void flush() {
    if (!(_soon?.isActive ?? false)) return;
    _soon!.cancel();
    unawaited(update());
  }

  Future<void> update() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _offerTargets();
        if (await _write()) await _refresh();
      } while (_again);
    } on FileSystemException catch (error) {
      // No room, perhaps. The widgets go on showing what they have.
      debugPrint('Could not update the widgets: $error');
    } finally {
      _busy = false;
    }
  }

  /// The set chosen for playlist mode first, then the ones used last.
  Future<void> _offerTargets() async {
    final chosen = _settings.value.shareSetId;
    final sets = _library.sets.toList()
      ..sort((a, b) => a.id == chosen ? -1 : (b.id == chosen ? 1 : b.updatedAt.compareTo(a.updatedAt)));
    final targets = [for (final set in sets.take(4)) (id: set.id, name: set.name, color: set.color)];
    if (_offered == '$targets') return;
    await _offerSets(targets);
    _offered = '$targets';
  }

  /// Whether anything is different now.
  Future<bool> _write() async {
    await _folder.create(recursive: true);
    final prefs = _settings.value.links;
    final used = <String>{};
    final seeThrough = _settings.value.material != SurfaceMaterial.solid;
    final content = jsonEncode({
      'seeThrough': seeThrough,
      'rediscover': [
        for (final item in _fromFurtherBack())
          {
            ...await _describe(item, used, withDisc: true),
            if (primaryLink(item.entity, prefs) case final link?) ...{
              'link': link.url,
              'app': ?_settings.value.preferApps ? link.service.androidPackage : null,
            },
          },
      ],
      'recent': [
        for (final item in _library.items.where((i) => i.type.isMusic).take(_onShelf).toList())
          await _describe(item, used),
      ],
    });

    final file = File(_path('widgets.json'));
    if (file.existsSync() && await file.readAsString() == content) return false;
    final partial = File(_path('widgets.part'));
    await partial.writeAsString(content, flush: true);
    await partial.rename(file.path);
    await for (final old in _folder.list()) {
      final name = old.uri.pathSegments.last;
      if (old is File && name.endsWith('.png') && !used.contains(name)) await old.delete();
    }
    return true;
  }

  /// Records from further back. They stay the same for a week as far as
  /// possible, so that saving a song doesn't change what a widget shows.
  List<LibraryItem> _fromFurtherBack() {
    final music = [
      for (final item in _library.items)
        if (SleeveWithDisc.hasDisc(item.type)) item,
    ];
    // The newest are on the shelf.
    final pool = music.length > 10 ? music.sublist(6) : music;
    final week = DateTime.now().millisecondsSinceEpoch ~/ (7 * Duration.millisecondsPerDay);
    final order = {for (final item in pool) item.key: sleeveHash('$week ${item.key}')};
    pool.sort((a, b) => order[a.key]!.compareTo(order[b.key]!));
    return pool.take(_records).toList();
  }

  Future<Map<String, Object?>> _describe(LibraryItem item, Set<String> used, {bool withDisc = false}) async {
    final urls = coverUrls(item.entity, size: withDisc ? 500 : 250);
    final cover = await _covers.load(urls);
    final color = cover == null ? null : await _covers.tint(urls);
    // The name says what is in the picture, so each is only drawn once.
    final name = '${md5.convert(utf8.encode('${item.key} $urls ${cover != null}'))}${withDisc ? '-disc' : ''}.png';
    used.add(name);
    final file = File(_path(name));
    if (!file.existsSync()) await _draw(file, item.entity, cover, color, withDisc: withDisc);
    return {
      'key': item.key,
      'title': item.title,
      'by': describe(item.entity),
      'picture': name,
      if (withDisc) 'color': (color ?? sleeveInks(item.entity.mbid).$1).toARGB32(),
    };
  }

  Future<void> _draw(File file, MusicEntity entity, Uint8List? cover, Color? color, {required bool withDisc}) async {
    final side = withDisc ? _large : _small;
    final width = withDisc ? side * 1.36 : side;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final sleeve = RRect.fromRectAndRadius(
      Offset.zero & Size.square(side),
      Radius.circular(entity.type == ItemType.artist ? side / 2 : side * 0.045),
    );
    if (withDisc) {
      final disc = side * 0.93;
      canvas
        ..save()
        ..translate(width - disc, (side - disc) / 2);
      DiscPainter(
        angle: const AlwaysStoppedAnimation(0.6),
        label: color ?? sleeveInks(entity.mbid).$1,
        ink: const Color(0xff17131f),
      ).paint(canvas, Size.square(disc));
      canvas
        ..restore()
        // The sleeve's shadow on the record, and nowhere else.
        ..save()
        ..clipPath(Path()..addOval(Rect.fromLTWH(width - disc, (side - disc) / 2, disc, disc)))
        ..drawRRect(
          sleeve.shift(Offset(side * 0.02, 0)),
          Paint()
            ..color = const Color(0x99000000)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, side * 0.03),
        )
        ..restore();
    }
    canvas
      ..save()
      ..clipRRect(sleeve);
    final image = cover == null ? null : await _decode(cover, side.round());
    if (image == null) {
      SleevePainter.of(entity, pixels: side).paint(canvas, Size.square(side));
    } else {
      paintImage(
        canvas: canvas,
        rect: sleeve.outerRect,
        image: image,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
    }
    canvas
      ..restore()
      ..drawRRect(
        sleeve.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x2bffffff),
      );
    final picture = recorder.endRecording();
    final drawn = await picture.toImage(width.round(), side.round());
    final png = await drawn.toByteData(format: ui.ImageByteFormat.png);
    drawn.dispose();
    picture.dispose();
    image?.dispose();
    final partial = File('${file.path}.part');
    await partial.writeAsBytes(Uint8List.sublistView(png!));
    await partial.rename(file.path);
  }

  static Future<ui.Image?> _decode(Uint8List bytes, int side) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetHeight: side);
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      return image;
    } on Exception {
      return null;
    }
  }

  String _path(String name) => '${_folder.path}${Platform.pathSeparator}$name';

  void dispose() {
    _soon?.cancel();
    _library.removeListener(_later);
    _settings.removeListener(_later);
  }
}
