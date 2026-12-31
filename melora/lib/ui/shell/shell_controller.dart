import 'package:flutter/scheduler.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/music.dart';
import '../app_scope.dart';
import '../pages/album_page.dart';
import '../pages/artist_page.dart';
import '../pages/set_page.dart';
import '../pages/song_page.dart';
import '../pages/title_page.dart';
import '../theme/ambience.dart';
import '../widgets/watch.dart';
import 'catalog_search.dart';
import 'page_route.dart';

enum Section {
  home('Home', LucideIcons.house),
  search('Search', LucideIcons.search),
  library('Library', LucideIcons.library),
  sets('Sets', LucideIcons.layers),
  import('Import', LucideIcons.clipboardPaste),
  settings('Settings', LucideIcons.settings);

  const Section(this.label, this.icon);
  final String label;
  final IconData icon;

  /// The ones with a place in the phone's bottom bar.
  static const main = [home, search, library, sets];
}

/// What the library page is showing.
class LibraryFilter {
  const LibraryFilter({
    this.type,
    this.text = '',
    this.tags = const {},
    this.minRating = 0,
    this.setId,
    this.unsorted = false,
    this.decade,
    this.watch,
  });

  final ItemType? type;
  final String text;
  final Set<String> tags;
  final int minRating;
  final String? setId;

  /// Only items that are in no set.
  final bool unsorted;

  /// First year of the decade of release, such as 1970.
  final int? decade;

  /// Only movies and shows with this mark.
  final WatchMark? watch;

  /// Whether anything besides the type narrows the list.
  bool get isActive => activeCount > 0 || text.isNotEmpty || watch != null;

  /// How many are on in the filter panel. The text and the marks are on the page.
  int get activeCount =>
      tags.length + (minRating > 0 ? 1 : 0) + (setId != null ? 1 : 0) + (unsorted ? 1 : 0) + (decade != null ? 1 : 0);

  LibraryFilter copyWith({
    ItemType? Function()? type,
    String? text,
    Set<String>? tags,
    int? minRating,
    String? Function()? setId,
    bool? unsorted,
    int? Function()? decade,
    WatchMark? Function()? watch,
  }) => LibraryFilter(
    type: type == null ? this.type : type(),
    text: text ?? this.text,
    tags: tags ?? this.tags,
    minRating: minRating ?? this.minRating,
    setId: setId == null ? this.setId : setId(),
    unsorted: unsorted ?? this.unsorted,
    decade: decade == null ? this.decade : decade(),
    watch: watch == null ? this.watch : watch(),
  );

  LibraryFilter cleared() => LibraryFilter(type: type);
}

class ToastData {
  ToastData(this.message, {this.actionLabel, this.onAction, this.isError = false});
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;
}

/// Where the user is. Every section keeps its own stack of pages, so switching
/// between them never loses a place.
class ShellController extends ChangeNotifier {
  ShellController(this.search);

  final CatalogSearch search;
  final filter = ValueNotifier(const LibraryFilter());
  final toast = ValueNotifier<ToastData?>(null);

  /// Whether Melora is a small window that stays above others. Windows only.
  /// Going anywhere brings the full window back.
  final mini = ValueNotifier(false);

  /// Colours the room by what is on show.
  final ambience = Ambience()..show(Section.home);

  /// The search field in the desktop top bar or on the phone's search page.
  final searchFocus = FocusNode(debugLabel: 'Search');

  final navigators = {for (final section in Section.values) section: GlobalKey<NavigatorState>()};
  final _depth = {for (final section in Section.values) section: 0};
  final _scrollToTop = {for (final section in Section.values) section: Signal()};

  Section _current = Section.home;
  final _trail = <Section>[];

  Section get current => _current;
  bool get canGoBack => _depth[_current]! > 0 || _trail.isNotEmpty;

  /// Tells a section's first page to scroll up, when its tab is pressed again.
  Listenable topRequests(Section section) => _scrollToTop[section]!;

  void go(Section section) {
    mini.value = false;
    if (section == _current) {
      final navigator = navigators[section]!.currentState;
      if (navigator?.canPop() ?? false) {
        navigator!.popUntil((route) => route.isFirst);
      } else {
        _scrollToTop[section]!.fire();
      }
      return;
    }
    _trail
      ..remove(section)
      ..add(_current);
    // Home is where going back ends.
    if (section == Section.home) _trail.clear();
    _show(section);
  }

  void _show(Section section) {
    _current = section;
    ambience.show(section);
    notifyListeners();
  }

  /// Returns false when there is nowhere to go back to.
  bool back() {
    final navigator = navigators[_current]!.currentState;
    if (navigator?.canPop() ?? false) {
      navigator!.maybePop();
      return true;
    }
    if (_trail.isEmpty) return false;
    _show(_trail.removeLast());
    return true;
  }

  void depthChanged(Section section, int change) {
    _depth[section] = _depth[section]! + change;
    // Called while a navigator is building its first route.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }

  void push(Widget page) {
    mini.value = false;
    navigators[_current]!.currentState?.push(MeloraRoute<void>((_) => page));
  }

  /// Opens an item's page. [heroTag] is the tag of the cover it was opened
  /// from, which then travels to the new page.
  void openEntity(MusicEntity entity, {Object? heroTag}) => push(switch (entity) {
    Song() => SongPage(song: entity, heroTag: heroTag),
    Album() => AlbumPage(album: entity, heroTag: heroTag),
    Artist() => ArtistPage(artist: entity, heroTag: heroTag),
    ScreenTitle() => TitlePage(title: entity, heroTag: heroTag),
  });

  void openArtist(ArtistRef artist) => openEntity(Artist(mbid: artist.id, title: artist.name));

  void openSet(String id, {Object? heroTag}) => push(SetPage(id: id, heroTag: heroTag));

  void openLibrary(LibraryFilter wanted) {
    mini.value = false;
    filter.value = wanted;
    navigators[Section.library]!.currentState?.popUntil((route) => route.isFirst);
    if (_current != Section.library) go(Section.library);
  }

  void searchFor(String text) {
    mini.value = false;
    search.submit(text);
    navigators[Section.search]!.currentState?.popUntil((route) => route.isFirst);
    if (_current != Section.search) go(Section.search);
  }

  void focusSearch() {
    mini.value = false;
    if (_current != Section.search && searchFocus.context == null) go(Section.search);
    SchedulerBinding.instance.addPostFrameCallback((_) => searchFocus.requestFocus());
  }

  void say(String message, {String? action, VoidCallback? onAction, bool isError = false}) =>
      toast.value = ToastData(message, actionLabel: action, onAction: onAction, isError: isError);

  @override
  void dispose() {
    filter.dispose();
    toast.dispose();
    mini.dispose();
    ambience.dispose();
    searchFocus.dispose();
    search.dispose();
    super.dispose();
  }
}

/// A signal without a value.
class Signal extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// Gives the background its [scene] for as long as this is on a page.
class Mood extends StatefulWidget {
  const Mood({required this.scene, required this.child, super.key});
  final Scene scene;
  final Widget child;

  @override
  State<Mood> createState() => _MoodState();
}

class _MoodState extends State<Mood> {
  late final ShellController _shell = context.shell;
  late final Section _section = _shell.current;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(Mood old) {
    super.didUpdateWidget(old);
    if (widget.scene != old.scene) _ask();
  }

  // The background is above this in the tree, so it is told after the frame.
  void _ask() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _shell.ambience.ask(this, _section, widget.scene);
  });

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _shell.ambience.withdraw(this));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
