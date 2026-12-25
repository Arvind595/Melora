import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../players/services.dart';
import '../actions.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/panel.dart';
import '../widgets/service_badge.dart';

/// One way to get music out of another app.
class _Way {
  const _Way(this.title, this.steps, {this.note, this.link, this.linkLabel});
  final String title;
  final List<String> steps;
  final String? note, link, linkLabel;
}

/// How to bring music over from each app. Only ways that work without giving
/// anyone a password.
class ImportGuide {
  const ImportGuide(this.serviceId, this.name, this._ways);

  /// Null for guides that are not about a single service.
  final String? serviceId;
  final String name;
  final List<_Way> Function({required bool phone}) _ways;

  static const _transfer = _Way(
    'A whole playlist',
    [
      'Open TuneMyMusic in a browser and choose this app as the source.',
      'As the destination, choose “Export to file” and CSV.',
      'Open the file in Melora.',
    ],
    note: 'TuneMyMusic is an independent website. It asks for access to your account with the other app.',
    link: 'https://www.tunemymusic.com/transfer',
    linkLabel: 'Open TuneMyMusic',
  );

  static _Way _song({required bool phone, String app = 'the app'}) => _Way(
    'One song',
    phone
        ? ['Open the song in $app and press Share.', 'Choose Melora.']
        : ['Copy the link of the song in $app.', 'Paste it into Melora.'],
  );

  static final all = <ImportGuide>[
    ImportGuide(
      'spotify',
      'Spotify',
      ({required phone}) => [
        _Way(
          'A song or a playlist',
          phone
              ? ['Open it in Spotify and press Share.', 'Choose Melora. It may be behind “More”.']
              : [
                  'Open the menu of the song or playlist and choose Share, then Copy link.',
                  'Paste the link into Melora.',
                ],
          note: 'Playlists have to be public, and Spotify shows the first 100 songs.',
        ),
        const _Way('Long and private playlists, and Liked Songs', [
          'Open the playlist in Spotify on a computer and click any song in it.',
          'Press Ctrl+A to select all, then Ctrl+C to copy.',
          'Paste into Melora with Ctrl+V.',
        ], note: 'Spotify copies one link per song, and Melora looks each of them up.'),
        const _Way(
          'All playlists at once',
          [
            'Open Exportify in a browser, sign in to Spotify there and choose Export All.',
            'Open the downloaded zip file in Melora as it is.',
          ],
          note:
              'Exportify is a free, independent website. Spotify also sends you all your data itself: '
              'ask for it under Privacy in your account, and open the zip file in Melora when it arrives.',
          link: 'https://exportify.net',
          linkLabel: 'Open Exportify',
        ),
      ],
    ),
    ImportGuide(
      'apple-music',
      'Apple Music',
      ({required phone}) => [
        _Way(
          'A song or a playlist',
          phone
              ? ['Open it in Apple Music and press Share.', 'Choose Melora.']
              : [
                  'Open the menu of the song or playlist and choose Share, then Copy link.',
                  'Paste the link into Melora.',
                ],
          note: 'For your own playlists, first turn on “Show on My Profile and in Search”.',
        ),
        const _Way('Everything, from a computer', [
          'In iTunes or Music, open File, then Library, and choose Export Library.',
          'For a single playlist, choose Export Playlist there instead.',
          'Open the file in Melora.',
        ]),
      ],
    ),
    ImportGuide(
      'youtube-music',
      'YouTube Music',
      ({required phone}) => [
        _Way(
          'A song or a playlist',
          phone
              ? ['Open it in YouTube Music or YouTube and press Share.', 'Choose Melora.']
              : ['Copy its address from the browser.', 'Paste it into Melora.'],
          note: 'Playlists have to be public or unlisted, and the first 100 songs are read.',
        ),
        const _Way(
          'Everything',
          [
            'Open Google Takeout, deselect all, and tick YouTube and YouTube Music.',
            'Under “All data included”, keep playlists and music library songs.',
            'Open the zip file in Melora when Google has prepared it.',
          ],
          link: 'https://takeout.google.com/settings/takeout/custom/youtube',
          linkLabel: 'Open Google Takeout',
        ),
      ],
    ),
    ImportGuide('jiosaavn', 'JioSaavn', ({required phone}) => [_song(phone: phone, app: 'JioSaavn'), _transfer]),
    ImportGuide(
      'amazon-music',
      'Amazon Music',
      ({required phone}) => [_song(phone: phone, app: 'Amazon Music'), _transfer],
    ),
    ImportGuide('gaana', 'Gaana', ({required phone}) => [_song(phone: phone, app: 'Gaana'), _transfer]),
    ImportGuide('tidal', 'TIDAL', ({required phone}) => [_song(phone: phone, app: 'TIDAL'), _transfer]),
    ImportGuide('deezer', 'Deezer', ({required phone}) => [_song(phone: phone, app: 'Deezer'), _transfer]),
    ImportGuide('soundcloud', 'SoundCloud', ({required phone}) => [_song(phone: phone, app: 'SoundCloud'), _transfer]),
    ImportGuide(null, 'Shazam', ({required phone}) => [_song(phone: phone, app: 'Shazam')]),
    ImportGuide(
      null,
      'Another app',
      ({required phone}) => [
        const _Way('A playlist file', [
          'Look for Export, Save as or Share in the app’s playlist menu.',
          'Melora reads CSV, TXT, M3U, PLS, XSPF, JSPF, WPL and iTunes XML files, also zipped.',
        ]),
        _song(phone: phone),
        _transfer,
      ],
    ),
  ];
}

