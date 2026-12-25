import 'package:flutter/foundation.dart';

import '../core/json.dart';
import '../core/text.dart';
import '../players/regions.dart';
import '../players/services.dart';
import 'database.dart';
import 'record_store.dart';

enum ThemeChoice {
  system('Match device'),
  light('Light'),
  dark('Dark');

  const ThemeChoice(this.label);
  final String label;
}

enum AccentChoice { violet, blue, teal, orange }

/// What the app's surfaces are made of.
enum SurfaceMaterial {
  solid('Solid', 'Plain and calm. The easiest on the battery.'),
  mica('Mica', 'Takes a hint of colour from your wallpaper.'),
  acrylic('Acrylic', 'Lets what is behind show through, softly blurred.'),
  glass('Glass', 'Frosted panes over colours from your covers.'),
  liquidGlass('Liquid Glass', 'Clear, curved glass that bends what is behind it.');

  const SurfaceMaterial(this.label, this.about);
  final String label, about;
}

/// Which releases the app is updated to.
enum UpdateChannel {
  stable('Stable', 'Finished versions only.'),
  beta('Beta', 'New things earlier, with the odd rough edge.');

  const UpdateChannel(this.label, this.about);
  final String label, about;
}

/// What the background does while a song, album, artist or set is open.
enum DetailBackground {
  plain('Plain', 'Stays as it is.'),
  color('Colour', 'Takes the main colour of the cover, or the colour of the set.'),
  cover('Cover art', 'Shows the cover, blurred and slowly moving. Sets blend their first four.');

  const DetailBackground(this.label, this.about);
  final String label, about;
}

enum LibraryView { grid, list, shelf }

enum LibrarySort {
  addedNewest('added-desc', 'Recently added'),
  addedOldest('added-asc', 'Oldest added'),
  title('title', 'Title A to Z'),
  artist('artist', 'Artist A to Z'),
  releaseNewest('year-desc', 'Newest release'),
  releaseOldest('year-asc', 'Oldest release'),
  rating('rating', 'Highest rated');

  const LibrarySort(this.id, this.label);
  final String id, label;

  bool get isAlphabetical => this == title || this == artist;
}

class Settings {
  const Settings({
    // Kept on this device.
    this.theme = ThemeChoice.dark,
    this.accent = AccentChoice.violet,
    this.material = SurfaceMaterial.solid,
    this.background = DetailBackground.cover,
    this.sound = true,
    this.motion = true,
    this.preferApps = true,
    this.libraryView = LibraryView.grid,
    this.librarySort = LibrarySort.addedNewest,
    this.importOrder = LineOrder.artistTitle,
    this.shareSetId,
    this.updateChannel = UpdateChannel.stable,
    this.checkForUpdates = true,
    this.recentSearches = const [],
    // Synced between devices.
    required this.services,
    this.customServices = const [],
    this.defaultService = 'spotify',
    required this.region,
    required this.wikiLang,
    this.showAllVersions = false,
    this.enrichOnSave = true,
  });

  final ThemeChoice theme;
  final AccentChoice accent;
  final SurfaceMaterial material;
  final DetailBackground background;
  final bool sound, motion;

  /// Open links in an installed app where there is one.
  final bool preferApps;
  final LibraryView libraryView;
  final LibrarySort librarySort;
  final LineOrder importOrder;

  /// Songs shared from other apps go straight into this set.
  final String? shareSetId;
  final UpdateChannel updateChannel;

  /// Look for a new version once a day.
  final bool checkForUpdates;
  final List<String> recentSearches;

  final List<ServicePref> services;
  final List<CustomService> customServices;
  final String defaultService;
  final String region;
  final String wikiLang;

  /// Show every recording of a song in search instead of merging versions.
  final bool showAllVersions;

  /// Fetch genres, exact links and photos after saving.
  final bool enrichOnSave;

  LinkPreferences get links => LinkPreferences(
    services: services,
    customServices: customServices,
    defaultService: defaultService,
    region: region,
  );

