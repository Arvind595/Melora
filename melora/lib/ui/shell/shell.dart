import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../import/link_reader.dart';
import '../../platform/bridge.dart';
import '../../share/code_reader.dart';
import '../app_scope.dart';
import '../pages/home_page.dart';
import '../pages/import_page.dart';
import '../pages/library_page.dart';
import '../pages/scan_page.dart';
import '../pages/search_page.dart';
import '../pages/sets_page.dart';
import '../pages/settings_page.dart';
import '../panels/incoming_panel.dart';
import '../panels/restore_panel.dart';
import '../panels/shortcuts_panel.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/page.dart';
import 'mini_window.dart';
import 'navigation.dart';
import 'page_route.dart';
import 'search_field.dart';
import 'shell_controller.dart';
import 'toast_host.dart';

/// The frame around every page. One layout for phones, one for windows, with
/// the pages themselves moving between the two untouched.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final ShellController _shell = context.shell;
  final _sections = GlobalKey();
  final _focus = FocusNode(debugLabel: 'Shell');

  @override
  void initState() {
    super.initState();
    // Not before the first page is there to show it on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.app.bridge.listen(_receive);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// Something came from outside: shared, dropped, opened with Melora, or asked
  /// for by a shortcut.
  void _receive(Incoming incoming) {
    if (!mounted) return;
    // Whatever was open makes way.
    _shell.mini.value = false;
    Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    if (incoming.file case final file? when isPicture(file)) {
      unawaited(takePicture(context, file));
    } else if (incoming.file case final file?) {
      _shell.go(Section.import);
      final order = context.app.settings.value.importOrder;
      final backup = context.app.imports.openFile(file.name, file.bytes, order: order);
      if (backup != null) unawaited(restoreBackup(context, backup));
    } else if (incoming.unreadable) {
      _shell.say('That file can’t be opened', isError: true);
    } else if (incoming.action case final action?) {
      _do(action);
    } else if (incoming.text case final text?) {
      unawaited(receiveShared(context, text, subject: incoming.subject, setId: incoming.setId));
    }
  }

  void _do(String action) {
    if (action.startsWith('set/')) {
      _shell.openSet(action.substring(4));
    } else if (action.startsWith('item/')) {
      final item = context.app.library.item(action.substring(5));
      item == null ? _shell.say('That is no longer in your library') : _shell.openEntity(item.entity);
    } else if (action == 'library') {
      _shell.openLibrary(const LibraryFilter());
    } else if (action == 'search') {
      _shell.focusSearch();
    } else if (action == 'scan') {
      unawaited(showScanner(context));
    }
  }

  /// Ctrl+V outside a text field takes in a link or a list of songs.
  Future<void> _paste() async {
    final bridge = context.app.bridge;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (text.trim().isEmpty) {
      // A screenshot of a code, perhaps.
      final picture = await bridge.copiedPicture();
      final code = picture == null ? null : await CodeReader.inFrame(picture.bytes, picture.width, picture.height);
      if (!mounted || picture == null) return;
      code == null ? _shell.say('There is no code in the copied picture') : await takeCode(context, code);
      return;
    }
    if (!mounted) return;
    if (LinkReader.isLink(text)) {
      await receiveShared(context, text);
    } else if (text.trim().contains('\n')) {
      unawaited(context.app.imports.openText(text, order: context.app.settings.value.importOrder));
      _shell.go(Section.import);
    }
  }

  bool get _typing => FocusManager.instance.primaryFocus?.context?.widget is EditableText;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keys.isControlPressed && !keys.isAltPressed) {
      final number = key.keyId - LogicalKeyboardKey.digit1.keyId;
      if (number >= 0 && number < Section.values.length) {
        _shell.go(Section.values[number]);
      } else if (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.keyF) {
        _shell.focusSearch();
      } else if (key == LogicalKeyboardKey.comma) {
        _shell.go(Section.settings);
      } else if (key == LogicalKeyboardKey.keyV && !_typing) {
        unawaited(_paste());
      } else if (key == LogicalKeyboardKey.keyR) {
        unawaited(context.app.sync.syncNow());
      } else if (key == LogicalKeyboardKey.keyM && Platform.isWindows) {
        _shell.mini.value = true;
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f5) {
      unawaited(context.app.sync.syncNow());
      return KeyEventResult.handled;
    }
    if (keys.isAltPressed && key == LogicalKeyboardKey.arrowLeft) {
      _shell.back();
      return KeyEventResult.handled;
    }
    if (_typing) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      return _shell.back() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (event.character == '/') {
      _shell.focusSearch();
      return KeyEventResult.handled;
    }
    if (event.character == '?') {
      unawaited(showShortcuts(context));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => MiniSwitch(child: Builder(builder: _frame));

  Widget _frame(BuildContext context) {
    final compact = context.isCompact;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final icons = dark ? Brightness.light : Brightness.dark;
    final media = MediaQuery.of(context);
    // The keyboard pushes the page up. The bar stays behind it.
    final typing = media.viewInsets.bottom > 80;
    final side = compact ? 0.0 : Sidebar.inset(context);
    final below = compact ? (typing ? 0.0 : BottomBar.inset(context)) : 12.0;

    // Pages reach under the bars and keep clear of them by their padding.
    final pages = MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: compact ? media.padding.top : 0, bottom: below),
        viewInsets: EdgeInsets.zero,
      ),
      child: _Sections(key: _sections, shell: _shell),
    );

    return AnnotatedRegion(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        statusBarIconBrightness: icons,
        systemNavigationBarIconBrightness: icons,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      ),
      child: ListenableBuilder(
        listenable: _shell,
        builder: (context, child) => PopScope(
          canPop: !_shell.canGoBack,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) _shell.back();
          },
          child: child!,
        ),
        child: Listener(
          onPointerDown: (event) {
            if (event.buttons & kBackMouseButton != 0) _shell.back();
          },
          child: Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: LayoutBuilder(
                builder: (context, box) {
                  final width = box.maxWidth - side;
                  return Stack(
                    children: [
                      Positioned.fill(left: side, child: pages),
                      if (!compact) ...[
                        Positioned(
                          left: side + pageGutter(width),
                          top: 0,
                          width: searchFieldWidth(width),
                          height: topRowHeight,
                          child: const _TopRow(),
                        ),
                        Positioned(left: 0, top: 0, bottom: 0, child: Sidebar(wide: context.isExpanded)),
                      ] else
                        AnimatedPositioned(
                          duration: context.motion(220),
                          curve: MeloraCurves.emphasized,
                          left: 0,
                          right: 0,
                          bottom: typing ? -120 : 0,
                          child: const BottomBar(),
                        ),
                      Positioned(
                        left: side + 14,
                        right: 14,
                        bottom: below + 12,
                        child: const Center(child: ToastHost()),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Back and search, at the top of every page on desktop.
class _TopRow extends StatelessWidget {
  const _TopRow();

  @override
  Widget build(BuildContext context) {
    final shell = context.shell;
    return ListenableBuilder(
      listenable: shell,
      builder: (context, field) => Row(
        children: [
          AnimatedContainer(
            duration: context.motion(260),
            curve: MeloraCurves.emphasized,
            width: shell.canGoBack ? 50 : 0,
            child: AnimatedOpacity(
              opacity: shell.canGoBack ? 1 : 0,
              duration: context.motion(180),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: MeloraIconButton(
                  LucideIcons.arrowLeft,
                  tooltip: 'Back',
                  filled: true,
                  onPressed: shell.canGoBack ? shell.back : null,
                ),
              ),
            ),
          ),
          Expanded(child: field!),
        ],
      ),
      child: const SearchField(showShortcut: true),
    );
  }
}

/// Every section's own stack of pages. A section is created when first visited
/// and kept from then on.
class _Sections extends StatefulWidget {
  const _Sections({required this.shell, super.key});
  final ShellController shell;

  @override
  State<_Sections> createState() => _SectionsState();
}

class _SectionsState extends State<_Sections> {
  final _visited = <Section>{};
  final _heroes = {for (final section in Section.values) section: MaterialApp.createMaterialHeroController()};

  static Widget _root(Section section) => switch (section) {
    Section.home => const HomePage(),
    Section.search => const SearchPage(),
    Section.library => const LibraryPage(),
    Section.sets => const SetsPage(),
    Section.import => const ImportPage(),
    Section.settings => const SettingsPage(),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.shell,
    builder: (context, _) {
      final current = widget.shell.current;
      _visited.add(current);
      return Stack(
        fit: StackFit.expand,
        children: [
          for (final section in Section.values)
            if (_visited.contains(section))
              Offstage(
                key: ValueKey(section),
                offstage: section != current,
                child: TickerMode(
                  enabled: section == current,
                  child: ExcludeFocus(
                    excluding: section != current,
                    child: _Arriving(
                      active: section == current,
                      child: HeroControllerScope(
                        controller: _heroes[section]!,
                        child: Navigator(
                          key: widget.shell.navigators[section],
                          observers: [_Depth(section, widget.shell)],
                          onGenerateRoute: (_) => MeloraRoute<void>((_) => _root(section)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      );
    },
  );
}

/// A short fade when a section comes to the front.
class _Arriving extends StatefulWidget {
  const _Arriving({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_Arriving> createState() => _ArrivingState();
}

class _ArrivingState extends State<_Arriving> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  @override
  void didUpdateWidget(_Arriving old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !context.reducedMotion) _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOut),
    child: AnimatedBuilder(
      animation: _fade,
      builder: (context, child) =>
          Transform.translate(offset: Offset(0, 14 * (1 - MeloraCurves.enter.transform(_fade.value))), child: child),
      child: widget.child,
    ),
  );
}

class _Depth extends NavigatorObserver {
  _Depth(this.section, this.shell);
  final Section section;
  final ShellController shell;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) shell.depthChanged(section, 1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => shell.depthChanged(section, -1);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => shell.depthChanged(section, -1);
}
