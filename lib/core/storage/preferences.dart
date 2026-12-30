import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/crash_reports.dart';
import '../diagnostics/event_log.dart';
import '../diagnostics/start_record.dart';

/// The two UI languages. English is the default.
enum AppLanguage {
  english('en'),
  arabic('ar');

  const AppLanguage(this.code);

  final String code;

  Locale get locale => Locale(code);

  static AppLanguage? fromCode(String? code) {
    for (final l in values) {
      if (l.code == code) return l;
    }
    return null;
  }
}

/// The default stream quality. The player picks the closest one a title has.
enum PreferredQuality {
  p2160(2160),
  p1080(1080),
  p720(720),
  p480(480),
  p360(360);

  const PreferredQuality(this.height);

  /// The quality class in pixels, as `VideoSource.height` reports it.
  final int height;

  static PreferredQuality? fromHeight(int? height) {
    for (final q in values) {
      if (q.height == height) return q;
    }
    return null;
  }
}

/// The default subtitle language.
enum SubtitlePreference { arabic, english, off }

/// How big subtitles are drawn (PLAYER.md §7.2). [scale] sizes the Flutter
/// layer and libass (`sub-scale`) alike: even steps, each about 1.2 times
/// the one before.
enum SubtitleSize {
  extraSmall(0.7),
  small(0.85),
  medium(1),
  large(1.2),
  extraLarge(1.45);

  const SubtitleSize(this.scale);

  final double scale;

  /// One step bigger or smaller (the player's − and +), or `null` at the end.
  SubtitleSize? step(int by) {
    final i = index + by;
    return i < 0 || i >= values.length ? null : values[i];
  }
}

/// What keeps plain subtitles readable over the picture (PLAYER.md §7.2).
enum SubtitleBackground {
  /// A dark outline around the letters.
  outline,

  /// A dark box behind the lines, for bright scenes and over text that is
  /// part of the picture.
  box;

  SubtitleBackground get next => values[(index + 1) % values.length];
}

/// Where plain subtitles sit (`SubtitleLayer.bottomFor`).
enum SubtitlePosition {
  /// Close to the bottom edge: in the black bar under a wide film.
  low,
  normal,

  /// Above subtitles and signs that are part of the picture.
  high;

  SubtitlePosition get next => values[(index + 1) % values.length];
}

/// How far a double tap on a side of the video (phones and tablets,
/// PLAYER.md §9.1) and the player's ← and → keys (§9.2) skip. The ±10 s
/// buttons and Shift with an arrow (60 s) don't follow it.
enum SkipStep {
  s5(5),
  s10(10),
  s15(15),
  s20(20),
  s30(30),
  s60(60);

  const SkipStep(this.seconds);

  final int seconds;

  Duration get duration => Duration(seconds: seconds);

  static SkipStep? fromSeconds(int? seconds) {
    for (final s in values) {
      if (s.seconds == seconds) return s;
    }
    return null;
  }
}

/// Whether the browsing screens on phones and tablets may turn sideways.
/// Auto by default, so the device's own auto-rotate setting decides; with
/// [portrait], browsing stays upright. The player is always landscape.
enum ScreenRotation { portrait, auto }

/// The selectable dark cinema colour profiles. [marquee] (cocoa & warm gold)
/// is the default; [bordeaux] is the obsidian-black & Bordeaux red profile;
/// [tigris] is the river-at-night & turquoise profile.
enum AppThemeProfile {
  marquee('marquee'),
  bordeaux('bordeaux'),
  tigris('tigris');

  const AppThemeProfile(this.code);

  final String code;

