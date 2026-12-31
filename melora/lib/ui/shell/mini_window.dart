import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/text.dart';
import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/cover.dart';
import 'shell_controller.dart';
import 'toast_host.dart';

/// Swaps the whole app for the small window and back. The app stays as it was
/// behind it, at the size it had, so nothing is lost on the way.
class MiniSwitch extends StatefulWidget {
  const MiniSwitch({required this.child, super.key});
  final Widget child;

  @override
  State<MiniSwitch> createState() => _MiniSwitchState();
}

class _MiniSwitchState extends State<MiniSwitch> {
  late final ShellController _shell = context.shell;

  /// Whether the small window is on show, and how large the app was before.
  bool _mini = false;
  late MediaQueryData _before;

  @override
  void initState() {
    super.initState();
    _shell.mini.addListener(_change);
  }

  @override
  void dispose() {
    _shell.mini.removeListener(_change);
    super.dispose();
  }

  Future<void> _change() async {
    final mini = _shell.mini.value;
    if (mini == _mini) return;
    final bridge = context.app.bridge;
    if (mini) {
      setState(() {
        _before = MediaQuery.of(context);
        _mini = true;
      });
      // Not before the app has made way. It isn't made for so little room.
      await WidgetsBinding.instance.endOfFrame;
      await bridge.miniWindow(MiniWindow.size);
    } else {
      await bridge.miniWindow(null);
      if (mounted) setState(() => _mini = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = _mini ? _before.size : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: _mini,
          child: TickerMode(
            enabled: !_mini,
            child: ExcludeFocus(
              excluding: _mini,
              child: OverflowBox(
                minWidth: size?.width,
                maxWidth: size?.width,
                minHeight: size?.height,
                maxHeight: size?.height,
                child: MediaQuery(data: _mini ? _before : MediaQuery.of(context), child: widget.child),
              ),
            ),
          ),
        ),
        if (_mini) const MiniWindow(),
      ],
    );
  }
}

/// The app at its smallest, for a corner of the screen: a record to rediscover,
/// what was saved last, and a search through the library. Pressing a record
/// plays it.
class MiniWindow extends StatefulWidget {
  const MiniWindow({super.key});

  static const size = (width: 372, height: 332);

  @override
  State<MiniWindow> createState() => _MiniWindowState();
}