  Settings copyWith({
    ThemeChoice? theme,
    AccentChoice? accent,
    SurfaceMaterial? material,
    DetailBackground? background,
    bool? sound,
    bool? motion,
    bool? preferApps,
    LibraryView? libraryView,
    LibrarySort? librarySort,
    LineOrder? importOrder,
    String? Function()? shareSetId,
    UpdateChannel? updateChannel,
    bool? checkForUpdates,
    List<String>? recentSearches,
    List<ServicePref>? services,
    List<CustomService>? customServices,
    String? defaultService,
    String? region,
    String? wikiLang,
    bool? showAllVersions,
    bool? enrichOnSave,
  }) => Settings(
    theme: theme ?? this.theme,
    accent: accent ?? this.accent,
    material: material ?? this.material,
    background: background ?? this.background,
    sound: sound ?? this.sound,
    motion: motion ?? this.motion,
    preferApps: preferApps ?? this.preferApps,
    libraryView: libraryView ?? this.libraryView,
    librarySort: librarySort ?? this.librarySort,
    importOrder: importOrder ?? this.importOrder,
    shareSetId: shareSetId == null ? this.shareSetId : shareSetId(),
    updateChannel: updateChannel ?? this.updateChannel,
    checkForUpdates: checkForUpdates ?? this.checkForUpdates,
    recentSearches: recentSearches ?? this.recentSearches,
    services: services ?? this.services,
    customServices: customServices ?? this.customServices,
    defaultService: defaultService ?? this.defaultService,
    region: region ?? this.region,
    wikiLang: wikiLang ?? this.wikiLang,
    showAllVersions: showAllVersions ?? this.showAllVersions,
    enrichOnSave: enrichOnSave ?? this.enrichOnSave,
  );

  Map<String, Object?> _deviceJson() => {
    'theme': theme.name,
    'accent': accent.name,
    'material': material.name,
    'background': background.name,
    'sound': sound,
    'motion': motion,
    'preferApps': preferApps,
    'libraryView': libraryView.name,
    'librarySort': librarySort.id,
    'importOrder': importOrder.id,
    'shareSetId': shareSetId,
    'updateChannel': updateChannel.name,
    'checkForUpdates': checkForUpdates,
    'recentSearches': recentSearches,
  };

  Map<String, Object?> _sharedJson() => {
    'services': [
      for (final s in services) {'id': s.id, 'enabled': s.enabled},
    ],
    'customServices': [for (final s in customServices) s.toJson()],
    'defaultService': defaultService,
    'region': region,
    'wikiLang': wikiLang,
    'showAllVersions': showAllVersions,
    'enrichOnSave': enrichOnSave,
  };

  /// In the shape the web app reads, for backups.
  Map<String, Object?> toBackupJson() => {
    ..._deviceJson(),
    ..._sharedJson(),
    'soundEffects': sound,
    'preferDesktopApp': preferApps,
    'libraryView': libraryView == LibraryView.list ? 'list' : 'grid',
    'recentSearches': const <String>[],
  };

