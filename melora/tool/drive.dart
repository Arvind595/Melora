// Melora with a remote control, for trying things out by script. It is a
// separate way to start the app and never part of a release.
//
//   flutter build windows --debug -t tool/drive.dart
//   melora.exe --drive=4455 --data-dir=C:\somewhere\empty
//   curl "http://127.0.0.1:4455/go?section=library"
//   curl "http://127.0.0.1:4455/shot?out=C:/somewhere/library.png"
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/main.dart' as app;
import 'package:melora/platform/bridge.dart';
import 'package:melora/ui/app_scope.dart';
import 'package:melora/ui/pages/scan_page.dart';
import 'package:melora/ui/panels/incoming_panel.dart';
import 'package:melora/ui/shell/shell.dart';
import 'package:melora/ui/shell/shell_controller.dart';

Future<void> main(List<String> arguments) async {
  final port = arguments.where((a) => a.startsWith('--drive=')).firstOrNull?.substring(8);
  await app.main(arguments);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, int.parse(port ?? '4455'));
  await for (final request in server) {
    try {
      final answer = await _run(request.uri.pathSegments.firstOrNull ?? '', request.uri.queryParameters, request);
      request.response.write('${answer ?? 'ok'}\n');
    } on Object catch (error, stack) {
      request.response
        ..statusCode = 500
        ..write('$error\n$stack\n');
    }
    await request.response.close();
  }
}

