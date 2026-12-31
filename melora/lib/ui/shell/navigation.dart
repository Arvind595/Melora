import 'dart:async';
import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../panels/account_panel.dart';
import '../panels/set_form.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/mark.dart';
import '../widgets/stretch.dart';
import 'account_button.dart';
import 'shell_controller.dart';

/// Glass bars float free of the edges. The others are part of the frame.
bool floatingBars(BuildContext context) =>
    context.material == SurfaceMaterial.glass || context.material == SurfaceMaterial.liquidGlass;

/// The bar along the bottom on phones.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key});

  static const _height = 66.0, _margin = 12.0;

  /// Room the bar takes from the bottom edge up.
  static double inset(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    return floatingBars(context) ? _height + (safe > _margin ? safe : _margin) : _height + safe;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shell = context.shell;
    final floating = floatingBars(context);
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final bar = SizedBox(
      height: _height,
      child: ListenableBuilder(
        listenable: shell,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) {
            final index = Section.main.indexOf(shell.current);
            final slot = box.maxWidth / Section.main.length;
            return Stack(
              children: [
                StretchHighlight(
                  target: Rect.fromLTWH(slot * (index < 0 ? 0 : index) + (slot - 62) / 2, 9, 62, 32),
                  child: AnimatedOpacity(
                    opacity: index < 0 ? 0 : 1,
                    duration: context.motion(200),
                    child: const SelectionFill(radius: 16),
                  ),
                ),
                Row(
                  children: [
                    for (final (i, section) in Section.main.indexed)
                      Expanded(child: _BottomItem(section, selected: i == index)),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
    if (floating) {
      return Padding(
        padding: EdgeInsets.fromLTRB(_margin + 2, 0, _margin + 2, safe > _margin ? safe : _margin),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_height / 2),
            boxShadow: [
              BoxShadow(color: c.shadow.withValues(alpha: 0.35), blurRadius: 30, offset: const Offset(0, 12)),
            ],
          ),
          child: Pane(kind: PaneKind.chrome, radius: _height / 2, child: bar),
        ),
      );
    }
    return Pane(
      kind: PaneKind.chrome,
      borderRadius: BorderRadius.zero,
      padding: EdgeInsets.only(bottom: safe),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: bar,
      ),
    );
  }
}

class _BottomItem extends StatelessWidget {
  const _BottomItem(this.section, {required this.selected});
  final Section section;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: () {
        context.app.tick();
        context.shell.go(section);
      },
      selected: selected,
      label: section.label,
      radius: 18,
      give: 0.93,
      builder: (context, _) => Column(
        children: [
          const SizedBox(height: 14),
          TweenAnimationBuilder(
            tween: Tween(end: selected ? 1.0 : 0.0),
            duration: context.motion(420),
            curve: Curves.easeOutBack,
            builder: (context, t, _) => Transform.translate(
              offset: Offset(0, -t),
              child: Icon(section.icon, size: 21 + t.clamp(0, 1.2), color: Color.lerp(c.ink3, c.accent, t.clamp(0, 1))),
            ),
          ),
          const Spacer(),
          Text(
            section.label,
            maxLines: 1,
            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
            style: MeloraText.meta.copyWith(
              fontSize: 11.5,
              height: 1.1,
              fontWeight: selected ? FontWeight.w600 : null,
              color: selected ? c.ink : c.ink3,
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// The side of the window on desktop: sections, sets and the account. Narrow
/// windows get icons only.
class Sidebar extends StatelessWidget {
  const Sidebar({required this.wide, super.key});
  final bool wide;

  static const _row = 44.0, _gap = 4.0, _margin = 12.0;

  /// Room the sidebar takes from the left edge.
  static double inset(BuildContext context) => (context.isExpanded ? 238 : 76) + (floatingBars(context) ? _margin : 0);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shell = context.shell, library = context.app.library;
    final floating = floatingBars(context);
    return Container(
      width: wide ? 238 : 76,
      margin: EdgeInsets.fromLTRB(floating ? _margin : 0, floating ? _margin : 0, 0, floating ? _margin : 0),
      foregroundDecoration: floating
          ? null
          : BoxDecoration(
              border: Border(right: BorderSide(color: c.line)),
            ),
      child: Pane(
        kind: PaneKind.chrome,
        radius: 26,
        borderRadius: floating ? null : BorderRadius.zero,
        child: ListenableBuilder(
          listenable: Listenable.merge([shell, library]),
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 6, 22),
                      child: Pressable(
                        onTap: () => shell.go(Section.home),
                        label: 'Melora home',
                        radius: 10,
                        builder: (context, states) => Row(
                          children: [
                            MeloraMark(size: 35, playing: states.hovered),
                            if (wide) ...[
                              const SizedBox(width: 12),
                              Flexible(
                                child: Text(
                                  'Melora',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  style: archivo(23, weight: 770, width: 118, height: 1, spacing: -0.7, color: c.ink),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (wide && Platform.isWindows)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: MeloraIconButton(
                        LucideIcons.pictureInPicture2,
                        tooltip: 'Small window (Ctrl M)',
                        size: 34,
                        iconSize: 17,
                        onPressed: () => shell.mini.value = true,
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Stack(
                  children: [
                    StretchHighlight(
                      target: Rect.fromLTWH(0, shell.current.index * (_row + _gap), wide ? 214 : 52, _row),
                      child: const SelectionFill(radius: 13),
                    ),
                    Column(
                      spacing: _gap,
                      children: [
                        for (final section in Section.values)
                          _NavRow(
                            section: section,
                            wide: wide,
                            selected: section == shell.current,
                            count: switch (section) {
                              Section.library => library.length,
                              Section.sets => library.sets.length,
                              _ => 0,
                            },
                            onTap: () => shell.go(section),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(child: wide ? _SetList(sets: library.sets) : const SizedBox.shrink()),
              Padding(
                padding: const EdgeInsets.all(12),
                child: _AccountRow(wide: wide),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.section,
    required this.wide,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final Section section;
  final bool wide, selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final row = Pressable(
      onTap: onTap,
      selected: selected,
      label: count > 0 ? '${section.label}, $count' : section.label,
      radius: 13,
      builder: (context, states) {
        final color = selected ? c.accent : (states.hovered ? c.ink : c.ink2);
        return AnimatedContainer(
          duration: context.motion(140),
          height: Sidebar._row,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          decoration: BoxDecoration(
            color: c.raised.faded(states.hovered && !selected ? 1 : 0),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Icon(section.icon, size: 20, color: color),
              if (wide) ...[
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    section.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: MeloraText.label.copyWith(fontSize: 14.5, color: color),
                  ),
                ),
                if (count > 0) Text('$count', style: MeloraText.number.copyWith(color: selected ? c.accent : c.ink3)),
              ],
            ],
          ),
        );
      },
    );
    return wide ? row : Tooltip(message: section.label, excludeFromSemantics: true, child: row);
  }
}

class _SetList extends StatelessWidget {
  const _SetList({required this.sets});
  final List<MusicSet> sets;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(27, 22, 14, 4),
          child: Row(
            children: [
              Expanded(
                child: Text('Your sets', style: MeloraText.meta.copyWith(color: c.ink3)),
              ),
              MeloraIconButton(
                LucideIcons.plus,
                tooltip: 'New set',
                size: 30,
                iconSize: 16,
                onPressed: () async {
                  final shell = context.shell;
                  final set = await showSetForm(context);
                  if (set != null) shell.openSet(set.id);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: sets.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(27, 4, 20, 0),
                  child: Text(
                    'Group what you save by mood, trip or anything else.',
                    style: MeloraText.meta.copyWith(color: c.ink3, height: 1.4),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  itemCount: sets.length,
                  itemExtent: 38,
                  itemBuilder: (context, i) => _SetRow(sets[i]),
                ),
        ),
      ],
    );
  }
}

/// A set in the sidebar. Music can be dropped on it.
class _SetRow extends StatelessWidget {
  const _SetRow(this.set);
  final MusicSet set;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = Color(set.color);
    return DragTarget<MusicEntity>(
      onAcceptWithDetails: (details) {
        final app = context.app, entity = details.data;
        final saved = app.library.savedVersionOf(entity) ?? app.library.save(entity);
        app.enricher.add([saved.key]);
        final added = app.library.addToSet(set.id, [saved.key]) > 0;
        if (added) app.confirm();
        context.shell.say(
          added ? 'Added “${entity.title}” to ${set.name}' : '“${entity.title}” is already in ${set.name}',
          action: added ? 'Undo' : null,
          onAction: added ? () => app.library.removeFromSet(set.id, [saved.key]) : null,
        );
      },
      builder: (context, over, _) => Pressable(
        onTap: () => context.shell.openSet(set.id),
        radius: 11,
        builder: (context, states) => AnimatedContainer(
          duration: context.motion(140),
          padding: const EdgeInsets.symmetric(horizontal: 15),
          decoration: BoxDecoration(
            color: over.isNotEmpty ? color.withValues(alpha: 0.26) : c.raised.faded(states.hovered ? 1 : 0),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 20,
                child: Center(
                  child: AnimatedContainer(
                    duration: context.motion(220),
                    curve: Curves.easeOutBack,
                    width: over.isNotEmpty ? 16 : 10,
                    height: over.isNotEmpty ? 16 : 10,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  set.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MeloraText.label.copyWith(fontSize: 13.5, color: states.hovered ? c.ink : c.ink2),
                ),
              ),
              Text('${set.itemKeys.length}', style: MeloraText.number.copyWith(fontSize: 12, color: c.ink3)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountRow extends StatefulWidget {
  const _AccountRow({required this.wide});
  final bool wide;

  @override
  State<_AccountRow> createState() => _AccountRowState();
}

class _AccountRowState extends State<_AccountRow> {
  late final Timer _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _clock;
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sync = context.app.sync;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final account = sync.account;
        return Pressable(
          onTap: () => showAccountPanel(context),
          label: 'Account and sync. ${syncLine(sync)}',
          radius: 16,
          builder: (context, states) => AnimatedContainer(
            duration: context.motion(140),
            padding: EdgeInsets.all(widget.wide ? 9 : 6),
            decoration: BoxDecoration(
              color: states.hovered ? c.raised : c.raised.faded(widget.wide ? 0.55 : 0),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const AccountAvatar(size: 38),
                if (widget.wide) ...[
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          account?.displayName ?? 'Sign in to sync',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MeloraText.label.copyWith(fontSize: 13.5, color: c.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          account == null ? 'Phone and PC, one library' : syncLine(sync),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MeloraText.meta.copyWith(fontSize: 12, color: c.ink3),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