  static AppThemeProfile? fromCode(String? code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

/// Android phones and tablets: whether finished downloads (in
/// `Movies/Cinemakom`) show in the gallery, video apps and media pickers.
/// [hide] puts a `.nomedia` file in the folder; the files stay where they
/// are (docs/DOWNLOADS.md §5.6a).
enum DownloadsInGallery { show, hide }

/// How many connections a new download uses: its ranges
/// (docs/DOWNLOADS.md §13.31, decision 19). Never 1, which is another path
/// in the engine (two downloads at a time, nothing hashed while
/// downloading), and never over 6: Android runs at most 8 jobs an app, and
/// each range is one.
enum DownloadConnections {
  light(2),
  standard(4),
  fast(6);

  const DownloadConnections(this.count);

  final int count;
}

/// TV: the keyboard Search opens (docs/TV.md §7.6). [cinemakom] is our own,
/// moved with the remote like the rest of the app. [system] is the TV's: it
/// has voice typing, but on some TVs the arrows never reach it.
enum TvKeyboardChoice { cinemakom, system }

/// The user's settings. [language] is null until the first-launch picker
/// has been answered.
class AppSettings {
  const AppSettings({
    this.language,
    this.theme = AppThemeProfile.marquee,
    this.defaultQuality = PreferredQuality.p2160,
    this.defaultSubtitle = SubtitlePreference.arabic,
    this.subtitleSize = SubtitleSize.medium,
    this.subtitleBackground = SubtitleBackground.outline,
    this.subtitlePosition = SubtitlePosition.normal,
    this.skipStep = SkipStep.s10,
    this.skipIntros = false,
    this.screenRotation = ScreenRotation.auto,
    this.downloadFolder,
    this.downloadsInGallery = DownloadsInGallery.show,
    this.downloadConnections = DownloadConnections.standard,
    this.showFrameRate = false,
    this.checkForUpdates = true,
    this.crashReports = true,
    this.tvKeyboard = TvKeyboardChoice.cinemakom,
  });

  final AppLanguage? language;
  final AppThemeProfile theme;
  final PreferredQuality defaultQuality;
  final SubtitlePreference defaultSubtitle;
  final SubtitleSize subtitleSize;
  final SubtitleBackground subtitleBackground;
  final SubtitlePosition subtitlePosition;

  /// How far a double tap (phones and tablets), an arrow key (desktop) or
  /// the remote's Left and Right (TV, where a held arrow speeds up from it:
  /// docs/TV.md §8) skips.
  final SkipStep skipStep;

  /// Skips a title's intro by itself where Skip intro would show
  /// (docs/PLAYER.md §7.5).
  final bool skipIntros;
  final ScreenRotation screenRotation;

  /// Desktop: the folder downloads go to; `null` means the default
  /// (`~/Videos/Cinemakom`).
  final String? downloadFolder;

  /// Android phones and tablets: shown by default (the owner's choice,
  /// 2026-12-08), so an update hides nothing.
  final DownloadsInGallery downloadsInGallery;

  /// For downloads started from now on; the others keep the ranges they
  /// have.
  final DownloadConnections downloadConnections;

  /// The frame rate, frame times and wheel events shown over every page
  /// (`FrameRateHud`, docs/DESKTOP.md §8.11), to check how smooth it is.
  final bool showFrameRate;

  /// Asks cinemakom.com once a day whether a newer version is out
  /// (`appUpdateProvider`).
  final bool checkForUpdates;

  /// Sends a report when the app crashes (docs/CRASHES.md §5). Shown only
  /// where the build can (`CrashReports.available`).
  final bool crashReports;

  /// TV only: which keyboard Search opens.
  final TvKeyboardChoice tvKeyboard;

  /// The language the UI shows: English until one has been chosen.
  AppLanguage get effectiveLanguage => language ?? AppLanguage.english;

  bool get hasChosenLanguage => language != null;

  AppSettings copyWith({
    AppLanguage? language,
    AppThemeProfile? theme,
    PreferredQuality? defaultQuality,
    SubtitlePreference? defaultSubtitle,
    SubtitleSize? subtitleSize,
    SubtitleBackground? subtitleBackground,
    SubtitlePosition? subtitlePosition,
    SkipStep? skipStep,
    bool? skipIntros,
    ScreenRotation? screenRotation,
    String? downloadFolder,
    DownloadsInGallery? downloadsInGallery,
    DownloadConnections? downloadConnections,
    bool? showFrameRate,
    bool? checkForUpdates,
    bool? crashReports,
    TvKeyboardChoice? tvKeyboard,
  }) => AppSettings(
    language: language ?? this.language,
    theme: theme ?? this.theme,
    defaultQuality: defaultQuality ?? this.defaultQuality,
    defaultSubtitle: defaultSubtitle ?? this.defaultSubtitle,
    subtitleSize: subtitleSize ?? this.subtitleSize,
    subtitleBackground: subtitleBackground ?? this.subtitleBackground,
    subtitlePosition: subtitlePosition ?? this.subtitlePosition,
    skipStep: skipStep ?? this.skipStep,
    skipIntros: skipIntros ?? this.skipIntros,
    screenRotation: screenRotation ?? this.screenRotation,
    downloadFolder: downloadFolder ?? this.downloadFolder,
    downloadsInGallery: downloadsInGallery ?? this.downloadsInGallery,
    downloadConnections: downloadConnections ?? this.downloadConnections,
    showFrameRate: showFrameRate ?? this.showFrameRate,
    checkForUpdates: checkForUpdates ?? this.checkForUpdates,
    crashReports: crashReports ?? this.crashReports,
    tvKeyboard: tvKeyboard ?? this.tvKeyboard,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.language == language &&
      other.theme == theme &&
      other.defaultQuality == defaultQuality &&
      other.defaultSubtitle == defaultSubtitle &&
      other.subtitleSize == subtitleSize &&
      other.subtitleBackground == subtitleBackground &&
      other.subtitlePosition == subtitlePosition &&
      other.skipStep == skipStep &&
      other.skipIntros == skipIntros &&
      other.screenRotation == screenRotation &&
      other.downloadFolder == downloadFolder &&
      other.downloadsInGallery == downloadsInGallery &&
      other.downloadConnections == downloadConnections &&
      other.showFrameRate == showFrameRate &&
      other.checkForUpdates == checkForUpdates &&
      other.crashReports == crashReports &&
      other.tvKeyboard == tvKeyboard;

  @override
  int get hashCode => Object.hash(
    language,
    theme,
    defaultQuality,
    defaultSubtitle,
    subtitleSize,
    subtitleBackground,
    subtitlePosition,
    skipStep,
    skipIntros,
    screenRotation,
    downloadFolder,
    downloadsInGallery,
    downloadConnections,
    showFrameRate,
    checkForUpdates,
    crashReports,
    tvKeyboard,
  );
}

/// Key-value storage for settings. Reads are synchronous (the values are
/// cached at startup); writes are persisted asynchronously.
abstract interface class PreferenceStore {
  String? getString(String key);
  int? getInt(String key);
  Future<void> setString(String key, String value);
  Future<void> setInt(String key, int value);
}

/// [PreferenceStore] backed by shared_preferences.
///
/// Never throws, unlike the package: a value of another type (an older
/// version's, or a file edited by hand) reads as missing, a key outside
/// [PreferenceKeys.all] reads as missing and isn't saved, and a write the
/// platform refuses keeps the value for this session. Each is logged.
/// [MemoryPreferenceStore] behaves the same
/// (`test/core/preference_store_contract_test.dart`).
class SharedPreferencesStore implements PreferenceStore {
  SharedPreferencesStore._(this._prefs);

  final SharedPreferencesWithCache _prefs;

  /// The saved settings, or, when they can't be read (a damaged settings
  /// file), a [MemoryPreferenceStore]: the app starts with the defaults
  /// instead of failing on every launch.
  static Future<PreferenceStore> open() async {
    try {
      return await create();
    } on Object catch (e) {
      logEvent('settings', "can't read the saved settings: $e", urgent: true);
      return MemoryPreferenceStore();
    }
  }

  static Future<SharedPreferencesStore> create() async =>
      SharedPreferencesStore._(
        await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(
            allowList: PreferenceKeys.all,
          ),
        ),
      );

  @override
  String? getString(String key) => _read<String>(key);

  @override
  int? getInt(String key) => _read<int>(key);

  T? _read<T extends Object>(String key) {
    if (!PreferenceKeys.all.contains(key)) {
      logEvent('settings', 'read of an unknown key: $key');
      return null;
    }
    final Object? value;
    try {
      value = _prefs.get(key);
    } on Object catch (e) {
      logEvent('settings', "can't read $key: $e");
      return null;
    }
    if (value == null || value is T) return value as T?;
    logEvent('settings', '$key is a ${value.runtimeType}, not a $T: ignored');
    return null;
  }

  @override
  Future<void> setString(String key, String value) =>
      _write(key, () => _prefs.setString(key, value));

  @override
  Future<void> setInt(String key, int value) =>
      _write(key, () => _prefs.setInt(key, value));

  Future<void> _write(String key, Future<void> Function() write) async {
    if (!PreferenceKeys.all.contains(key)) {
      logEvent('settings', 'write of an unknown key: $key');
      return;
    }
    try {
      // The cache takes the value first, so it holds for this session.
      await write();
    } on Object catch (e) {
      logEvent('settings', "can't save $key: $e", urgent: true);
    }
  }
}

/// In-memory [PreferenceStore] for tests, and for a session whose saved
/// settings couldn't be read. Behaves like [SharedPreferencesStore]: keys
/// outside [PreferenceKeys.all] are neither read nor kept.
class MemoryPreferenceStore implements PreferenceStore {
  MemoryPreferenceStore([Map<String, Object>? values])
    : values = {
        for (final MapEntry(:key, :value) in (values ?? const {}).entries)
          if (PreferenceKeys.all.contains(key)) key: value,
      };

  final Map<String, Object> values;

  @override
  String? getString(String key) => switch (values[key]) {
    final String s => s,
    _ => null,
  };

  @override
  int? getInt(String key) => switch (values[key]) {
    final int i => i,
    _ => null,
  };

  @override
  Future<void> setString(String key, String value) async {
    if (PreferenceKeys.all.contains(key)) values[key] = value;
  }

  @override
  Future<void> setInt(String key, int value) async {
    if (PreferenceKeys.all.contains(key)) values[key] = value;
  }
}

abstract final class PreferenceKeys {
  static const language = 'language';
  static const theme = 'theme';
  static const defaultQuality = 'defaultQuality';
  static const defaultSubtitle = 'defaultSubtitle';
  static const subtitleSize = 'subtitleSize';
  static const subtitleBackground = 'subtitleBackground';
  static const subtitlePosition = 'subtitlePosition';

  /// Seconds ([SkipStep]).
  static const skipStep = 'skipStep';

  /// 1 skips intros by themselves ([AppSettings.skipIntros]).
  static const skipIntros = 'skipIntros';
  static const screenRotation = 'screenRotation';

  /// The player's own volume on desktop, 0–100 (PLAYER.md §9.2). Phones
  /// use the system volume.
  static const playerVolume = 'playerVolume';

  /// Recent searches, a JSON list of strings, newest first.
  static const searchHistory = 'searchHistory';

  /// Desktop: where downloads go (an absolute path).
  static const downloadFolder = 'downloadFolder';

  /// Android phones and tablets: `show` or `hide` ([DownloadsInGallery]).
  static const downloadsInGallery = 'downloadsInGallery';

  /// `light`, `standard` or `fast` ([DownloadConnections]).
  static const downloadConnections = 'downloadConnections';

  /// Desktop: the window's size, position and maximised state, JSON
  /// (`WindowPlacement`, docs/DESKTOP.md §5.6).
  static const window = 'window';

  /// 1 shows the frame rate over every page ([AppSettings.showFrameRate]).
  static const showFrameRate = 'showFrameRate';

  /// Android phones and tablets: `due` while Downloads suggests allowing
  /// background activity, `dismissed` once the user said no
  /// (docs/DOWNLOADS.md §13.44).
  static const backgroundHint = 'backgroundHint';

  /// The tab bar's liquid glass (`liquidGlassProvider`, DESIGN.md §5):
  /// `on`, `off` (Settings) or `slow` (it made frames late here). Missing
  /// is off: the bar is solid until the user turns the glass on.
  static const liquidGlass = 'liquidGlass';

  /// 0 turns the check for a new version off
  /// ([AppSettings.checkForUpdates]).
  static const checkForUpdates = 'checkForUpdates';

  /// 0 turns the crash reports off ([AppSettings.crashReports]).
  static const crashReports = 'crashReports';

  /// TV: `cinemakom` or `system` ([TvKeyboardChoice]).
  static const tvKeyboard = 'tvKeyboard';

  /// The latest release the website named (`3.1.0`), when it was asked
  /// (milliseconds since 1970), and the one whose notice was closed
  /// (`appUpdateProvider`).
  static const latestVersion = 'latestVersion';
  static const versionCheckedAt = 'versionCheckedAt';
  static const hiddenVersion = 'hiddenVersion';

  static const all = {
    language,
    theme,
    defaultQuality,
    defaultSubtitle,
    subtitleSize,
    subtitleBackground,
    subtitlePosition,
    skipStep,
    skipIntros,
    screenRotation,
    playerVolume,
    searchHistory,
    downloadFolder,
    downloadsInGallery,
    downloadConnections,
    window,
    showFrameRate,
    liquidGlass,
    backgroundHint,
    checkForUpdates,
    crashReports,
    latestVersion,
    versionCheckedAt,
    hiddenVersion,
    tvKeyboard,
  };
}

/// Reads [AppSettings] from [store]. Unknown or missing values fall back to
/// the defaults, so a bad stored value never breaks startup.
AppSettings readSettings(PreferenceStore store) {
  const defaults = AppSettings();
  final subtitle = store.getString(PreferenceKeys.defaultSubtitle);
  return AppSettings(
    language: AppLanguage.fromCode(store.getString(PreferenceKeys.language)),
    theme:
        AppThemeProfile.fromCode(store.getString(PreferenceKeys.theme)) ??
        defaults.theme,
    defaultQuality:
        PreferredQuality.fromHeight(
          store.getInt(PreferenceKeys.defaultQuality),
        ) ??
        defaults.defaultQuality,
    defaultSubtitle:
        SubtitlePreference.values.asNameMap()[subtitle] ??
        defaults.defaultSubtitle,
    subtitleSize:
        SubtitleSize.values.asNameMap()[store.getString(
          PreferenceKeys.subtitleSize,
        )] ??
        defaults.subtitleSize,
    subtitleBackground:
        SubtitleBackground.values.asNameMap()[store.getString(
          PreferenceKeys.subtitleBackground,
        )] ??
        defaults.subtitleBackground,
    subtitlePosition:
        SubtitlePosition.values.asNameMap()[store.getString(
          PreferenceKeys.subtitlePosition,
        )] ??
        defaults.subtitlePosition,
    skipStep:
        SkipStep.fromSeconds(store.getInt(PreferenceKeys.skipStep)) ??
        defaults.skipStep,
    skipIntros: store.getInt(PreferenceKeys.skipIntros) == 1,
    screenRotation:
        ScreenRotation.values.asNameMap()[store.getString(
          PreferenceKeys.screenRotation,
        )] ??
        defaults.screenRotation,
    downloadFolder: switch (store.getString(PreferenceKeys.downloadFolder)) {
      final f? when f.trim().isNotEmpty => f,
      _ => null,
    },
    downloadsInGallery:
        DownloadsInGallery.values.asNameMap()[store.getString(
          PreferenceKeys.downloadsInGallery,
        )] ??
        defaults.downloadsInGallery,
    downloadConnections:
        DownloadConnections.values.asNameMap()[store.getString(
          PreferenceKeys.downloadConnections,
        )] ??
        defaults.downloadConnections,
    showFrameRate: store.getInt(PreferenceKeys.showFrameRate) == 1,
    checkForUpdates: store.getInt(PreferenceKeys.checkForUpdates) != 0,
    crashReports: store.getInt(PreferenceKeys.crashReports) != 0,
    tvKeyboard:
        TvKeyboardChoice.values.asNameMap()[store.getString(
          PreferenceKeys.tvKeyboard,
        )] ??
        defaults.tvKeyboard,
  );
}

/// The settings store, opened once at startup ([appStartupProvider] waits
/// for it). Tests override it with a [MemoryPreferenceStore].
final preferenceStoreProvider = FutureProvider<PreferenceStore>((ref) {
  StartRecord.instance.step(StartStep.settings);
  return SharedPreferencesStore.open();
});

/// Everything the app needs before it can show its first real screen.
/// While it loads, the app shows the splash screen.
final appStartupProvider = FutureProvider<void>((ref) async {
  await ref.watch(preferenceStoreProvider.future);
});

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends Notifier<AppSettings> {
  PreferenceStore get _store => ref.read(preferenceStoreProvider).requireValue;

  @override
  AppSettings build() {
    final settings = readSettings(
      ref.watch(preferenceStoreProvider).requireValue,
    );
    // Android has its own copy of these two, for before Flutter: a restored
    // backup brings the settings without it.
    CrashReports.instance
      ..turn(on: settings.crashReports)
      ..language(settings.effectiveLanguage.code);
    return settings;
  }

  Future<void> setLanguage(AppLanguage language) async {
    state = state.copyWith(language: language);
    CrashReports.instance.language(language.code);
    await _store.setString(PreferenceKeys.language, language.code);
  }

  Future<void> setTheme(AppThemeProfile theme) async {
    state = state.copyWith(theme: theme);
    await _store.setString(PreferenceKeys.theme, theme.code);
  }

  Future<void> setShowFrameRate(bool show) async {
    state = state.copyWith(showFrameRate: show);
    await _store.setInt(PreferenceKeys.showFrameRate, show ? 1 : 0);
  }

  Future<void> setCheckForUpdates(bool check) async {
    state = state.copyWith(checkForUpdates: check);
    await _store.setInt(PreferenceKeys.checkForUpdates, check ? 1 : 0);
  }

  Future<void> setCrashReports(bool on) async {
    state = state.copyWith(crashReports: on);
    CrashReports.instance.turn(on: on);
    await _store.setInt(PreferenceKeys.crashReports, on ? 1 : 0);
  }

  Future<void> setTvKeyboard(TvKeyboardChoice keyboard) async {
    state = state.copyWith(tvKeyboard: keyboard);
    await _store.setString(PreferenceKeys.tvKeyboard, keyboard.name);
  }

  Future<void> setDefaultQuality(PreferredQuality quality) async {
    state = state.copyWith(defaultQuality: quality);
    await _store.setInt(PreferenceKeys.defaultQuality, quality.height);
  }

  Future<void> setDefaultSubtitle(SubtitlePreference subtitle) async {
    state = state.copyWith(defaultSubtitle: subtitle);
    await _store.setString(PreferenceKeys.defaultSubtitle, subtitle.name);
  }

  Future<void> setSubtitleSize(SubtitleSize size) async {
    state = state.copyWith(subtitleSize: size);
    await _store.setString(PreferenceKeys.subtitleSize, size.name);
  }

  Future<void> setSubtitleBackground(SubtitleBackground background) async {
    state = state.copyWith(subtitleBackground: background);
    await _store.setString(PreferenceKeys.subtitleBackground, background.name);
  }

  Future<void> setSubtitlePosition(SubtitlePosition position) async {
    state = state.copyWith(subtitlePosition: position);
    await _store.setString(PreferenceKeys.subtitlePosition, position.name);
  }

  Future<void> setSkipStep(SkipStep skip) async {
    state = state.copyWith(skipStep: skip);
    await _store.setInt(PreferenceKeys.skipStep, skip.seconds);
  }

  Future<void> setSkipIntros(bool skip) async {
    state = state.copyWith(skipIntros: skip);
    await _store.setInt(PreferenceKeys.skipIntros, skip ? 1 : 0);
  }

  Future<void> setScreenRotation(ScreenRotation rotation) async {
    state = state.copyWith(screenRotation: rotation);
    await _store.setString(PreferenceKeys.screenRotation, rotation.name);
  }

  /// New downloads go to [folder]; the ones already saved stay where they
  /// are.
  Future<void> setDownloadFolder(String folder) async {
    state = state.copyWith(downloadFolder: folder);
    await _store.setString(PreferenceKeys.downloadFolder, folder);
  }

  /// The downloads repository hides or shows the folder when this changes.
  Future<void> setDownloadsInGallery(DownloadsInGallery value) async {
    state = state.copyWith(downloadsInGallery: value);
    await _store.setString(PreferenceKeys.downloadsInGallery, value.name);
  }

  /// Read when a download starts, so it never touches one already there.
  Future<void> setDownloadConnections(DownloadConnections value) async {
    state = state.copyWith(downloadConnections: value);
    await _store.setString(PreferenceKeys.downloadConnections, value.name);
  }
}
