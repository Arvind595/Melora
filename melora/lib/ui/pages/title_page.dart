import 'package:material_ui/material_ui.dart';

import '../../models/music.dart';
import 'detail_page.dart';

/// A movie or a TV show.
class TitlePage extends StatelessWidget {
  const TitlePage({required this.title, this.heroTag, super.key});
  final ScreenTitle title;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) =>
      DetailPage(entity: title, kind: title.type.one, heroTag: heroTag, facts: const [], main: const []);
}
