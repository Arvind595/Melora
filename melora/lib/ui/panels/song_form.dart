import 'package:material_ui/material_ui.dart';

import '../../core/ids.dart';
import '../../core/json.dart';
import '../../core/text.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../widgets/controls.dart';
import '../widgets/panel.dart';

/// Adds a song that isn't in the catalog, or while there is no connection.
Future<void> showSongForm(BuildContext context, {String title = ''}) =>
    showPanel<void>(context, builder: (_) => _SongForm(title: title));

class _SongForm extends StatefulWidget {
  const _SongForm({required this.title});
  final String title;

  @override
  State<_SongForm> createState() => _SongFormState();
}

class _SongFormState extends State<_SongForm> {
  late final SmartQuery _typed = parseSmartQuery(widget.title);
  late final _title = TextEditingController(text: _typed.title ?? _typed.text);
  late final _artist = TextEditingController(text: _typed.artist);
  final _album = TextEditingController(), _link = TextEditingController();
  bool _tried = false;

  @override
  void dispose() {
    for (final field in [_title, _artist, _album, _link]) {
      field.dispose();
    }
    super.dispose();
  }

  bool get _linkIsFine => _link.text.trim().isEmpty || isWebUrl(_link.text);

  void _save() {
    setState(() => _tried = true);
    final title = _title.text.trim(), link = _link.text.trim();
    if (title.isEmpty || !_linkIsFine) return;
    final song = Song(
      mbid: newUuid(),
      title: title,
      credit: _artist.text.trim(),
      album: asText(_album.text),
      manual: true,
    );
    context.app.library.save(song, customLinks: [if (link.isNotEmpty) CustomLink(url: link)]);
    context.app.confirm();
    final shell = context.shell;
    Navigator.of(context).pop();
    shell
      ..say('Saved “$title”')
      ..openEntity(song);
  }

  @override
  Widget build(BuildContext context) => PanelBody(
    title: 'Add a song by hand',
    actions: [
      MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop()),
      MeloraButton('Save song', kind: ButtonKind.primary, onPressed: _save),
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
              errorText: _tried && _title.text.trim().isEmpty ? 'A song needs a title' : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Labelled(
          'Artist',
          child: TextField(
            controller: _artist,
            maxLength: 240,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(counterText: ''),
          ),
        ),
        Labelled(
          'Album (optional)',
          child: TextField(
            controller: _album,
            maxLength: 240,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(counterText: ''),
          ),
        ),
        Labelled(
          'Link to listen (optional)',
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