BuildContext get _shellContext {
  Element? found;
  void visit(Element element) {
    if (element.widget is Shell) found = element;
    if (found == null) element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(visit);
  return found!;
}

AppScope get _scope {
  AppScope? found;
  void visit(Element element) {
    if (element.widget case final AppScope scope) found = scope;
    if (found == null) element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(visit);
  return found!;
}

Future<Object?> _run(String command, Map<String, String> p, HttpRequest request) async {
  final scope = _scope;
  final services = scope.services, shell = scope.shell;
  T pick<T extends Enum>(List<T> values, String? name, T now) => name == null ? now : values.byName(name);
  switch (command) {
    case 'go':
      shell.go(Section.values.byName(p['section']!));
    case 'back':
      return shell.back();
    case 'open':
      final item = services.library.items.firstWhere((i) => i.title.toLowerCase().contains(p['title']!.toLowerCase()));
      shell.openEntity(item.entity);
    case 'set':
      shell.openSet(services.library.sets.firstWhere((s) => s.name.contains(p['name']!)).id);
    case 'search':
      shell.searchFor(p['q']!);
    case 'look':
      services.settings.update(
        (s) => s.copyWith(
          theme: pick(ThemeChoice.values, p['theme'], s.theme),
          accent: pick(AccentChoice.values, p['accent'], s.accent),
          material: pick(SurfaceMaterial.values, p['material'], s.material),
          background: pick(DetailBackground.values, p['background'], s.background),
          libraryView: pick(LibraryView.values, p['view'], s.libraryView),
          motion: p['motion'] == null ? s.motion : p['motion'] == 'true',
          sound: p['sound'] == null ? s.sound : p['sound'] == 'true',
        ),
      );
    case 'share':
      final text = p['text'] ?? await utf8.decodeStream(request);
      // ignore: use_build_context_synchronously
      unawaited(receiveShared(_shellContext, text, setId: p['set']));
    case 'code':
      // What the camera would have seen, from a picture file.
      final file = File(p['file']!), bytes = await file.readAsBytes();
      // ignore: use_build_context_synchronously
      unawaited(takePicture(_shellContext, PickedFile(file.uri.pathSegments.last, bytes)));
    case 'import':
      final status = services.imports;
      return '${status.readingFrom ?? '-'} ${status.problem ?? '-'} ${status.job?.done}/${status.job?.rows.length}';
    case 'load':
      final backup = Backup.parse(await File(p['file']!).readAsString());
      final before = services.library.length;
      services.library.importAll(backup.items, backup.sets);
      return services.library.length - before;
    case 'library':
      return jsonEncode({
        'items': services.library.length,
        'sets': services.library.sets.length,
        'titles': [for (final item in services.library.items) '${item.title} ${item.rating} ${item.notes}'],
      });
    case 'sync':
      if (p['now'] != null) await services.sync.syncNow();
      final status = services.sync.status;
      return '$status';
    case 'rate':
      final item = services.library.items.firstWhere((i) => i.title.contains(p['title']!));
      services.library.rate(item.key, int.parse(p['stars']!));
    case 'remove':
      final item = services.library.items.firstWhere((i) => i.title.contains(p['title']!));
      services.library.remove([item.key]);
    case 'tap':
      await _tap(Offset(double.parse(p['x']!), double.parse(p['y']!)));
    case 'press':
      return _press(p['label']!, int.parse(p['n'] ?? '0'));
    case 'hover':
      _hover(Offset(double.parse(p['x']!), double.parse(p['y']!)));
    case 'scroll':
      _scroll(double.parse(p['by']!), p['x'], p['y']);
    case 'type':
      _type(p['text'] ?? await utf8.decodeStream(request));
    case 'focus':
      final node = FocusManager.instance.primaryFocus;
      final parents = <String>[];
      node?.context?.visitAncestorElements((e) {
        parents.add('${e.widget.runtimeType}');
        return parents.length < 14;
      });
      return '$node ${node?.rect} mode ${FocusManager.instance.highlightMode}\n${parents.join(' < ')}';
    case 'words':
      return _words().join('\n');
    case 'shot':
      final view = RendererBinding.instance.renderViews.first;
      await WidgetsBinding.instance.endOfFrame;
      // ignore: invalid_use_of_protected_member
      final layer = view.layer! as OffsetLayer;
      final scale = double.parse(p['scale'] ?? '1');
      final image = await layer.toImage(Offset.zero & view.size * view.flutterView.devicePixelRatio, pixelRatio: scale);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(p['out']!).writeAsBytes(png!.buffer.asUint8List());
      return '${image.width}x${image.height}';
    case 'frames':
      // How long frames take while the page scrolls up and down.
      final timings = <ui.FrameTiming>[];
      final page = _scrollable();
      final from = page?.pixels ?? 0;
      final ticker = Ticker((t) => page?.jumpTo(from + 300 * (1 - math.cos(t.inMilliseconds / 260))));
      if (page != null) unawaited(ticker.start());
      void collect(List<ui.FrameTiming> more) => timings.addAll(more);
      WidgetsBinding.instance.addTimingsCallback(collect);
      await Future<void>.delayed(Duration(milliseconds: int.parse(p['ms'] ?? '2000')));
      WidgetsBinding.instance.removeTimingsCallback(collect);
      ticker.dispose();
      String spread(int Function(ui.FrameTiming) of) {
        final all = [for (final t in timings) of(t)]..sort();
        if (all.isEmpty) return '-';
        return '${(all[all.length ~/ 2] / 1000).toStringAsFixed(1)}/${(all[all.length * 9 ~/ 10] / 1000).toStringAsFixed(1)}';
      }
      return '${timings.length} frames, build ${spread((t) => t.buildDuration.inMicroseconds)} ms, '
          'raster ${spread((t) => t.rasterDuration.inMicroseconds)} ms (median/90%)';
    case 'cost':
      // Draws the screen again and again and reads it back, which also works
      // while the window is covered.
      final view = RendererBinding.instance.renderViews.first;
      // ignore: invalid_use_of_protected_member
      final layer = view.layer! as OffsetLayer;
      final times = <int>[];
      for (var i = 0; i < 12; i++) {
        final clock = Stopwatch()..start();
        final image = await layer.toImage(Offset.zero & view.size * view.flutterView.devicePixelRatio);
        await image.toByteData();
        image.dispose();
        times.add(clock.elapsedMicroseconds);
      }
      times.sort();
      return '${(times[6] / 1000).toStringAsFixed(1)} ms (best ${(times.first / 1000).toStringAsFixed(1)})';
    case 'wait':
      await Future<void>.delayed(Duration(milliseconds: int.parse(p['ms'] ?? '500')));
    default:
      throw ArgumentError('Unknown command "$command"');
  }
  return null;
}

/// The page on show, for scrolling it.
ScrollPosition? _scrollable() {
  ScrollPosition? found;
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Offstage && widget.offstage) return;
    if (element case StatefulElement(state: final ScrollableState state)
        when state.axisDirection == AxisDirection.down) {
      final box = state.context.findRenderObject();
      if (box is RenderBox && box.hasSize && box.size.height > 400) found = state.position;
    }
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(visit);
  return found;
}

var _pointer = 9000;

Future<void> _tap(Offset at) async {
  final id = _pointer++;
  final binding = GestureBinding.instance;
  binding.handlePointerEvent(PointerDownEvent(pointer: id, position: at, viewId: _view));
  await Future<void>.delayed(const Duration(milliseconds: 60));
  binding.handlePointerEvent(PointerUpEvent(pointer: id, position: at, viewId: _view));
}

int get _view => WidgetsBinding.instance.platformDispatcher.views.first.viewId;

var _hoverAt = Offset.zero;
void _hover(Offset at) {
  GestureBinding.instance.handlePointerEvent(
    PointerHoverEvent(position: at, delta: at - _hoverAt, kind: PointerDeviceKind.mouse, viewId: _view),
  );
  _hoverAt = at;
}

void _scroll(double by, String? x, String? y) {
  final view = RendererBinding.instance.renderViews.first;
  final at = x == null
      ? Offset(view.size.width * 0.6, view.size.height * 0.6)
      : Offset(double.parse(x), double.parse(y!));
  GestureBinding.instance.handlePointerEvent(
    PointerScrollEvent(position: at, scrollDelta: Offset(0, by), viewId: _view),
  );
}

/// Everything with a visible label, and where it is.
List<(String, Rect)> _labels() {
  final found = <(String, Rect)>[];
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Offstage && widget.offstage) return;
    final words = switch (widget) {
      Text(:final data, :final textSpan) => data ?? textSpan?.toPlainText(),
      Tooltip(:final message) => message,
      Semantics(:final properties) => properties.label,
      _ => null,
    };
    if (words != null && words.isNotEmpty) {
      if (element.renderObject case final RenderBox box when box.attached && box.hasSize) {
        found.add((words, box.localToGlobal(Offset.zero) & box.size));
      }
    }
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(visit);
  return found;
}

Iterable<String> _words() => [
  for (final (words, box) in _labels())
    '${box.left.round()},${box.top.round()} ${box.width.round()}x${box.height.round()} ${words.replaceAll('\n', ' / ')}',
];

Future<String> _press(String label, int which) async {
  final view = RendererBinding.instance.renderViews.first;
  final screen = Offset.zero & view.size;
  final all = [
    for (final (words, box) in _labels())
      if (words == label && screen.contains(box.center)) box,
  ];
  // Things on top come later in the tree.
  final box = all.reversed.elementAt(which);
  await _tap(box.center);
  return '${box.center}';
}

void _type(String text) {
  final focus = FocusManager.instance.primaryFocus?.context;
  final state = focus?.findAncestorStateOfType<EditableTextState>();
  if (state == null) throw StateError('Nothing to type into');
  state.userUpdateTextEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
    SelectionChangedCause.keyboard,
  );
}
