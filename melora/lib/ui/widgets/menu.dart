import 'package:material_ui/material_ui.dart';

import '../../models/music.dart';
import '../../players/services.dart';
import '../actions.dart' show describe;
import '../theme/theme.dart';
import 'controls.dart';
import 'cover.dart';
import 'panel.dart';
import 'service_badge.dart';

class MenuEntry {
  const MenuEntry(
    this.icon,
    this.label,
    this.onSelected, {
    this.danger = false,
    this.leading,
    this.note,
    this.about,
    this.checked,
  });
  final IconData? icon;
  final String label;
  final VoidCallback onSelected;
  final bool danger;

  /// A widget in place of the icon.
  final Widget? leading;
  final String? note;

  /// A second line.
  final String? about;
  final bool? checked;
}

/// A menu at the pointer on desktop, and a sheet in reach of the thumb on
/// phones. With [services], the players are one press away in both.
Future<void> showMeloraMenu(
  BuildContext context, {
  required List<MenuEntry> entries,
  Offset? at,
  MusicEntity? subject,
  List<ServiceLink> services = const [],
  void Function(ServiceLink link)? onService,
}) async {
  VoidCallback? chosen;
  if (context.isCompact) {
    chosen = await showPanel<VoidCallback>(
      context,
      builder: (context) => _MenuSheet(entries: entries, subject: subject, services: services, onService: onService),
    );
  } else {
    final overlay = Overlay.of(context, rootOverlay: true).context.findRenderObject()! as RenderBox;
    var anchor = at;
    if (anchor == null) {
      final box = context.findRenderObject()! as RenderBox;
      anchor = box.localToGlobal(box.size.bottomLeft(const Offset(0, 4)), ancestor: overlay);
    }
    final c = context.colors;
    chosen = await showMenu<VoidCallback>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(anchor & Size.zero, Offset.zero & overlay.size),
      constraints: const BoxConstraints(minWidth: 230, maxWidth: 320),
      popUpAnimationStyle: AnimationStyle(duration: context.motion(200), curve: MeloraCurves.enter),
      items: [
        if (services.isNotEmpty)
          PopupMenuItem(
            enabled: false,
            height: 52,
            child: _ServiceStrip(services: services.take(6).toList(), onService: onService),
          ),
        if (services.isNotEmpty) const PopupMenuDivider(height: 9),
        for (final entry in entries)
          PopupMenuItem(
            value: entry.onSelected,
            height: entry.about == null ? 40 : 56,
            child: _EntryRow(entry: entry, color: entry.danger ? c.danger : c.ink),
          ),
      ],
    );
  }
  chosen?.call();
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.color});
  final MenuEntry entry;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: entry.checked,
    child: Row(
      children: [
        if (entry.leading ??
                (entry.icon == null ? null : Icon(entry.icon, size: 17, color: color.withValues(alpha: 0.85)))
            case final lead?)
          Padding(padding: const EdgeInsets.only(right: 13), child: lead),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MeloraText.label.copyWith(color: color),
              ),
              if (entry.about case final about?)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    about,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.meta.copyWith(fontSize: 12.5, color: context.colors.ink3),
                  ),
                ),
            ],
          ),
        ),
        if (entry.note case final note?)
          Text(note, style: MeloraText.meta.copyWith(fontSize: 12, color: context.colors.ink3)),
        if (entry.checked ?? false) Icon(Icons.check_rounded, size: 18, color: context.colors.accent),
      ],
    ),
  );
}

class _ServiceStrip extends StatelessWidget {
  const _ServiceStrip({required this.services, required this.onService});
  final List<ServiceLink> services;
  final void Function(ServiceLink link)? onService;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [
      for (final link in services)
        Tooltip(
          message: 'Open in ${link.service.name}',
          excludeFromSemantics: true,
          child: Pressable(
            onTap: () => Navigator.of(context).pop<VoidCallback>(() => onService?.call(link)),
            label: 'Open in ${link.service.name}',
            radius: 17,
            give: 0.88,
            builder: (context, states) => AnimatedScale(
              scale: states.hovered ? 1.1 : 1,
              duration: context.motion(140),
              child: ServiceBadge(link.service, size: 34),
            ),
          ),
        ),
    ],
  );
}

class _MenuSheet extends StatelessWidget {
  const _MenuSheet({required this.entries, required this.subject, required this.services, required this.onService});
  final List<MenuEntry> entries;
  final MusicEntity? subject;
  final List<ServiceLink> services;
  final void Function(ServiceLink link)? onService;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subject case final entity?)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(
                children: [
                  SizedBox.square(dimension: 54, child: Cover(entity)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entity.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MeloraText.title.copyWith(color: c.ink, fontSize: 16.5),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          describe(entity),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MeloraText.meta.copyWith(color: c.ink3),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (services.isNotEmpty)
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: services.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, i) {
                  final link = services[i];
                  return Pressable(
                    onTap: () => Navigator.of(context).pop<VoidCallback>(() => onService?.call(link)),
                    label: 'Open in ${link.service.name}',
                    builder: (context, _) => SizedBox(
                      width: 72,
                      child: Column(
                        children: [
                          ServiceBadge(link.service, size: 46),
                          const SizedBox(height: 7),
                          Text(
                            link.service.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MeloraText.meta.copyWith(fontSize: 11.5, color: c.ink2),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          for (final entry in entries)
            Pressable(
              onTap: () => Navigator.of(context).pop<VoidCallback>(entry.onSelected),
              radius: 0,
              give: 0.99,
              builder: (context, states) => ColoredBox(
                color: states.pressed || states.hovered ? c.raised : Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                  child: _EntryRow(entry: entry, color: entry.danger ? c.danger : c.ink),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
