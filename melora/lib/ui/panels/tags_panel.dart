import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/text.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/panel.dart';

/// Tags of one item, with a field that suggests the ones already in use.
class TagEditor extends StatefulWidget {
  const TagEditor(this.item, {super.key});
  final LibraryItem item;

  @override
  State<TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<TagEditor> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(String input) {
    final tags = parseTags(input);
    if (tags.isEmpty) return;
    context.app.library.addTags([widget.item.key], tags);
    _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    final own = widget.item.tags;
    final typed = normalizeTag(_text.text);
    final suggestions = [
      for (final (:tag, count: _) in library.tags)
        if (!own.contains(tag) && tag.contains(typed)) tag,
    ].take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 9,
      children: [
        if (own.isNotEmpty)
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final tag in own) MeloraChip(tag, onRemove: () => library.removeTag([widget.item.key], tag)),
            ],
          ),
        TextField(
          controller: _text,
          focusNode: _focus,
          onSubmitted: _add,
          onChanged: (value) => value.endsWith(',') ? _add(value) : setState(() {}),
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            hintText: 'Add a tag',
            suffixIcon: typed.isEmpty
                ? null
                : MeloraIconButton(
                    LucideIcons.plus,
                    tooltip: 'Add tag',
                    size: 34,
                    iconSize: 17,
                    onPressed: () => _add(_text.text),
                  ),
          ),
        ),
        if (suggestions.isNotEmpty && (_focus.hasFocus || typed.isNotEmpty))
          TextFieldTapRegion(
            child: Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final tag in suggestions) MeloraChip(tag, icon: LucideIcons.plus, onTap: () => _add(tag)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Tags several items at once.
Future<void> showTagItems(BuildContext context, List<String> keys) =>
    showPanel<void>(context, builder: (_) => _TagItems(keys));

class _TagItems extends StatefulWidget {
  const _TagItems(this.keys);
  final List<String> keys;

  @override
  State<_TagItems> createState() => _TagItemsState();
}

class _TagItemsState extends State<_TagItems> {
  final _text = TextEditingController();
  final _chosen = <String>{};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Set<String> get _tags => {..._chosen, ...parseTags(_text.text)};

  void _apply() {
    final tags = _tags;
    if (tags.isEmpty) return;
    context.app.library.addTags(widget.keys, tags);
    context.shell.say('Tagged ${plural(widget.keys.length, 'item')}');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PanelBody(
    title: 'Tag ${plural(widget.keys.length, 'item')}',
    actions: [
      MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop()),
      MeloraButton('Add tags', kind: ButtonKind.primary, onPressed: _tags.isEmpty ? null : _apply),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        TextField(
          controller: _text,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'road trip, 90s'),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _apply(),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (:tag, :count) in context.app.library.tags.take(24))
              MeloraChip(
                tag,
                count: count,
                selected: _chosen.contains(tag),
                onTap: () => setState(() => _chosen.contains(tag) ? _chosen.remove(tag) : _chosen.add(tag)),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Renames, merges and deletes tags across the whole library.
Future<void> showTagsPanel(BuildContext context) => showPanel<void>(context, builder: (_) => const _TagsPanel());

class _TagsPanel extends StatefulWidget {
  const _TagsPanel();

  @override
  State<_TagsPanel> createState() => _TagsPanelState();
}

class _TagsPanelState extends State<_TagsPanel> {
  final _text = TextEditingController();
  String? _editing, _deleting;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _rename(String from) {
    final library = context.app.library;
    final to = normalizeTag(_text.text);
    setState(() => _editing = null);
    if (to.isEmpty || to == from) return;
    final merges = library.tags.any((t) => t.tag == to);
    final count = library.renameTag(from, to);
    context.shell.say(merges ? 'Merged “$from” into “$to”' : 'Renamed “$from” on ${plural(count, 'item')}');
  }

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    final c = context.colors;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) => PanelBody(
        title: 'Manage tags',
        subtitle: 'Rename a tag to the name of another to merge the two.',
        actions: [MeloraButton('Done', kind: ButtonKind.primary, onPressed: () => Navigator.of(context).pop())],
        child: library.tags.isEmpty
            ? Text(
                'You have no tags yet. Add some on any saved item, or select several in the library.',
                style: MeloraText.body.copyWith(color: c.ink3),
              )
            : Column(
                children: [
                  for (final (:tag, :count) in library.tags)
                    SizedBox(
                      height: 52,
                      child: _editing == tag
                          ? Row(
                              spacing: 6,
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _text,
                                    autofocus: true,
                                    onSubmitted: (_) => _rename(tag),
                                  ),
                                ),
                                MeloraIconButton(LucideIcons.check, tooltip: 'Rename', onPressed: () => _rename(tag)),
                                MeloraIconButton(
                                  LucideIcons.x,
                                  tooltip: 'Cancel',
                                  onPressed: () => setState(() => _editing = null),
                                ),
                              ],
                            )
                          : _deleting == tag
                          ? Row(
                              spacing: 6,
                              children: [
                                Expanded(
                                  child: Text(
                                    'Remove from ${plural(count, 'item')}?',
                                    style: MeloraText.body.copyWith(color: c.ink),
                                  ),
                                ),
                                MeloraButton(
                                  'Remove',
                                  small: true,
                                  kind: ButtonKind.danger,
                                  onPressed: () {
                                    library.deleteTag(tag);
                                    setState(() => _deleting = null);
                                  },
                                ),
                                MeloraButton(
                                  'Keep',
                                  small: true,
                                  kind: ButtonKind.ghost,
                                  onPressed: () => setState(() => _deleting = null),
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tag,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MeloraText.title.copyWith(color: c.ink),
                                  ),
                                ),
                                Text('$count', style: MeloraText.number.copyWith(color: c.ink3)),
                                const SizedBox(width: 8),
                                MeloraIconButton(
                                  LucideIcons.pencil,
                                  tooltip: 'Rename $tag',
                                  iconSize: 17,
                                  onPressed: () => setState(() {
                                    _text.text = tag;
                                    _editing = tag;
                                    _deleting = null;
                                  }),
                                ),
                                MeloraIconButton(
                                  LucideIcons.trash2,
                                  tooltip: 'Remove $tag everywhere',
                                  iconSize: 17,
                                  onPressed: () => setState(() {
                                    _deleting = tag;
                                    _editing = null;
                                  }),
                                ),
                              ],
                            ),
                    ),
                ],
              ),
      ),
    );
  }
}