class _MiniWindowState extends State<MiniWindow> with SingleTickerProviderStateMixin {
  late final ShellController _shell = context.shell;
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  final _random = math.Random();
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'Library search');
  final _window = FocusNode(debugLabel: 'Small window');
  final _list = ScrollController();

  /// The record on show.
  String? _key;

  /// The search result the arrow keys are at.
  int _at = 0;

  static const _rowHeight = 56.0;

  @override
  void initState() {
    super.initState();
    _another();
  }

  @override
  void dispose() {
    _open.dispose();
    _text.dispose();
    _focus.dispose();
    _window.dispose();
    _list.dispose();
    super.dispose();
  }

  void _another() {
    final pool = [
      for (final item in context.app.library.items)
        if (SleeveWithDisc.hasDisc(item.type) && item.key != _key) item.key,
    ];
    if (pool.isNotEmpty) setState(() => _key = pool[_random.nextInt(pool.length)]);
    _open.forward(from: 0);
  }

  List<LibraryItem> get _found {
    final library = context.app.library, text = _text.text;
    return [
      for (final item in library.items)
        if (containsWords(library.searchText(item), text)) item,
    ].take(30).toList();
  }

  void _typed(String _) {
    setState(() => _at = 0);
    if (_list.hasClients) _list.jumpTo(0);
  }

  void _clear() {
    _text.clear();
    setState(() => _at = 0);
  }

  void _move(int by) {
    final last = _found.length - 1;
    if (last < 0) return;
    setState(() => _at = (_at + by).clamp(0, last));
    if (!_list.hasClients) return;
    final view = _list.position.viewportDimension, top = _at * _rowHeight;
    final target = _list.offset.clamp(top + _rowHeight - view, top);
    if (target != _list.offset) {
      _list.animateTo(target, duration: context.motion(140), curve: Curves.easeOut);
    }
  }

  void _submit() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final found = _found;
    found.isEmpty ? _shell.searchFor(text) : unawaited(context.openIn(found[_at].entity));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final searching = _text.text.isNotEmpty;
    if (key == LogicalKeyboardKey.arrowDown && searching) {
      _move(1);
    } else if (key == LogicalKeyboardKey.arrowUp && searching) {
      _move(-1);
    } else if (key == LogicalKeyboardKey.escape) {
      searching ? _clear() : _shell.mini.value = false;
    } else if (HardwareKeyboard.instance.isControlPressed && key == LogicalKeyboardKey.keyM) {
      _shell.mini.value = false;
    } else if (HardwareKeyboard.instance.isControlPressed &&
        (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.keyF)) {
      _focus.requestFocus();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final library = context.app.library, bridge = context.app.bridge;
    return TweenAnimationBuilder(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: context.motion(280),
      curve: MeloraCurves.enter,
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Focus(
        focusNode: _window,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: ListenableBuilder(
            listenable: library,
            builder: (context, _) {
              final searching = _text.text.trim().isNotEmpty;
              return Stack(
                children: [
                  // Everything that isn't a control moves the window.
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => unawaited(bridge.dragWindow()),
                      onDoubleTap: () => _shell.mini.value = false,
                    ),
                  ),
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 8, 10),
                        child: Row(
                          children: [
                            Expanded(child: _field(context)),
                            const SizedBox(width: 6),
                            MeloraIconButton(
                              LucideIcons.maximize2,
                              tooltip: 'Full window',
                              size: 34,
                              iconSize: 16,
                              onPressed: () => _shell.mini.value = false,
                            ),
                            MeloraIconButton(
                              LucideIcons.x,
                              tooltip: 'Close Melora',
                              size: 34,
                              iconSize: 18,
                              onPressed: bridge.closeWindow,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: context.motion(200),
                          child: searching
                              ? KeyedSubtree(key: const ValueKey('found'), child: _results(context))
                              : library.isEmpty
                              ? const _Nothing()
                              : KeyedSubtree(key: const ValueKey('records'), child: _records(context)),
                        ),
                      ),
                    ],
                  ),
                  const Positioned(left: 10, right: 10, bottom: 10, child: Center(child: ToastHost())),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _field(BuildContext context) {
    final c = context.colors;
    return Pane(
      kind: PaneKind.chrome,
      radius: 20,
      child: Container(
        height: 40,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.line),
        ),
        padding: const EdgeInsets.only(left: 13),
        child: Row(
          children: [
            Icon(LucideIcons.search, size: 17, color: c.ink3),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _text,
                focusNode: _focus,
                onChanged: _typed,
                onSubmitted: (_) {
                  _submit();
                  _focus.requestFocus();
                },
                style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink, height: 1.3),
                decoration: InputDecoration(
                  hintText: 'Find in your library',
                  filled: false,
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintStyle: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink3, height: 1.3),
                ),
              ),
            ),
            if (_text.text.isNotEmpty)
              MeloraIconButton(LucideIcons.x, tooltip: 'Clear search', size: 32, iconSize: 15, onPressed: _clear),
          ],
        ),
      ),
    );
  }

  Widget _records(BuildContext context) {
    final c = context.colors;
    final library = context.app.library;
    final item = library.item(_key ?? '') ?? library.items.first;
    final entity = item.entity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 16, 0),
          child: Row(
            children: [
              Pressable(
                onTap: () => context.openIn(entity),
                onSecondaryTap: (at) => context.showItemMenu(entity, at: at),
                label: 'Play ${entity.fullName}',
                radius: 8,
                give: 0.97,
                builder: (context, _) => SizedBox(
                  width: 126 * 1.34,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox.square(
                      dimension: 126,
                      child: Center(
                        child: SleeveWithDisc(
                          key: ValueKey(item.key),
                          entity: entity,
                          open: CurvedAnimation(parent: _open, curve: MeloraCurves.enter),
                          reach: 0.34,
                          shadow: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MeloraText.display(18).copyWith(color: c.ink, height: 1.15),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      describe(entity),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MeloraText.meta.copyWith(color: c.ink2, height: 1.35),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      spacing: 6,
                      children: [
                        Flexible(
                          child: MeloraButton(
                            entity.type.isMusic ? 'Play' : 'Watch',
                            icon: LucideIcons.play,
                            small: true,
                            kind: ButtonKind.primary,
                            onPressed: () => context.openIn(entity),
                          ),
                        ),
                        MeloraIconButton(
                          LucideIcons.shuffle,
                          tooltip: 'Another one',
                          size: 36,
                          iconSize: 16,
                          filled: true,
                          onPressed: _another,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Text('Added last', style: MeloraText.meta.copyWith(color: c.ink3)),
        ),
        _Shelf(library.items.take(5).toList()),
      ],
    );
  }

  Widget _results(BuildContext context) {
    final c = context.colors;
    final found = _found;
    if (found.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            Text(
              'Nothing in your library matches “${_text.text.trim()}”.',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: MeloraText.body.copyWith(color: c.ink2),
            ),
            MeloraButton(
              'Search everywhere',
              icon: LucideIcons.search,
              small: true,
              onPressed: () => _shell.searchFor(_text.text.trim()),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      controller: _list,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      itemExtent: _rowHeight,
      itemCount: found.length,
      itemBuilder: (context, i) => _Found(found[i], selected: i == _at),
    );
  }
}

/// A record in the search results.
class _Found extends StatelessWidget {
  const _Found(this.item, {required this.selected});
  final LibraryItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: () => context.openIn(item.entity),
      onSecondaryTap: (at) => context.showItemMenu(item.entity, at: at),
      label: 'Play ${item.entity.fullName}',
      selected: selected,
      radius: 12,
      give: 0.985,
      builder: (context, states) => AnimatedContainer(
        duration: context.motion(120),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.raised.faded(states.hovered ? 1 : 0),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox.square(dimension: 40, child: Cover(item.entity)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.label.copyWith(fontSize: 14, color: c.ink),
                  ),
                  Text(
                    describe(item.entity),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.meta.copyWith(color: c.ink2),
                  ),
                ],
              ),
            ),
            if (selected || states.hovered)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(LucideIcons.play, size: 16, color: selected ? c.accent : c.ink2),
              ),
          ],
        ),
      ),
    );
  }
}

