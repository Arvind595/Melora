import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/json.dart';
import '../data/settings.dart' show SurfaceMaterial;
import '../players/services.dart';
import '../sync/desktop_auth.dart' show SecretStore;

class PickedFile {
  const PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;

  static PickedFile? from(Object? raw) => switch (asMap(raw)) {
    {'name': final String name, 'bytes': final Uint8List bytes} => PickedFile(name, bytes),
    _ => null,
  };
}

/// An uncompressed picture, four bytes per pixel.
class Pixels {
  const Pixels(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width, height;

  static Pixels? from(Object? raw) => switch (asMap(raw)) {
    {'pixels': final Uint8List bytes, 'width': final int width, 'height': final int height}
        when bytes.length == width * height * 4 =>
      Pixels(bytes, width, height),
    _ => null,
  };
}

/// Something another app sent to Melora.
class Incoming {
  const Incoming({this.text, this.subject, this.setId, this.file, this.unreadable = false, this.action});
  final String? text, subject;

  /// The set that was picked in the share sheet.
  final String? setId;
  final PickedFile? file;

  /// Whether there was a file that can't be opened.
  final bool unreadable;

  /// What a shortcut or widget asks for, such as "search".
  final String? action;

  static Incoming? from(Object? raw) {
    final map = asMap(raw);
    if (map == null) return null;
    return Incoming(
      text: asText(map['text']),
      subject: asText(map['subject']),
      setId: asText(map['set']),
      file: PickedFile.from(map['file']),
      unreadable: map['unreadable'] == true,
      action: asText(map['action']),
    );
  }
}

/// What the app needs from Android and Windows beyond Flutter itself. Both
/// sides answer the same channel; see MainActivity.kt and platform_channel.cpp.
class PlatformBridge {
  const PlatformBridge();

  static const _channel = MethodChannel('melora/platform');

  /// Opens a web address. Android apps can claim addresses; with [inBrowser]
  /// the default browser gets it anyway.
  Future<bool> openUrl(String url, {bool inBrowser = false}) => _ask('openUrl', {'url': url, 'browser': inBrowser});

  /// Opens a link to a music service, in its app when [preferApp] is set and
  /// the app is installed.
  Future<bool> openLink(ServiceLink link, {required bool preferApp}) async {
    if (preferApp) {
      if (Platform.isAndroid && link.service.androidPackage != null) {
        if (await _ask('openUrl', {'url': link.url, 'package': link.service.androidPackage})) return true;
      }
      if (Platform.isWindows && link.appUri != null) {
        if (await _ask('openUrl', {'url': link.appUri})) return true;
      }
    }
    return openUrl(link.url, inBrowser: !preferApp);
  }

  /// Lets the user choose where to save a file. False when they cancel.
  Future<bool> saveText({required String name, required String mime, required String text}) =>
      _ask('saveFile', {'name': name, 'mime': mime, 'bytes': Uint8List.fromList(_utf8(text))});

  /// The same for a picture.
  Future<bool> savePicture({required String name, required Uint8List png}) =>
      _ask('saveFile', {'name': name, 'mime': 'image/png', 'bytes': png});

  /// Lets the user pick a file, and returns its name and what is in it. Android
  /// goes by the [mime] type, Windows by the [extensions].
  Future<PickedFile?> openFile({required String kind, required List<String> extensions, String mime = '*/*'}) async =>
      PickedFile.from(await _call<Object>('openFile', {'kind': kind, 'extensions': extensions, 'mime': mime}));

  /// A picture that was copied, such as a screenshot of a code. Windows only.
  Future<Pixels?> copiedPicture() async =>
      Platform.isWindows ? Pixels.from(await _call<Object>('copiedPicture')) : null;

  /// Switches the webcam on. Windows only: on Android the camera comes with the
  /// scanner.
  Future<void> openCamera() => _call<bool>('openCamera');

  /// The newest picture from the webcam, or null when there is no new one yet.
  /// Throws a [PlatformException] with the code none, denied, busy or failed when
  /// the camera can't be used.
  Future<Pixels?> cameraPicture() async => Pixels.from(await _call<Object>('cameraPicture'));

  Future<void> closeCamera() => _call<bool>('closeCamera');

