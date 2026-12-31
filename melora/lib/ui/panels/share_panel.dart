import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/music.dart';
import '../../players/services.dart';
import '../../share/share_code.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/cover.dart';
import '../widgets/crate_art.dart';
import '../widgets/panel.dart';
import '../widgets/qr_art.dart';

/// Shows a code to scan for a single item.
Future<void> shareEntity(BuildContext context, MusicEntity entity) =>
    showPanel<void>(context, maxWidth: 440, builder: (_) => _SharePanel(entity: entity));

/// The same for a set. What it holds is in the code itself.
Future<void> shareSet(BuildContext context, MusicSet set, List<LibraryItem> items) => showPanel<void>(
  context,
  maxWidth: 440,
  builder: (_) => _SharePanel(set: set, items: items),
);

/// The same for everything in the library.
Future<void> shareLibrary(BuildContext context) =>
    showPanel<void>(context, maxWidth: 440, builder: (_) => _SharePanel(items: context.app.library.items));

/// One thing a code can lead to.
typedef _Target = ({String label, MusicService? service, String text});

class _SharePanel extends StatefulWidget {
  const _SharePanel({this.entity, this.set, this.items = const []});
  final MusicEntity? entity;
  final MusicSet? set;
  final List<LibraryItem> items;

  @override
  State<_SharePanel> createState() => _SharePanelState();
}

class _SharePanelState extends State<_SharePanel> {
  final _poster = GlobalKey();
  late final List<_Target> _targets = _findTargets();
  int _target = 0;
  bool _personal = false;
  late Uint8List _packed = _pack();

  bool get _isLibrary => widget.entity == null && widget.set == null;

  late final MusicEntity? _best = switch (widget.entity) {
    final entity? => context.app.library.savedVersionOf(entity)?.entity ?? entity,
    null => null,
  };

  /// Where the code of a single item can lead. Melora understands all of them.
  /// Empty when it has no page anywhere, and the code has to say it all.
  List<_Target> _findTargets() {
    final best = _best;
    if (best == null) return const [];
    if (best is ScreenTitle) {
      if (best.manual) return const [];
      return [
        for (final MapEntry(key: db, value: number) in best.numbers.entries)
          (
            label: db.label,
            service: titleServices.where((s) => s.id == db.name).firstOrNull,
            text: db.pageOf(best.type, number),
          ),
      ]..sort((a, b) => a.text == best.pageUrl ? -1 : (b.text == best.pageUrl ? 1 : 0));
    }
    final prefs = context.app.settings.value.links;
    final exact = [
      for (final link in linksFor(best, prefs, players: true))
        if (link.exact) (label: link.service.name, service: link.service, text: link.url),
    ]..sort((a, b) => a.service.id == prefs.defaultService ? -1 : (b.service.id == prefs.defaultService ? 1 : 0));
    return [
      for (final one in exact) (label: one.label, service: one.service, text: one.text),
      if (!best.manual) (label: 'MusicBrainz', service: null, text: best.pageUrl),
    ];
  }

  Uint8List _pack() {
    if (_best case final best?) return SharedMusic(title: best.title, items: [SharedItem(best)]).pack();
    final library = context.app.library;
    final set = widget.set;
    return (set != null
            ? SharedMusic.ofSet(set, widget.items)
            : SharedMusic.ofLibrary('A library', widget.items, library.sets, withPersonal: _personal))
        .pack();
  }

  /// Null when it takes more than one code.
  String? get _text => _targets.isEmpty ? ShareCode.single(_packed) : _targets[_target].text;