  /// Reads settings from any source, repairing or defaulting what is invalid.
  factory Settings.fromJson(Map<String, Object?> json) {
    T pick<T extends Enum>(List<T> values, Object? raw, T fallback, [String Function(T)? id]) {
      for (final value in values) {
        if ((id == null ? value.name : id(value)) == raw) return value;
      }
      return fallback;
    }

    final custom = CustomService.listFrom(json['customServices']);
    final services = <String, ServicePref>{};
    for (final entry in asList(json['services'])) {
      if (asMap(entry) case {'id': final String id} && final map when builtInService(id) != null) {
        services.putIfAbsent(id, () => ServicePref(id, enabled: map['enabled'] != false));
      }
    }
    // Services added in newer versions join at the end of the user's order.
    for (final service in builtInServices) {
      services.putIfAbsent(service.id, () => ServicePref(service.id, enabled: service.enabledByDefault));
    }
    final chosen = asString(json['defaultService']);
    final known = {...services.keys, for (final c in custom) c.id};
    final region = asString(json['region']) ?? '';
    final wikiLang = asString(json['wikiLang']) ?? '';
    final locale = PlatformDispatcher.instance.locale;

    return Settings(
      theme: pick(ThemeChoice.values, json['theme'], ThemeChoice.dark),
      accent: pick(AccentChoice.values, json['accent'], AccentChoice.violet),
      material: pick(SurfaceMaterial.values, json['material'], SurfaceMaterial.solid),
      background: pick(DetailBackground.values, json['background'], DetailBackground.cover),
      sound: asBool(json['sound']) ?? asBool(json['soundEffects']) ?? true,
      motion: asBool(json['motion']) ?? true,
      preferApps: asBool(json['preferApps']) ?? asBool(json['preferDesktopApp']) ?? true,
      libraryView: pick(LibraryView.values, json['libraryView'], LibraryView.grid),
      librarySort: pick(LibrarySort.values, json['librarySort'], LibrarySort.addedNewest, (s) => s.id),
      importOrder: pick(LineOrder.values, json['importOrder'], LineOrder.artistTitle, (o) => o.id),
      shareSetId: asText(json['shareSetId']),
      updateChannel: pick(UpdateChannel.values, json['updateChannel'], UpdateChannel.stable),
      checkForUpdates: asBool(json['checkForUpdates']) ?? true,
      recentSearches: asStrings(json['recentSearches']).take(12).toList(),
      services: services.values.toList(),
      customServices: custom,
      defaultService: chosen != null && known.contains(chosen) ? chosen : 'spotify',
      region: RegExp(r'^[a-z]{2}$').hasMatch(region)
          ? region
          : _firstMatch(locale.countryCode?.toLowerCase(), RegExp(r'^[a-z]{2}$'), 'us'),
      wikiLang: RegExp(r'^[a-z]{2,3}(-[a-z]+)?$').hasMatch(wikiLang)
          ? wikiLang
          : (wikiLanguages.containsKey(locale.languageCode) ? locale.languageCode : 'en'),
      showAllVersions: asBool(json['showAllVersions']) ?? false,
      enrichOnSave: asBool(json['enrichOnSave']) ?? true,
    );
  }

  static String _firstMatch(String? value, RegExp shape, String fallback) =>
      value != null && shape.hasMatch(value) ? value : fallback;
}

/// Settings, half of them synced. Appearance and layout stay on the device;
/// how music opens follows the account.
class SettingsStore extends ChangeNotifier {
  SettingsStore(this._db, this._records) {
    _value = _read();
    _records.listen((change) {
      if (!change.ids.contains(_shared)) return;
      _value = _read();
      notifyListeners();
    });
  }

  static const _shared = 'pref/shared', _device = 'settings';

  final MeloraDatabase _db;
  final RecordStore _records;
  late Settings _value;

  Settings get value => _value;

  Settings _read() {
    final shared = _records[_shared];
    return Settings.fromJson({
      ...?asMap(_db.getMeta(_device)),
      if (shared != null)
        for (final e in shared.fields.entries) e.key: e.value.value,
    });
  }

  void update(Settings Function(Settings current) change) {
    final before = _value;
    final next = change(before);
    _value = next;
    _db.setMeta(_device, next._deviceJson());
    final old = before._sharedJson();
    final changed = {
      for (final MapEntry(:key, :value) in next._sharedJson().entries)
        if ('$value' != '${old[key]}') key: value,
    };
    if (changed.isEmpty) {
      notifyListeners();
    } else {
      _records.write((w) => w.setAll(_shared, changed));
    }
  }

  /// Applies settings from a backup, keeping what only makes sense here.
  void applyBackup(Map<String, Object?> json) => update((current) {
    final incoming = Settings.fromJson({...current._deviceJson(), ...current._sharedJson(), ...json});
    return incoming.copyWith(recentSearches: current.recentSearches);
  });

  void rememberSearch(String query) {
    final text = query.trim();
    if (text.length < 2 || _value.recentSearches.firstOrNull == text) return;
    update(
      (s) => s.copyWith(
        recentSearches: [
          text,
          for (final old in s.recentSearches)
            if (old.toLowerCase() != text.toLowerCase()) old,
        ].take(12).toList(),
      ),
    );
  }

  void reset() {
    _db.setMeta(_device, null);
    _records.write((w) => w.delete(_shared));
    _value = _read();
    notifyListeners();
  }
}