Future<void> showImportGuide(BuildContext context, ImportGuide guide) =>
    showPanel<void>(context, maxWidth: 560, builder: (_) => _GuidePanel(guide));

class _GuidePanel extends StatelessWidget {
  const _GuidePanel(this.guide);
  final ImportGuide guide;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final phone = Theme.of(context).platform == TargetPlatform.android;
    return PanelBody(
      title: 'From ${guide.name}',
      actions: [MeloraButton('Got it', kind: ButtonKind.primary, onPressed: () => Navigator.of(context).pop())],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 26,
        children: [
          for (final way in guide._ways(phone: phone))
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(way.title, style: MeloraText.title.copyWith(color: c.ink)),
                const SizedBox(height: 10),
                for (final (i, step) in way.steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 24,
                          child: Text(
                            '${i + 1}',
                            style: MeloraText.number.copyWith(fontSize: 14.5, height: 1.5, color: c.accent),
                          ),
                        ),
                        Expanded(
                          child: Text(step, style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2)),
                        ),
                      ],
                    ),
                  ),
                if (way.note case final note?)
                  Padding(
                    padding: const EdgeInsets.only(left: 24, top: 2),
                    child: Text(note, style: MeloraText.meta.copyWith(color: c.ink3, height: 1.45)),
                  ),
                if (way.link case final link?)
                  Padding(
                    padding: const EdgeInsets.only(left: 24, top: 10),
                    child: MeloraButton(
                      way.linkLabel!,
                      icon: LucideIcons.externalLink,
                      small: true,
                      onPressed: () => context.openWeb(link),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The app's badge, or a neutral one.
class GuideBadge extends StatelessWidget {
  const GuideBadge(this.guide, {this.size = 34, super.key});
  final ImportGuide guide;
  final double size;

  @override
  Widget build(BuildContext context) {
    final service = guide.serviceId == null ? null : builtInService(guide.serviceId!);
    if (service != null) return ServiceBadge(service, size: size);
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: c.high, shape: BoxShape.circle),
        child: Icon(
          guide.name == 'Shazam' ? LucideIcons.audioWaveform : LucideIcons.ellipsis,
          size: size * 0.48,
          color: c.ink2,
        ),
      ),
    );
  }
}