  Future<Uint8List> _picture() async {
    final boundary = _poster.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  String get _title => widget.entity?.title ?? widget.set?.name ?? 'My library';

  Future<void> _save() async {
    final bridge = context.app.bridge, shell = context.shell;
    final file = '${safeFileName(_title)}.png';
    if (await bridge.savePicture(name: file, png: await _picture())) shell.say('Saved $file');
  }

  Future<void> _send() async {
    final bridge = context.app.bridge;
    final entity = widget.entity;
    final text = entity == null ? _title : [entity.fullName, _text!].join('\n');
    await bridge.share(text, png: await _picture());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final android = Theme.of(context).platform == TargetPlatform.android;
    final text = _text;
    final stream = text == null ? CodeStream(_packed) : null;
    final tooMuch = stream != null && stream.pieces > CodeStream.most;
    final entity = widget.entity;
    return PanelBody(
      title: entity != null ? 'Share ${entity.type.word}' : (_isLibrary ? 'Share your library' : 'Share set'),
      actions: [
        if (text != null) ...[
          MeloraButton(
            'Save picture',
            icon: LucideIcons.download,
            kind: android ? ButtonKind.tonal : ButtonKind.primary,
            onPressed: _save,
          ),
          if (android) MeloraButton('Send', icon: LucideIcons.share2, kind: ButtonKind.primary, onPressed: _send),
        ] else
          MeloraButton('Done', kind: ButtonKind.primary, onPressed: () => Navigator.of(context).pop()),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 18,
        children: [
          if (tooMuch)
            Text(
              'Your library is too large to hand over by code. Sign in with Google to have it on both devices, '
              'or send a backup file from Settings.',
              style: MeloraText.body.copyWith(color: c.ink2),
            )
          else
            RepaintBoundary(
              key: _poster,
              child: _Poster(
                entity: entity,
                set: widget.set,
                items: widget.items,
                code: text != null
                    ? AnimatedSwitcher(
                        duration: context.motion(260),
                        child: QrArt(text, key: ValueKey(text), ink: const Color(0xff24153f)),
                      )
                    : _Moving(stream!),
              ),
            ),
          if (_targets.isNotEmpty)
            Labelled(
              'The code opens in',
              // A third button below would leave no room for the words on a phone.
              trailing: MeloraButton(
                'Copy link',
                icon: LucideIcons.link,
                small: true,
                kind: ButtonKind.ghost,
                onPressed: () => context.copyText(_targets[_target].text, 'Link copied'),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (i, target) in _targets.indexed)
                    MeloraChip(
                      target.label,
                      dot: target.service == null ? null : Color(target.service!.color),
                      selected: i == _target,
                      onTap: () => setState(() => _target = i),
                    ),
                ],
              ),
            ),
          if (_isLibrary && !tooMuch)
            MergeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _setPersonal(!_personal),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Include my ratings, tags and notes',
                        style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink),
                      ),
                    ),
                    Switch(value: _personal, onChanged: _setPersonal),
                  ],
                ),
              ),
            ),
          if (!tooMuch)
            Text(
              stream != null
                  ? 'Choose Scan in Melora on the other device and hold it still. It takes about '
                        '${plural((stream.pieces * 1.3 / _Moving.perSecond).ceil().clamp(2, 999), 'second')}, '
                        'and it doesn’t matter if some codes are missed.'
                  : _targets.isEmpty
                  ? 'Choose Scan in Melora on the other device. Everything is in the code itself.'
                  : 'Any camera opens ${_targets[_target].service?.isPlayer ?? false ? 'this in the app' : 'its page'}. '
                        'In Melora, choose Scan to save it.',
              style: MeloraText.meta.copyWith(color: c.ink3, height: 1.45),
            ),
        ],
      ),
    );
  }

  void _setPersonal(bool on) => setState(() {
    _personal = on;
    _packed = _pack();
  });
}

/// The picture that is shown, saved and sent: what it is, and its code.
class _Poster extends StatelessWidget {
  const _Poster({required this.entity, required this.set, required this.items, required this.code});
  final MusicEntity? entity;
  final MusicSet? set;
  final List<LibraryItem> items;
  final Widget code;

  @override
  Widget build(BuildContext context) {
    final entity = this.entity, set = this.set;
    final lead = entity ?? items.firstOrNull?.entity;
    Widget poster(Color tint) {
      final deep = HSLColor.fromColor(tint);
      final top = deep.withLightness(0.24).withSaturation((deep.saturation * 0.8).clamp(0, 0.7)).toColor();
      final bottom = deep.withLightness(0.1).withSaturation((deep.saturation * 0.7).clamp(0, 0.6)).toColor();
      const ink = Color(0xfff7f3ff);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: set != null
                        ? CrateArt(color: Color(set.color), items: items)
                        : (lead == null ? null : Cover(lead, full: true)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entity?.title ?? set?.name ?? 'My library',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: archivo(20, weight: 740, width: 108, height: 1.15, spacing: -0.3, color: ink),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          entity != null ? describe(entity) : describeCount(items),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: MeloraText.meta.copyWith(color: ink.withValues(alpha: 0.72)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              ClipRRect(borderRadius: BorderRadius.circular(14), child: code),
            ],
          ),
        ),
      );
    }

    return set != null || lead == null
        ? poster(Color(set?.color ?? MusicSet.defaultColor))
        : CoverTint(entity: lead, builder: (context, tint) => poster(tint));
  }
}

/// A library as codes in quick succession. This moves even when animations are
/// off, since the movement is the message.
class _Moving extends StatefulWidget {
  const _Moving(this.stream);
  final CodeStream stream;

  /// As fast as cameras keep up with.
  static const perSecond = 9;

  @override
  State<_Moving> createState() => _MovingState();
}

class _MovingState extends State<_Moving> {
  late final Timer _timer;
  int _at = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 1000 ~/ _Moving.perSecond), (_) => setState(() => _at++));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => QrArt(widget.stream.frame(_at), withMark: false, ink: const Color(0xff120a22));
}
