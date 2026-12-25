import 'package:material_ui/material_ui.dart';

import '../../data/library.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/crate_art.dart';
import '../widgets/panel.dart';

/// Creates a set, or edits [set]. Returns the set, or null when cancelled.
Future<MusicSet?> showSetForm(BuildContext context, {MusicSet? set, List<LibraryItem> preview = const []}) =>
    showPanel<MusicSet>(
      context,
      builder: (_) => _SetForm(set: set, preview: preview),
    );

class _SetForm extends StatefulWidget {
  const _SetForm({required this.set, required this.preview});
  final MusicSet? set;
  final List<LibraryItem> preview;

  @override
  State<_SetForm> createState() => _SetFormState();
}

class _SetFormState extends State<_SetForm> {
  late final Library _library = context.app.library;
  late final _name = TextEditingController(text: widget.set?.name);
  late final _group = TextEditingController(text: widget.set?.group);
  late final _description = TextEditingController(text: widget.set?.description);
  late int _color = widget.set?.color ?? Library.setColors[_library.sets.length % Library.setColors.length];

  @override
  void dispose() {
    _name.dispose();
    _group.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final services = context.app;
    var set = widget.set;
    if (set == null) {
      set = _library.createSet(name, description: _description.text, group: _group.text, color: _color);
      services.confirm();
    } else {
      _library.updateSet(set.id, name: name, description: _description.text, group: _group.text, color: _color);
      set = _library.set(set.id);
    }
    Navigator.of(context).pop(set);
  }

  @override
  Widget build(BuildContext context) {
    final groups = {
      for (final set in _library.sets)
        if (set.group.isNotEmpty) set.group,
      ...Library.groupSuggestions,
    }.take(7);
    return PanelBody(
      title: widget.set == null ? 'New set' : 'Edit set',
      actions: [
        MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop()),
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => MeloraButton(
            widget.set == null ? 'Create set' : 'Save changes',
            kind: ButtonKind.primary,
            onPressed: _name.text.trim().isEmpty ? null : _save,
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 20,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 92,
                child: CrateArt(color: Color(_color), items: widget.preview, lift: 1),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Labelled(
                  'Name',
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    maxLength: 80,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(hintText: 'Late-night drive', counterText: ''),
                    onSubmitted: (_) => _save(),
                  ),
                ),
              ),
            ],
          ),
          Labelled(
            'Colour',
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final color in {...Library.setColors, _color})
                  ColorSwatchButton(
                    color: Color(color),
                    selected: color == _color,
                    onTap: () => setState(() => _color = color),
                  ),
              ],
            ),
          ),
          Labelled(
            'Kind of set (optional)',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                TextField(
                  controller: _group,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Mood, activity, language…', counterText: ''),
                  onChanged: (_) => setState(() {}),
                ),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final group in groups)
                      MeloraChip(
                        group,
                        selected: _group.text.trim().toLowerCase() == group.toLowerCase(),
                        onTap: () => setState(() => _group.text = group),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Labelled(
            'Description (optional)',
            child: TextField(
              controller: _description,
              maxLength: 500,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'What belongs in here?', counterText: ''),
            ),
          ),
        ],
      ),
    );
  }
}

class ColorSwatchButton extends StatelessWidget {
  const ColorSwatchButton({required this.color, required this.selected, required this.onTap, this.name, super.key});
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final String? name;

  static const _names = {
    0xffb59cff: 'Violet',
    0xffff8fbf: 'Rose',
    0xff6fd9c4: 'Mint',
    0xfff4bf6a: 'Amber',
    0xff8fb8ff: 'Sky',
    0xffff9d73: 'Coral',
    0xffa7d66b: 'Lime',
    0xffc7bdd6: 'Fog',
  };

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: name ?? _names[color.toARGB32()] ?? 'Custom colour',
    selected: selected,
    radius: 20,
    give: 0.88,
    builder: (context, states) => SizedBox.square(
      dimension: 40,
      child: Center(
        child: AnimatedContainer(
          duration: context.motion(260),
          curve: Curves.easeOutBack,
          width: selected ? 40 : (states.hovered ? 36 : 32),
          height: selected ? 40 : (states.hovered ? 36 : 32),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: AnimatedScale(
            scale: selected ? 1 : 0,
            duration: context.motion(260),
            curve: Curves.easeOutBack,
            child: Icon(Icons.check_rounded, size: 21, color: inkOn(color)),
          ),
        ),
      ),
    ),
  );
}
