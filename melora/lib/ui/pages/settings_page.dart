import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/api_client.dart' show CatalogException, appVersion;
import '../../catalog/title_sources.dart';
import '../../core/format.dart';
import '../../core/ids.dart';
import '../../data/backup.dart';
import '../../data/settings.dart';
import '../../players/regions.dart';
import '../../players/services.dart';
import '../../share/share_code.dart' show meloraWeb;
import '../../update/updates.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../panels/account_panel.dart';
import '../panels/restore_panel.dart';
import '../panels/set_form.dart' show ColorSwatchButton;
import '../panels/shortcuts_panel.dart';
import '../panels/update_panel.dart';
import '../shell/shell_controller.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/material_picker.dart';
import '../widgets/menu.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/service_badge.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.app.settings;
    final desktop = Theme.of(context).platform == TargetPlatform.windows;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final s = settings.value;
        return MeloraPage(
          title: 'Settings',
          topRequests: context.shell.topRequests(Section.settings),
          slivers: [
            const _Section(title: 'Account and sync', children: [AccountCard()]),
            _Section(
              title: 'Look and feel',
              children: [
                _Line(
                  'Theme',
                  Segmented<ThemeChoice>(
                    label: 'Theme',
                    value: s.theme,
                    onChanged: (theme) => settings.update((s) => s.copyWith(theme: theme)),
                    options: [
                      for (final theme in ThemeChoice.values)
                        (value: theme, label: theme.label, count: null, icon: null),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Material', style: MeloraText.title.copyWith(color: context.colors.ink)),
                    const SizedBox(height: 12),
                    MaterialPicker(
                      value: s.material,
                      accent: s.accent,
                      onChanged: (material) => settings.update((s) => s.copyWith(material: material)),
                    ),
                  ],
                ),
                _Line(
                  'Background in details',
                  text: s.background.about,
                  Segmented<DetailBackground>(
                    label: 'Background while an item or a set is open',
                    value: s.background,
                    onChanged: (background) => settings.update((s) => s.copyWith(background: background)),
                    options: [
                      for (final choice in DetailBackground.values)
                        (value: choice, label: choice.label, count: null, icon: null),
                    ],
                  ),
                ),
                _Line(
                  'Accent',
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      for (final accent in AccentChoice.values)
                        ColorSwatchButton(
                          color: MeloraColors.of(Theme.of(context).brightness, accent).accent,
                          name: '${accent.name[0].toUpperCase()}${accent.name.substring(1)}',
                          selected: s.accent == accent,
                          onTap: () => settings.update((s) => s.copyWith(accent: accent)),
                        ),
                    ],
                  ),
                ),
                _Toggle(
                  'Animations',
                  'Movement between pages, turning records and other motion.',
                  s.motion,
                  (on) => settings.update((s) => s.copyWith(motion: on)),
                ),
                _Toggle(
                  'Sounds',
                  'Two quiet notes when you save something.',
                  s.sound,
                  (on) => settings.update((s) => s.copyWith(sound: on)),
                ),
              ],
            ),
            _Section(
              title: 'Where music opens',
              text: 'Switch services on or off and drag them into your order. The Open button uses the one marked as main.',
              children: [
                _ServiceList(s),
                _Toggle(
                  desktop ? 'Prefer the Spotify app' : 'Prefer installed apps',
                  desktop
                      ? 'Opens the desktop app instead of the website when it is installed.'
                      : 'Opens the app of a service instead of your browser when it is installed.',
                  s.preferApps,
                  (on) => settings.update((s) => s.copyWith(preferApps: on)),
                ),
                _Pick(
                  'Store region',
                  'For Apple Music, Amazon Music and JustWatch.',
                  countryName(s.region) ?? s.region,
                  [
                    for (final region in {
                      s.region,
                      ...storeRegions,
                    }.toList()..sort((a, b) => countryName(a)!.compareTo(countryName(b)!)))
                      MenuEntry(
                        null,
                        countryName(region)!,
                        () => settings.update((s) => s.copyWith(region: region)),
                        checked: region == s.region,
                      ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: MeloraButton(
                    'Add another service',
                    icon: LucideIcons.plus,
                    small: true,
                    onPressed: () => showPanel<void>(context, builder: (_) => const _ServiceForm()),
                  ),
                ),
              ],
            ),
            _Section(
              title: 'Search and details',
              children: [
                _Toggle(
                  'Show every version in search',
                  'Live takes, remasters and compilations, instead of one result per song.',
                  s.showAllVersions,
                  (on) => settings.update((s) => s.copyWith(showAllVersions: on)),
                ),
                _Toggle(
                  'Look up more after saving',
                  'Finds genres, exact links to your services, artist photos and posters.',
                  s.enrichOnSave,
                  (on) => settings.update((s) => s.copyWith(enrichOnSave: on)),
                ),
                _Pick(
                  'Wikipedia language',
                  'English is used when there is no article.',
                  wikiLanguages[s.wikiLang] ?? s.wikiLang,
                  [
                    for (final MapEntry(key: code, value: name) in wikiLanguages.entries)
                      MenuEntry(
                        null,
                        name,
                        () => settings.update((s) => s.copyWith(wikiLang: code)),
                        checked: code == s.wikiLang,
                      ),
                  ],
                ),
              ],
            ),
            _Section(
              title: 'Movies and TV shows',
              text:
                  'Both work without a key: shows come from TVmaze and movies from Wikipedia. '
                  'Free keys of your own add more. They stay on this device and are neither synced nor in backups.',
              children: [for (final source in context.app.catalog.titles.withKeys) _KeyField(source)],
            ),
            const _Section(
              title: 'Your data',
              text:
                  'Backups hold your library, sets, tags, notes, ratings, watched marks and services. '
                  'Files from the earlier Android and web versions of Melora work too.',
              children: [_Data()],
            ),
            const _Section(title: 'Updates', children: [_UpdateSettings()]),
            _Section(
              title: 'About',
              children: [
                Text(
                  'Melora $appVersion. Music data comes from MusicBrainz, covers from the Cover Art Archive, '
                  'play counts from ListenBrainz and summaries from Wikipedia. Service names belong to their owners.',
                  style: MeloraText.body.copyWith(fontSize: 14.5, color: context.colors.ink2),
                ),
                Text(
                  'Movies and TV shows come from TVmaze (CC BY-SA), OMDb (CC BY-NC 4.0), TMDB, Wikipedia and Wikidata.',
                  style: MeloraText.body.copyWith(fontSize: 14.5, color: context.colors.ink2),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    // TMDB wants its logo here, unchanged and smaller than Melora's own, with these very words.
                    Image.asset(
                      'assets/credits/tmdb.png',
                      height: 12,
                      filterQuality: FilterQuality.medium,
                      semanticLabel: 'TMDB',
                    ),
                    Text(
                      'This application uses TMDB and the TMDB APIs but is not endorsed, certified, '
                      'or otherwise approved by TMDB.',
                      style: MeloraText.meta.copyWith(color: context.colors.ink3, height: 1.4),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    MeloraChip(
                      'MusicBrainz',
                      icon: LucideIcons.externalLink,
                      onTap: () => context.openWeb('https://musicbrainz.org'),
                    ),
                    MeloraChip(
                      'Cover Art Archive',
                      icon: LucideIcons.externalLink,
                      onTap: () => context.openWeb('https://coverartarchive.org'),
                    ),
                    MeloraChip(
                      'TVmaze',
                      icon: LucideIcons.externalLink,
                      onTap: () => context.openWeb('https://www.tvmaze.com'),
                    ),
                    MeloraChip(
                      'TMDB',
                      icon: LucideIcons.externalLink,
                      onTap: () => context.openWeb('https://www.themoviedb.org'),
                    ),
                    MeloraChip(
                      'OMDb',
                      icon: LucideIcons.externalLink,
                      onTap: () => context.openWeb('https://www.omdbapi.com'),
                    ),
                    MeloraChip(
                      'Privacy',
                      icon: LucideIcons.shieldCheck,
                      onTap: () => context.openWeb('${meloraWeb}privacy.html'),
                    ),
                    MeloraChip(
                      'Licences',
                      icon: LucideIcons.scale,
                      onTap: () =>
                          showLicensePage(context: context, applicationName: 'Melora', applicationVersion: appVersion),
                    ),
                    if (desktop)
                      MeloraChip('Shortcuts', icon: LucideIcons.keyboard, onTap: () => showShortcuts(context)),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.text});
  final String title;
  final String? text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: MeloraText.heading.copyWith(color: c.ink)),
        ),
        if (text case final text?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(text, style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink3)),
          ),
      ],
    );
    final card = Pane(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 20, children: children),
    );
    return PageSection(
      bottom: 28,
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < 820
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [intro, card])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 260,
                    child: Padding(padding: const EdgeInsets.only(top: 18), child: intro),
                  ),
                  const SizedBox(width: 32),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: card),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.title, this.control, {this.text});
  final String title;
  final String? text;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: MeloraText.title.copyWith(color: c.ink)),
        if (text case final text?)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(text, style: MeloraText.meta.copyWith(color: c.ink3, height: 1.4)),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 440 && control is! Switch
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [words, control])
          : Row(
              children: [
                Expanded(child: words),
                const SizedBox(width: 16),
                control,
              ],
            ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.title, this.text, this.value, this.onChanged);
  final String title, text;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: _Line(
        title,
        Switch(value: value, onChanged: onChanged),
        text: text,
      ),
    ),
  );
}

