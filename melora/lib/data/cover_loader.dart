import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../catalog/api_client.dart' show userAgent;
import '../models/music.dart' show ScreenTitle;

/// Loads pictures from the web and keeps them on disk, so the library looks the
/// same offline. Remembers what doesn't exist too: many releases have no cover.
class CoverLoader {
  CoverLoader(this._folder, {http.Client? client}) : _http = client ?? http.Client() {
    _folder?.createSync(recursive: true);
  }

  /// Null keeps nothing on disk.
  final Directory? _folder;
  final http.Client _http;

  static const _atOnce = 6, _diskLimit = 220 * 1024 * 1024, _missingFor = Duration(days: 14);

  final _waiting = <Completer<void>>[];
  int _active = 0;

  /// Addresses that failed for another reason, not retried until restart.
  final _failed = <String>{};

  File? _file(String url, String kind) {
    final folder = _folder;
    if (folder == null) return null;
    return File('${folder.path}${Platform.pathSeparator}${md5.convert(utf8.encode(url))}.$kind');
  }

  /// The first of [urls] that exists, or null.
  Future<Uint8List?> load(List<String> urls) async {
    for (final url in urls) {
      final bytes = await _loadOne(url);
      if (bytes != null) return bytes;
    }
    return null;
  }

  Future<Uint8List?> _loadOne(String url) async {
    if (_failed.contains(url)) return null;
    // Those of TMDB may not be kept for ever.
    final file = _file(url, url.startsWith('https://image.tmdb.org/') ? 'tmdb' : 'img');
    final missing = _file(url, 'none');
    try {
      if (file != null && file.existsSync()) return await file.readAsBytes();
      if (missing != null && missing.existsSync()) {
        if (DateTime.now().difference(missing.lastModifiedSync()) < _missingFor) return null;
        missing.deleteSync();
      }
    } on FileSystemException {
      // Unreadable cache entries are fetched again.
    }

    // The newest request goes first: it is what is on screen now.
    if (_active >= _atOnce) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _active++;
    try {
      final response = await _http
          .get(Uri.parse(url), headers: const {'User-Agent': userAgent})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        await _write(file, response.bodyBytes);
        return response.bodyBytes;
      }
      if (response.statusCode == 404) {
        await _write(missing, Uint8List(0));
      } else {
        _failed.add(url);
      }
      return null;
    } on Exception {
      _failed.add(url);
      return null;
    } finally {
      _active--;
      if (_waiting.isNotEmpty) _waiting.removeLast().complete();
    }
  }

  Future<void> _write(File? file, Uint8List bytes) async {
    if (file == null) return;
    try {
      // Written aside first, so an interrupted write never leaves half a file.
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(bytes);
      await partial.rename(file.path);
    } on FileSystemException {
      // No room, or no permission. The picture still shows this time.
    }
  }

  /// Gives another chance to addresses that failed while offline.
  void retryFailed() => _failed.clear();

  /// Deletes the pictures used longest ago once there are too many.
  Future<void> tidy() async {
    final path = _folder?.path;
    if (path != null) await Isolate.run(() => _tidy(path));
  }

  static void _tidy(String path) {
    try {
      final tooOld = DateTime.now().subtract(ScreenTitle.keepFor);
      final files = [
        for (final entry in Directory(path).listSync())
          if (entry is File) (file: entry, stat: entry.statSync()),
      ];
      files.removeWhere((f) {
        final expired = f.file.path.endsWith('.tmdb') && f.stat.modified.isBefore(tooOld);
        if (expired) f.file.deleteSync();
        return expired;
      });
      var total = files.fold(0, (sum, f) => sum + f.stat.size);
      if (total <= _diskLimit) return;
      files.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
      for (final f in files) {
        if (total <= _diskLimit * 3 ~/ 4) break;
        f.file.deleteSync();
        total -= f.stat.size;
      }
    } on FileSystemException {
      // Another run will tidy up.
    }
  }

  // ----------------------------------------------------------------- colour

  final _tints = <String, Future<Color?>>{};

  /// The colour a cover is remembered by: its most common vivid one.
  Future<Color?> tint(List<String> urls) {
    if (urls.isEmpty) return Future.value();
    return _tints.putIfAbsent(urls.first, () async {
      final bytes = await load(urls);
      if (bytes == null) return null;
      try {
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 28, targetHeight: 28);
        final image = (await codec.getNextFrame()).image;
        final data = await image.toByteData();
        image.dispose();
        codec.dispose();
        // A black-and-white picture has no colour to give: a quiet grey then.
        return data == null ? null : vividColor(data) ?? const Color(0xff746c86);
      } on Exception {
        return null;
      }
    });
  }
}

/// Groups pixels by hue and picks the group with the most colour in it.
@visibleForTesting
Color? vividColor(ByteData rgba) {
  const buckets = 24;
  final weight = List.filled(buckets, 0.0);
  final hue = List.filled(buckets, 0.0), saturation = List.filled(buckets, 0.0), lightness = List.filled(buckets, 0.0);
  for (var i = 0; i + 3 < rgba.lengthInBytes; i += 4) {
    final color = HSLColor.fromColor(Color.fromARGB(255, rgba.getUint8(i), rgba.getUint8(i + 1), rgba.getUint8(i + 2)));
    final extreme = (color.lightness - 0.5).abs() * 2;
    final w = color.saturation * (1 - extreme * extreme);
    if (w < 0.08) continue;
    final b = (color.hue / 360 * buckets).floor() % buckets;
    weight[b] += w;
    hue[b] += color.hue * w;
    saturation[b] += color.saturation * w;
    lightness[b] += color.lightness * w;
  }
  var best = 0;
  for (var b = 1; b < buckets; b++) {
    if (weight[b] > weight[best]) best = b;
  }
  final w = weight[best];
  if (w < 4) return null;
  return HSLColor.fromAHSL(
    1,
    hue[best] / w,
    (saturation[best] / w).clamp(0, 1),
    (lightness[best] / w).clamp(0, 1),
  ).toColor();
}

/// A picture from a [CoverLoader], for use with [Image].
class CoverImage extends ImageProvider<CoverImage> {
  const CoverImage(this.loader, this.urls);
  final CoverLoader loader;
  final List<String> urls;

  @override
  Future<CoverImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CoverImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1, debugLabel: urls.firstOrNull);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await loader.load(urls);
    if (bytes == null) {
      // Not kept as a failure, so it can be tried again once back online.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      throw const _NoCover();
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is CoverImage && listEquals(other.urls, urls);
  @override
  int get hashCode => Object.hashAll(urls);
}

class _NoCover implements Exception {
  const _NoCover();
}
