import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_services.dart';
import 'core/format.dart';
import 'data/settings.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/shell/catalog_search.dart';
import 'ui/shell/shell.dart';
import 'ui/shell/shell_controller.dart';
import 'ui/theme/ambience.dart';
import 'ui/theme/backdrop.dart';
import 'ui/theme/theme.dart';

class MeloraApp extends StatefulWidget {
  const MeloraApp(this.services, {super.key});
  final AppServices services;

  @override
  State<MeloraApp> createState() => _MeloraAppState();
}

class _MeloraAppState extends State<MeloraApp> {
  late final AppServices _app = widget.services;
  late final _shell = ShellController(CatalogSearch(_app.catalog, _app.settings));
  late final _darkroom = Darkroom(_app.covers.load);
  late final AppLifecycleListener _lifecycle;
  HomeScreen? _homeScreen;

  @override
  void initState() {
    super.initState();
    _showFocusFor(keyboard: false);
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _app.covers.retryFailed();
        _app.sync.start();
        unawaited(_app.sync.syncNow());
      },
      onHide: () {
        _app.sync.pause();
        _homeScreen?.flush();
      },
      onExitRequested: () async {
        // A last chance for edits made a moment ago.
        await _app.sync.flush(const Duration(seconds: 4));
        return AppExitResponse.exit;
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _app.started();
      if (_app.widgets case final folder?) {
        _homeScreen = HomeScreen(
          library: _app.library,
          settings: _app.settings,
          covers: _app.covers,
          folder: folder,
          refresh: _app.bridge.refreshWidgets,
          offerSets: _app.bridge.offerSets,
        )..start();
      }
      if (_app.broughtOver > 0) {
        _shell.say('Brought over ${plural(_app.broughtOver, 'item')} from the earlier Melora');
      }
    });
  }

  /// Focus rings are for people who move around with the keyboard. After a click
  /// or a touch they would only be in the way.
  static void _showFocusFor({required bool keyboard}) => FocusManager.instance.highlightStrategy = keyboard
      ? FocusHighlightStrategy.alwaysTraditional
      : FocusHighlightStrategy.alwaysTouch;

  static bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        {
          PhysicalKeyboardKey.tab,
          PhysicalKeyboardKey.arrowUp,
          PhysicalKeyboardKey.arrowDown,
          PhysicalKeyboardKey.arrowLeft,
          PhysicalKeyboardKey.arrowRight,
          PhysicalKeyboardKey.select,
          PhysicalKeyboardKey.gameButtonA,
        }.contains(event.physicalKey)) {
      _showFocusFor(keyboard: true);
    }
    return false;
  }

  static void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _showFocusFor(keyboard: false);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _lifecycle.dispose();
    _homeScreen?.dispose();
    _shell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    services: _app,
    shell: _shell,
    child: ListenableBuilder(
      listenable: _app.settings,
      builder: (context, _) {
        final settings = _app.settings.value;
        return MaterialApp(
          title: 'Melora',
          debugShowCheckedModeBanner: false,
          theme: meloraTheme(Brightness.light, settings.accent, settings.material),
          darkTheme: meloraTheme(Brightness.dark, settings.accent, settings.material),
          themeMode: switch (settings.theme) {
            ThemeChoice.system => ThemeMode.system,
            ThemeChoice.light => ThemeMode.light,
            ThemeChoice.dark => ThemeMode.dark,
          },
          themeAnimationDuration: settings.motion ? const Duration(milliseconds: 320) : Duration.zero,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              // One switch for all movement: the app's own or the system's.
              data: media.copyWith(disableAnimations: media.disableAnimations || !settings.motion),
              child: _Room(ambience: _shell.ambience, darkroom: _darkroom, choice: settings.background, child: child!),
            );
          },
          home: const Shell(),
        );
      },
    ),
  );
}

/// Puts the backdrop behind everything, and dresses the Windows title bar to
/// match. Windows 11 can draw Mica and Acrylic itself, straight from the
/// wallpaper. Everywhere else Melora paints them.
class _Room extends StatefulWidget {
  const _Room({required this.ambience, required this.darkroom, required this.choice, required this.child});
  final Ambience ambience;
  final Darkroom darkroom;
  final DetailBackground choice;
  final Widget child;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  (Brightness, SurfaceMaterial)? _asked;
  bool _fromSystem = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final look = (Theme.of(context).brightness, context.material);
    if (look == _asked) return;
    _asked = look;
    unawaited(_dress(look));
  }

  Future<void> _dress((Brightness, SurfaceMaterial) look) async {
    final (brightness, material) = look;
    final c = MeloraColors.of(brightness, AccentChoice.violet);
    final fromSystem = await context.app.bridge.styleWindow(
      background: (material == SurfaceMaterial.solid ? c.surface : c.canvas).toARGB32(),
      text: c.ink2.toARGB32(),
      dark: brightness == Brightness.dark,
      material: material,
    );
    if (mounted && look == _asked && fromSystem != _fromSystem) setState(() => _fromSystem = fromSystem);
  }

  @override
  Widget build(BuildContext context) => Backdrop(
    ambience: widget.ambience,
    darkroom: widget.darkroom,
    choice: widget.choice,
    systemBackdrop: _fromSystem,
    child: widget.child,
  );
}
