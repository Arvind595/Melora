import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ids.dart';
import '../../core/json.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../widgets/controls.dart';
import '../widgets/panel.dart';

/// Adds a movie or show that none of the databases knows.
Future<void> showTitleForm(BuildContext context, ItemType type, {String title = ''}) =>
    showPanel<void>(context, builder: (_) => _TitleForm(type, title));

class _TitleForm extends StatefulWidget {
  const _TitleForm(this.type, this.title);
  final ItemType type;
  final String title;

  @override
  State<_TitleForm> createState() => _TitleFormState();
}

class _TitleFormState extends State<_TitleForm> {
  late final _title = TextEditingController(text: widget.title.trim());
  final _year = TextEditingController(), _credit = TextEditingController(), _link = TextEditingController();
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    _moveYear();
  }

  @override
  void dispose() {
    for (final field in [_title, _year, _credit, _link]) {
      field.dispose();
    }
    super.dispose();
  }

  static final _yearBehind = RegExp(r'^(.*\S)\s*\((\d{4})\)\s*$');

  /// Takes "Dune (2021)" apart.
  void _moveYear() {
    final parts = _yearBehind.firstMatch(_title.text);
    if (parts == null) return;
    final title = parts[1]!;
    _title.value = TextEditingValue(
      text: title,
      selection: TextSelection.collapsed(offset: title.length),
    );
    _year.text = parts[2]!;
  }

  bool get _yearIsFine => _year.text.isEmpty || yearOf(_year.text) != null;
  bool get _linkIsFine => _link.text.trim().isEmpty || isWebUrl(_link.text);

  void _save() {
    setState(() => _tried = true);
    final title = _title.text.trim(), link = _link.text.trim();
    if (title.isEmpty || !_yearIsFine || !_linkIsFine) return;
    final entity = ScreenTitle(
      type: widget.type,
      mbid: newUuid(),
      title: title,
      credit: _credit.text.trim(),
      date: asText(_year.text),
      manual: true,
    );
    context.app.library.save(entity, customLinks: [if (link.isNotEmpty) CustomLink(url: link)]);
    context.app.confirm();
    final shell = context.shell;
    Navigator.of(context).pop();
    shell
      ..say('Saved “$title”')
      ..openEntity(entity);
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.type.word;
    return PanelBody(
      title: 'Add a $word by hand',
      actions: [
        MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop()),
        MeloraButton('Save $word', kind: ButtonKind.primary, onPressed: _save),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 18,
        children: [
          Labelled(
            'Title',
            child: TextField(
              controller: _title,
              autofocus: true,
              maxLength: 240,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                counterText: '',
                errorText: _tried && _title.text.trim().isEmpty ? 'A $word needs a title' : null,
              ),
              onChanged: (_) => setState(_moveYear),
            ),
          ),
          Labelled(
            'Year (optional)',
            child: TextField(
              controller: _year,
              maxLength: 4,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                counterText: '',
                errorText: _tried && !_yearIsFine ? 'A year has four digits' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Labelled(
            widget.type == ItemType.show ? 'Channel (optional)' : 'Director (optional)',
            child: TextField(
              controller: _credit,
              maxLength: 240,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(counterText: ''),
            ),
          ),
          Labelled(
            'Link to watch (optional)',
            child: TextField(
              controller: _link,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: 'https://…',
                errorText: _tried && !_linkIsFine ? 'Links start with https://' : null,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
          ),
        ],
      ),
    );
  }
}
