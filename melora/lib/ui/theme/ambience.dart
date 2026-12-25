import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// What a page lends to the room around it.
@immutable
class Scene {
  const Scene(this.color, {this.covers = const [], this.quiet = false});
  final ui.Color color;

  /// Where to find the pictures to blur into the background, up to four.
  final List<List<String>> covers;

  /// Shows only through glass. For pages that are not about one thing.
  final bool quiet;

  @override
  bool operator ==(Object other) =>
      other is Scene &&
      other.color == color &&
      other.quiet == quiet &&
      other.covers.length == covers.length &&
      [for (var i = 0; i < covers.length; i++) listEquals(other.covers[i], covers[i])].every((same) => same);

  @override
  int get hashCode => Object.hash(color, quiet, Object.hashAll([for (final urls in covers) urls.firstOrNull]));
}

/// The scene of the page on show.
class Ambience extends ValueNotifier<Scene?> {
  Ambience() : super(null);

  /// Who asked for what, in the order the pages opened. Every group (a section
  /// of the app) has its own pile, and only one is on show.
  final _asked = <Object, ({Object group, Scene scene})>{};
  Object? _showing;

  void ask(Object owner, Object group, Scene scene) {
    _asked[owner] = (group: group, scene: scene);
    _update();
  }

  void withdraw(Object owner) {
    if (_asked.remove(owner) != null) _update();
  }

  void show(Object group) {
    _showing = group;
    _update();
  }

  void _update() {
    if (!_closed) value = _asked.values.where((a) => a.group == _showing).lastOrNull?.scene;
  }

  /// Pages say goodbye a moment after they are gone, which can be after this.
  bool _closed = false;

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// Turns covers into small blurred pictures for the background.
class Darkroom {
  Darkroom(this._load);
  final Future<Uint8List?> Function(List<String> urls) _load;

  static const side = 160;
  static const _kept = 12;
  final _done = <String, ui.Image>{};

  static String _id(List<List<String>> covers) => [for (final urls in covers) urls.join(' ')].join('\n');

  /// The picture, when it was made before.
  ui.Image? ready(List<List<String>> covers) => _done[_id(covers)];

  Future<ui.Image?> develop(List<List<String>> covers) async {
    final id = _id(covers);
    if (_done.remove(id) case final again?) return _done[id] = again;
    final pictures = [for (final picture in await Future.wait(covers.take(4).map(_decode))) ?picture];
    if (pictures.isEmpty) return null;

    // Laid out past the edges, so that the blur has something to take in there.
    const over = 36.0, full = side + over * 2;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..saveLayer(
        null,
        ui.Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 15, sigmaY: 15, tileMode: ui.TileMode.mirror),
      );
    for (var i = 0; i < 4; i++) {
      final picture = pictures[i % pictures.length];
      final from = ui.Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble());
      final part = pictures.length == 1
          ? const ui.Rect.fromLTWH(-over, -over, full, full)
          : ui.Rect.fromLTWH(-over + (i % 2) * full / 2, -over + (i ~/ 2) * full / 2, full / 2, full / 2);
      canvas.drawImageRect(picture, from, part, ui.Paint()..filterQuality = ui.FilterQuality.medium);
      if (pictures.length == 1) break;
    }
    canvas.restore();
    final drawn = recorder.endRecording();
    final image = await drawn.toImage(side, side);
    drawn.dispose();
    for (final picture in pictures) {
      picture.dispose();
    }
    // Dropped ones may still be on their way out on screen, so they are left to
    // be cleaned up on their own.
    if (_done.length >= _kept) _done.remove(_done.keys.first);
    return _done[id] = image;
  }

  Future<ui.Image?> _decode(List<String> urls) async {
    final bytes = await _load(urls);
    if (bytes == null) return null;
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 96, targetHeight: 96);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } on Exception {
      return null;
    }
  }
}