/// Records standing on a shelf. The one under the pointer is lifted a little.
class _Shelf extends StatelessWidget {
  const _Shelf(this.items);
  final List<LibraryItem> items;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: i < items.length ? _onShelf(context, items[i]) : const SizedBox.shrink(),
                  ),
                ),
            ],
          ),
          Container(
            height: 5,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2.5),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [c.ink.withValues(alpha: 0.34), c.ink.withValues(alpha: 0.14)],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _onShelf(BuildContext context, LibraryItem item) => Tooltip(
    message: item.entity.fullName,
    excludeFromSemantics: true,
    child: Pressable(
      onTap: () => context.openIn(item.entity),
      onSecondaryTap: (at) => context.showItemMenu(item.entity, at: at),
      label: 'Play ${item.entity.fullName}',
      radius: 4,
      give: 0.97,
      builder: (context, states) => AnimatedSlide(
        offset: Offset(0, states.hovered ? -0.07 : 0),
        duration: context.motion(180),
        curve: MeloraCurves.emphasized,
        child: Cover(item.entity),
      ),
    ),
  );
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 26, 22, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 14,
      children: [
        Text(
          'Save something, and one of your records shows up here.',
          style: MeloraText.body.copyWith(color: context.colors.ink2),
        ),
        MeloraButton('Search', icon: LucideIcons.search, small: true, onPressed: context.shell.focusSearch),
      ],
    ),
  );
}