  /// Calls [receive] for everything other apps hand over: shared links and
  /// text, files opened with Melora or dropped on its window.
  void listen(void Function(Incoming incoming) receive) {
    _channel.setMethodCallHandler((call) async {
      final incoming = call.method == 'incoming' ? Incoming.from(call.arguments) : null;
      if (incoming != null) receive(incoming);
    });
    // What the app was started with is waiting.
    unawaited(_ask('ready'));
  }

  /// Starts a downloaded version. Answers "started", or "permission" when
  /// Android first wants to know whether Melora may install apps.
  Future<String?> install(File file) async {
    try {
      return await _call<String>('install', {'path': file.path});
    } on PlatformException {
      return null;
    }
  }

  /// Draws the home screen widgets again, from the files in their folder.
  Future<void> refreshWidgets() => _ask('refreshWidgets');

  /// Offers sets as targets in Android's share sheet, most useful first.
  Future<void> offerSets(List<({String id, String name, int color})> sets) async {
    if (!Platform.isAndroid) return;
    await _ask('offerSets', {
      'sets': [
        for (final set in sets) {'id': set.id, 'name': set.name, 'color': set.color},
      ],
    });
  }

  /// Plays a short WAV sound.
  Future<void> play(Uint8List wav) async {
    try {
      await _call<bool>('playSound', {'bytes': wav});
    } on PlatformException {
      // Feedback only. Some devices have no audio output available.
    }
  }

  /// Offers text, and with it a picture, to other apps through Android's share
  /// sheet.
  Future<bool> share(String text, {Uint8List? png}) => _ask('share', {'text': text, 'png': png});

  /// Android's account picker. Null when the user backs out.
  Future<String?> pickGoogleAccount(String? current) => _call<String>('pickGoogleAccount', {'current': current});

  /// Folders and facts needed before the app can start.
  Future<Map<String, Object?>> environment() async =>
      (await _call<Map<Object?, Object?>>('environment'))?.cast<String, Object?>() ?? const {};

  /// Matches the Windows title bar to the app's own colours. True when Windows
  /// draws the material behind the whole window by itself.
  Future<bool> styleWindow({
    required int background,
    required int text,
    required bool dark,
    required SurfaceMaterial material,
  }) async {
    if (!Platform.isWindows) return false;
    return _ask('styleWindow', {
      'background': background,
      'text': text,
      'dark': dark,
      'backdrop': switch (material) {
        SurfaceMaterial.mica => 'mica',
        SurfaceMaterial.acrylic => 'acrylic',
        _ => 'none',
      },
    });
  }

  /// Shrinks the window to a small one without a frame that stays above all
  /// others, or with null makes it what it was before.
  Future<void> miniWindow(({int width, int height})? size) async {
    if (!Platform.isWindows) return;
    await _ask('miniWindow', {'on': size != null, 'width': size?.width ?? 0, 'height': size?.height ?? 0});
  }

  /// Lets the window follow the mouse until its button is released.
  Future<void> dragWindow() => _ask('dragWindow');

  Future<void> closeWindow() => _ask('closeWindow');

  /// Brings the window forward after signing in through the browser.
  Future<void> focusWindow() async {
    if (Platform.isWindows) await _ask('focusWindow');
  }

  Future<bool> _ask(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _call<bool>(method, arguments) ?? false;
    } on PlatformException catch (error) {
      debugPrint('melora/platform $method: ${error.message}');
      return false;
    }
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) => _channel.invokeMethod<T>(method, arguments);

  static List<int> _utf8(String text) => const Utf8Codec().encode(text);
}

/// Keeps the Google sign-in in a file only this Windows user can decrypt.
class WindowsSecretStore implements SecretStore {
  const WindowsSecretStore(this._file);
  final File _file;

  static const _channel = PlatformBridge._channel;

  @override
  Future<String?> read() async {
    if (!_file.existsSync()) return null;
    try {
      final plain = await _channel.invokeMethod<Uint8List>('unprotect', {'bytes': await _file.readAsBytes()});
      return plain == null ? null : const Utf8Codec().decode(plain);
    } on PlatformException {
      // Copied from another PC or user account: useless here.
      return null;
    }
  }

  @override
  Future<void> write(String? value) async {
    if (value == null) {
      if (_file.existsSync()) await _file.delete();
      return;
    }
    final sealed = await _channel.invokeMethod<Uint8List>('protect', {
      'bytes': Uint8List.fromList(const Utf8Codec().encode(value)),
    });
    await _file.writeAsBytes(sealed!, flush: true);
  }
}
