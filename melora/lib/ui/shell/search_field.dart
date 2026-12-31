import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/mark.dart';
import 'catalog_search.dart';
import 'shell_controller.dart';

/// The catalog search field. In the top bar on desktop, on the search page on
/// phones. The mark beside it plays while results are on their way.
class SearchField extends StatefulWidget {
  const SearchField({this.showShortcut = false, super.key});
  final bool showShortcut;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final ShellController _shell = context.shell;
  late final CatalogSearch _search = _shell.search;
  late final _text = TextEditingController(text: _search.text);

  @override
  void initState() {
    super.initState();
    _search.addListener(_follow);
    _shell.searchFocus.addListener(_refresh);
  }

  @override
  void dispose() {
    _search.removeListener(_follow);
    _shell.searchFocus.removeListener(_refresh);
    _text.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  /// A suggestion or recent search was chosen somewhere else.
  void _follow() {
    if (!_shell.searchFocus.hasFocus && _text.text.trim() != _search.text) {
      _text.text = _search.text;
    }
    setState(() {});
  }

  void _typed(String value) {
    setState(() {});
    if (_shell.current != Section.search) _shell.go(Section.search);
    _search.type(value);
  }

  void _clear() {
    _text.clear();
    _search.submit('');
    _shell.searchFocus.requestFocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final focused = _shell.searchFocus.hasFocus;
    final loading =
        _text.text.trim().length > 1 &&
        (_text.text.trim() != _search.text || CatalogSearch.order.any((type) => _search[type].isLoading));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _text.text.isEmpty ? _shell.searchFocus.unfocus() : _clear(),
      },
      child: Pane(
        kind: PaneKind.chrome,
        radius: 23,
        color: focused ? c.raised : c.surface,
        child: AnimatedContainer(
          duration: context.motion(180),
          height: 46,
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: focused ? c.accent : c.line, width: focused ? 1.5 : 1),
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 15, right: 11),
                child: AnimatedSwitcher(
                  duration: context.motion(200),
                  child: loading
                      ? const MeloraMark(key: ValueKey('mark'), size: 20, playing: true)
                      : Icon(
                          LucideIcons.search,
                          key: const ValueKey('icon'),
                          size: 19,
                          color: focused ? c.accent : c.ink3,
                        ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _text,
                  focusNode: _shell.searchFocus,
                  onChanged: _typed,
                  onSubmitted: (value) {
                    if (value.trim().isEmpty) return;
                    _shell.searchFor(value);
                  },
                  textInputAction: TextInputAction.search,
                  style: MeloraText.body.copyWith(color: c.ink, height: 1.3),
                  decoration: InputDecoration(
                    hintText: 'Search music, movies and TV shows',
                    filled: false,
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintStyle: MeloraText.body.copyWith(color: c.ink3, height: 1.3),
                  ),
                ),
              ),
              if (_text.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: MeloraIconButton(
                    LucideIcons.x,
                    tooltip: 'Clear search',
                    onPressed: _clear,
                    size: 34,
                    iconSize: 17,
                  ),
                )
              else if (widget.showShortcut && !focused)
                const Padding(padding: EdgeInsets.only(right: 14), child: KeyCap('Ctrl K')),
            ],
          ),
        ),
      ),
    );
  }
}

class KeyCap extends StatelessWidget {
  const KeyCap(this.keys, {super.key});
  final String keys;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: c.line),
        ),
        child: Text(keys, style: MeloraText.number.copyWith(fontSize: 11.5, height: 1.1, color: c.ink3)),
      ),
    );
  }
}