class _Pick extends StatelessWidget {
  const _Pick(this.title, this.text, this.value, this.options);
  final String title, text, value;
  final List<MenuEntry> options;

  @override
  Widget build(BuildContext context) => _Line(
    title,
    Builder(
      builder: (context) => MeloraButton(
        value,
        icon: LucideIcons.chevronsUpDown,
        small: true,
        onPressed: () => showMeloraMenu(context, entries: options),
      ),
    ),
    text: text,
  );
}

/// Services in the user's order, each with a switch and a mark for the main one.
class _ServiceList extends StatelessWidget {
  const _ServiceList(this.settings);
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final store = context.app.settings;
    Widget row(MusicService service, {required bool enabled, required int index, required Widget end}) {
      final main = settings.defaultService == service.id && enabled;
      return Material(
        key: ValueKey(service.id),
        color: Colors.transparent,
        child: SizedBox(
          height: 54,
          child: Row(
            children: [
              if (!service.isCustom)
                ReorderableDragStartListener(
                  index: index,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 14, 12, 14),
                      child: Icon(
                        LucideIcons.gripVertical,
                        size: 17,
                        color: c.ink3,
                        semanticLabel: 'Move ${service.name}',
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(width: 29),
              Opacity(opacity: enabled ? 1 : 0.4, child: ServiceBadge(service, size: 30)),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  service.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MeloraText.title.copyWith(color: enabled ? c.ink : c.ink3),
                ),
              ),
              if (service.isPlayer && enabled)
                MeloraIconButton(
                  main ? LucideIcons.circleCheckBig : LucideIcons.circle,
                  tooltip: main ? '${service.name} is your main player' : 'Make ${service.name} your main player',
                  color: main ? c.accent : c.ink3.withValues(alpha: 0.6),
                  onPressed: () => store.update((s) => s.copyWith(defaultService: service.id)),
                ),
              const SizedBox(width: 4),
              end,
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: settings.services.length,
          onReorderItem: (from, to) => store.update((s) {
            final order = [...s.services];
            order.insert(to, order.removeAt(from));
            return s.copyWith(services: order);
          }),
          itemBuilder: (context, i) {
            final pref = settings.services[i];
            final service = builtInService(pref.id)!;
            return row(
              service,
              enabled: pref.enabled,
              index: i,
              end: Semantics(
                label: service.name,
                child: Switch(
                  value: pref.enabled,
                  onChanged: (on) => store.update(
                    (s) => s.copyWith(
                      services: [for (final p in s.services) p.id == pref.id ? ServicePref(p.id, enabled: on) : p],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        for (final custom in settings.customServices)
          row(
            custom.toService(),
            enabled: true,
            index: 0,
            end: SizedBox(
              width: 52,
              child: MeloraIconButton(
                LucideIcons.trash2,
                tooltip: 'Delete ${custom.name}',
                onPressed: () => store.update(
                  (s) => s.copyWith(
                    customServices: [
                      for (final other in s.customServices)
                        if (other.id != custom.id) other,
                    ],
                    defaultService: s.defaultService == custom.id ? 'spotify' : null,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ServiceForm extends StatefulWidget {
  const _ServiceForm();

  @override
  State<_ServiceForm> createState() => _ServiceFormState();
}

class _ServiceFormState extends State<_ServiceForm> {
  final _name = TextEditingController(), _template = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _template.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty && CustomService.isValidTemplate(_template.text.trim());

  void _save() {
    if (!_valid) return;
    context.app.settings.update((s) {
      final colors = const [0xff7048e8, 0xff0c8599, 0xffc2255c, 0xffe8590c, 0xff2b8a3e];
      return s.copyWith(
        customServices: [
          ...s.customServices,
          CustomService(
            id: 'custom-${newToken(8)}',
            name: _name.text.trim(),
            template: _template.text.trim(),
            color: colors[s.customServices.length % colors.length],
          ),
        ],
      );
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PanelBody(
    title: 'Add a service',
    subtitle: 'Anything with a search page works.',
    actions: [
      MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop()),
      MeloraButton('Add service', kind: ButtonKind.primary, onPressed: _valid ? _save : null),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 18,
      children: [
        Labelled(
          'Name',
          child: TextField(
            controller: _name,
            autofocus: true,
            maxLength: 30,
            decoration: const InputDecoration(hintText: 'My radio', counterText: ''),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Labelled(
          'Search address',
          child: TextField(
            controller: _template,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'https://example.com/search?q={query}',
              helperText: 'Put {query} where the words go, or {title} and {artist} separately.',
              helperMaxLines: 2,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
        ),
      ],
    ),
  );
}

/// Takes the user's own key for a movie database, and tries it.
class _KeyField extends StatefulWidget {
  const _KeyField(this.source);
  final KeyedSource source;

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  final _text = TextEditingController();
  late final _shell = context.shell;

  /// Only changes once a new key has been tried.
  late bool _hasKey = widget.source.isReady;
  bool _trying = false;
  late String? _problem = widget.source.refusal;

  /// A space or a slash means that more than the key was copied.
  static final _notInKeys = RegExp(r'[^\w.-]');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _try(String typed) async {
    final key = typed.trim(), name = widget.source.name;
    if (key.isEmpty || _trying) return;
    if (key.contains(_notInKeys)) {
      setState(() => _problem = 'This is more than a key. Copy only the key itself.');
      return;
    }
    setState(() {
      _trying = true;
      _problem = null;
    });
    try {
      final works = await widget.source.setKey(key);
      _shell
        ..search.again()
        ..say(works ? 'Your $name key works' : 'Your $name key is saved. There was no connection to try it.');
      // An undone removal comes from elsewhere, and leaves what is typed here alone.
      if (mounted && _text.text == typed) _text.clear();
    } on CatalogException catch (error) {
      _problem = error.message;
    } finally {
      _trying = false;
      _hasKey = widget.source.isReady;
      if (mounted) setState(() {});
    }
  }

  void _remove() {
    final key = widget.source.key!;
    widget.source.forgetKey();
    setState(() => _hasKey = false);
    _shell
      ..search.again()
      ..say('Removed your ${widget.source.name} key', action: 'Undo', onAction: () => _try(key));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final source = widget.source;
    final (adds, where) = switch (source) {
      Tmdb() => ('Posters, cast and many more titles.', 'Its API key and its access token both work.'),
      _ => (
        'Scores from IMDb, Rotten Tomatoes and Metacritic.',
        'It sends the key by mail, with a link to activate it.',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _Line(
          source.name,
          text: '$adds ${_hasKey ? 'Your key is in place.' : where}',
          _hasKey
              ? MeloraButton('Remove key', small: true, onPressed: _trying ? null : _remove)
              : MeloraButton(
                  'Get a free key',
                  icon: LucideIcons.externalLink,
                  small: true,
                  onPressed: () => context.openWeb(source.keyPage),
                ),
        ),
        TextField(
          controller: _text,
          readOnly: _trying,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            hintText: _hasKey ? 'Paste another key to replace it' : 'Paste your ${source.name} key',
            errorText: _problem,
            errorMaxLines: 3,
            prefixIcon: Icon(
              _hasKey ? LucideIcons.circleCheck : LucideIcons.keyRound,
              size: 17,
              color: _hasKey ? c.good : c.ink3,
            ),
            suffixIcon: _text.text.trim().isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    child: MeloraButton(
                      'Save key',
                      kind: ButtonKind.primary,
                      small: true,
                      busy: _trying,
                      onPressed: () => _try(_text.text),
                    ),
                  ),
          ),
          onChanged: (_) => setState(() => _problem = null),
          onSubmitted: _try,
        ),
      ],
    );
  }
}

class _UpdateSettings extends StatelessWidget {
  const _UpdateSettings();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final updates = context.app.updates, settings = context.app.settings;
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final found = updates.release != null;
        final busy = updates.status == UpdateStatus.checking || updates.status == UpdateStatus.downloading;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            _Line(
              'Version $appVersion',
              text: updateLine(updates),
              found
                  ? MeloraButton(
                      'What’s new',
                      icon: LucideIcons.sparkles,
                      kind: ButtonKind.primary,
                      small: true,
                      onPressed: () => showUpdate(context),
                    )
                  : MeloraButton('Check now', small: true, busy: busy, onPressed: updates.check),
            ),
            _Line(
              'Channel',
              text: settings.value.updateChannel.about,
              Segmented<UpdateChannel>(
                label: 'Update channel',
                value: settings.value.updateChannel,
                onChanged: (channel) {
                  settings.update((s) => s.copyWith(updateChannel: channel));
                  unawaited(updates.check());
                },
                options: [
                  for (final channel in UpdateChannel.values)
                    (value: channel, label: channel.label, count: null, icon: null),
                ],
              ),
            ),
            _Toggle(
              'Look for updates once a day',
              'Asks GitHub, where Melora is published, and sends nothing about you.',
              settings.value.checkForUpdates,
              (on) => settings.update((s) => s.copyWith(checkForUpdates: on)),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: MeloraChip(
                'All versions',
                icon: LucideIcons.externalLink,
                onTap: () => context.openWeb('${Updates.releasesPage}'),
              ),
            ),
            if (updates.status == UpdateStatus.downloading)
              LinearProgressIndicator(value: updates.progress, minHeight: 5, color: c.accent),
          ],
        );
      },
    );
  }
}

class _Data extends StatefulWidget {
  const _Data();

  @override
  State<_Data> createState() => _DataState();
}

class _DataState extends State<_Data> {
  Future<void> _restore() async {
    final app = context.app, shell = context.shell;
    try {
      final file = await app.bridge.openFile(kind: 'Melora backups', extensions: const ['json']);
      if (file == null || !mounted) return;
      await restoreBackup(context, Backup.parse(utf8.decode(file.bytes)));
    } on FormatException catch (error) {
      shell.say(error.message.startsWith('This') ? error.message : 'This file is not a Melora backup.', isError: true);
    } on PlatformException catch (error) {
      shell.say(error.message ?? 'That file can’t be opened.', isError: true);
    }
  }

  Future<void> _deleteAll() async {
    final app = context.app, shell = context.shell;
    final sure = await showPanel<bool>(context, builder: (_) => const _DeletePanel());
    if (!(sure ?? false)) return;
    app.library.importAll(const [], const [], replace: true);
    app.api.clearCache();
    shell.say('Your library is empty');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.app.library,
    builder: (context, _) {
      final empty = context.app.library.isEmpty && context.app.library.sets.isEmpty;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          MeloraButton('Back up', icon: LucideIcons.download, onPressed: empty ? null : () => saveBackup(context)),
          MeloraButton('Restore a backup', icon: LucideIcons.upload, onPressed: _restore),
          MeloraButton(
            'Delete my library',
            icon: LucideIcons.trash2,
            kind: ButtonKind.danger,
            onPressed: empty ? null : _deleteAll,
          ),
        ],
      );
    },
  );
}

class _DeletePanel extends StatefulWidget {
  const _DeletePanel();

  @override
  State<_DeletePanel> createState() => _DeletePanelState();
}

class _DeletePanelState extends State<_DeletePanel> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    final synced = context.app.sync.isSignedIn;
    return PanelBody(
      title: 'Delete your library?',
      actions: [
        MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop(false)),
        MeloraButton(
          'Delete everything',
          kind: ButtonKind.danger,
          onPressed: _typed.trim().toLowerCase() == 'delete' ? () => Navigator.of(context).pop(true) : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 18,
        children: [
          Text(
            'This removes ${describeCount(library.items)}${library.sets.isEmpty ? '' : ' and ${plural(library.sets.length, 'set')}'}, '
            'with all notes, tags, ratings and watched marks${synced ? ', from every device signed in to your account' : ''}. '
            'It can’t be undone, so back up first if you might want it again.',
            style: MeloraText.body.copyWith(color: context.colors.ink2),
          ),
          Labelled(
            'Type “delete” to confirm',
            child: TextField(autofocus: true, onChanged: (value) => setState(() => _typed = value)),
          ),
        ],
      ),
    );
  }
}
