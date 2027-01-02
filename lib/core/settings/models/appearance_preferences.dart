import 'dart:convert';
import 'custom_theme_style.dart';

import 'mdblist_preferences.dart';
import 'tmdb_preferences.dart';

/// 主题模式（持久化用 `dark|light|system`）。
enum AppThemeMode {
  dark('深色'),
  light('浅色'),
  system('跟随系统');

  const AppThemeMode(this.label);

  final String label;

  static AppThemeMode? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final mode in AppThemeMode.values) {
      if (mode.name == raw) return mode;
    }
    return null;
  }
}

/// Horizontal alignment for the floating bottom navigation capsule.
enum NavBarAlignment {
  left('靠左'),
  center('居中'),
  right('靠右');

  const NavBarAlignment(this.label);
  final String label;

  static NavBarAlignment? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

/// VeneraX-inspired 3-tier frosted glass mode (lives in core without UI imports).
enum GlassEffectMode {
  clear('高透'),
  semi('半透'),
  off('关闭');

  const GlassEffectMode(this.label);
  final String label;

  static GlassEffectMode? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

/// 外观偏好：样式、主题、壁纸与 TMDB。
///
/// 持久化于应用数据目录的 `appearance_preferences.json`。
/// 旧版布局与侧栏字段读取时忽略，浏览模式只由 horizontalGallery 决定。
/// `themeMode` 缺省跟随系统，兼容 version 1，写入一律为 version 2。
///
/// 壁纸只存**文件名**（形如 `current.jpg`）：图片本体由 `WallpaperStore`
/// 复制到 `wallpaper/` 子目录，因此用户移动 / 删除原图不会让壁纸失效；
/// 「恢复默认」只删副本，**不触碰用户原图**。
///
/// 读取规则：版本 / 顶层结构 / 字段类型非法时抛出 [FormatException]（调用方保留原文件）。
class AppearancePreferences {
  static const int formatVersion = 2;

  /// Default, minimum, and maximum vertical scroll speed multipliers.
  static const double defaultScrollSpeed = 1.5;
  static const double minScrollSpeed = 0.5;
  static const double maxScrollSpeed = 2.5;

  static double normalizeScrollSpeed(double value) {
    if (!value.isFinite) return defaultScrollSpeed;
    final clamped = value.clamp(minScrollSpeed, maxScrollSpeed);
    return (clamped * 10).round() / 10.0;
  }

  /// 可读取的历史版本：1 没有主题字段。
  static const Set<int> readableVersions = {1, 2};

  /// 文件名允许的字符集：不含路径分隔符，配合 `WallpaperStore` 的目录约束。
  static final RegExp fileNamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

  /// 当前壁纸副本的文件名（相对 `wallpaper/` 目录）；null 表示使用默认背景。
  final String? wallpaperFileName;

  /// 主题模式；未选择时跟随系统。
  final AppThemeMode themeMode;

  final bool horizontalGallery;
  /// Null tracks the available grid width across rotation and window resizes.
  final int? coverColumns;
  final double scrollSpeed;
  final bool embyContinueExpanded;
  final MdblistPreferences mdblist;
  final TmdbPreferences tmdb;
  final AppThemeSelection themeSelection;
  final CustomThemeStyle? customTheme;
  final NavBarAlignment navBarAlignment;
  final GlassEffectMode glassEffectMode;

  /// Damaged inline theme data is retained through unrelated preference edits.
  /// Only an explicit theme save/reset replaces it; reading never rewrites files.
  final Map<String, dynamic>? damagedThemeFields;
  final String? themeWarning;

  const AppearancePreferences({
    this.wallpaperFileName,
    this.themeMode = AppThemeMode.system,
    this.horizontalGallery = false,
    this.coverColumns,
    this.scrollSpeed = defaultScrollSpeed,
    this.embyContinueExpanded = false,
    this.tmdb = const TmdbPreferences(),
    this.mdblist = const MdblistPreferences(),
    this.themeSelection = AppThemeSelection.defaultTheme,
    this.customTheme,
    this.navBarAlignment = NavBarAlignment.center,
    this.glassEffectMode = GlassEffectMode.semi,
    this.damagedThemeFields,
    this.themeWarning,
  });

  /// 未设置壁纸（默认外观）。
  static const AppearancePreferences none = AppearancePreferences();

  bool get hasWallpaper =>
      wallpaperFileName != null && wallpaperFileName!.isNotEmpty;

  AppearancePreferences withWallpaper(String? fileName) =>
      AppearancePreferences(
        wallpaperFileName: fileName,
        tmdb: tmdb,
        mdblist: mdblist,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withThemeMode(AppThemeMode mode) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: mode,
        tmdb: tmdb,
        mdblist: mdblist,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withHorizontalGallery(bool value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: value,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        tmdb: tmdb,
        mdblist: mdblist,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withCoverColumns(int? value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: value,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        tmdb: tmdb,
        mdblist: mdblist,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withScrollSpeed(double value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: normalizeScrollSpeed(value),
        embyContinueExpanded: embyContinueExpanded,
        tmdb: tmdb,
        mdblist: mdblist,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withEmbyContinueExpanded(bool value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: value,
        tmdb: tmdb,
        mdblist: mdblist,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withTmdb(TmdbPreferences value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        tmdb: value,
        mdblist: mdblist,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );
  AppearancePreferences withMdblist(MdblistPreferences value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        tmdb: tmdb,
        mdblist: value,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withNavBarAlignment(NavBarAlignment value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        tmdb: tmdb,
        mdblist: mdblist,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: value,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  AppearancePreferences withGlassEffectMode(GlassEffectMode value) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        tmdb: tmdb,
        mdblist: mdblist,
        themeSelection: themeSelection,
        customTheme: customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: value,
        damagedThemeFields: damagedThemeFields,
        themeWarning: themeWarning,
      );

  /// Called explicitly by the theme editor; preserves every unrelated field.
  AppearancePreferences withThemeStyle(
    AppThemeSelection selection,
    CustomThemeStyle? style,
  ) => AppearancePreferences(
    wallpaperFileName: wallpaperFileName,
    themeMode: themeMode,
    horizontalGallery: horizontalGallery,
    coverColumns: coverColumns,
    scrollSpeed: scrollSpeed,
    embyContinueExpanded: embyContinueExpanded,
    tmdb: tmdb,
    mdblist: mdblist,
    themeSelection: selection,
    customTheme: style,
    navBarAlignment: navBarAlignment,
    glassEffectMode: glassEffectMode,
  );

  /// Rebase just theme fields while an unrelated appearance save is queued.
  AppearancePreferences withThemeFrom(AppearancePreferences source) =>
      AppearancePreferences(
        wallpaperFileName: wallpaperFileName,
        themeMode: themeMode,
        horizontalGallery: horizontalGallery,
        coverColumns: coverColumns,
        scrollSpeed: scrollSpeed,
        embyContinueExpanded: embyContinueExpanded,
        tmdb: tmdb,
        mdblist: mdblist,
        themeSelection: source.themeSelection,
        customTheme: source.customTheme,
        navBarAlignment: navBarAlignment,
        glassEffectMode: glassEffectMode,
        damagedThemeFields: source.damagedThemeFields,
        themeWarning: source.themeWarning,
      );

  static AppearancePreferences fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version is! int || !readableVersions.contains(version)) {
      throw const FormatException('外观偏好格式无效');
    }
    final rawMode = json['themeMode'];
    if (rawMode != null && rawMode is! String) {
      throw const FormatException('外观偏好格式无效');
    }
    AppThemeMode themeMode;
    if (rawMode == null) {
      themeMode = AppThemeMode.system;
    } else {
      final parsed = AppThemeMode.tryParse(rawMode);
      if (parsed == null) throw const FormatException('外观偏好格式无效');
      themeMode = parsed;
    }

    final horizontalGallery = json['horizontalGallery'] == true;
    final rawColumns = json['coverColumns'];
    final coverColumns = rawColumns is int && rawColumns >= 2 && rawColumns <= 10
        ? rawColumns : null;
    final rawScrollSpeed = json['scrollSpeed'];
    if (rawScrollSpeed != null && rawScrollSpeed is! num) {
      throw const FormatException('外观偏好格式无效');
    }
    final scrollSpeed = rawScrollSpeed == null
        ? defaultScrollSpeed
        : normalizeScrollSpeed(rawScrollSpeed.toDouble());
    final rawEmbyContinueExpanded = json['embyContinueExpanded'];
    if (rawEmbyContinueExpanded != null && rawEmbyContinueExpanded is! bool) {
      throw const FormatException('外观偏好格式无效');
    }
    final embyContinueExpanded = rawEmbyContinueExpanded == true;
    final raw = json['wallpaperFileName'];
    if (raw != null && raw is! String) throw const FormatException('外观偏好格式无效');
    final name = (raw as String?)?.trim() ?? '';
    if (name.isNotEmpty && !fileNamePattern.hasMatch(name)) {
      throw const FormatException('外观偏好格式无效');
    }
    var selection = AppThemeSelection.defaultTheme;
    CustomThemeStyle? customTheme;
    String? themeWarning;
    Map<String, dynamic>? damagedThemeFields;
    try {
      if (json.containsKey('themeSelection')) {
        final parsed = AppThemeSelection.tryParse(json['themeSelection']);
        if (parsed == null) throw const FormatException('themeSelection：未知主题');
        selection = parsed;
      }
      if (json['customTheme'] != null) {
        customTheme = CustomThemeStyle.fromJson(json['customTheme']);
        if (customTheme.toCode().length > CustomThemeStyle.maxCodeLength) {
          throw const FormatException('customTheme：样式代码不能超过 32768 个字符');
        }
      }
      if (selection == AppThemeSelection.custom && customTheme == null) {
        throw const FormatException('customTheme：缺少自定义样式');
      }
    } on FormatException catch (error) {
      selection = AppThemeSelection.defaultTheme;
      customTheme = null;
      damagedThemeFields = Map.unmodifiable({
        if (json.containsKey('themeSelection'))
          'themeSelection': json['themeSelection'],
        if (json.containsKey('customTheme')) 'customTheme': json['customTheme'],
      });
      themeWarning = '主题配置损坏，已使用默认主题。${error.message}。原始代码已保留，可编辑后重新保存或恢复默认。';
    }
    final rawNavAlign = json['navBarAlignment'];
    NavBarAlignment navBarAlignment = NavBarAlignment.center;
    if (rawNavAlign != null) {
      final parsed = NavBarAlignment.tryParse(rawNavAlign);
      if (parsed == null) throw const FormatException('外观偏好格式无效');
      navBarAlignment = parsed;
    }
    final rawGlassMode = json['glassEffectMode'];
    GlassEffectMode glassEffectMode = GlassEffectMode.semi;
    if (rawGlassMode != null) {
      final parsed = GlassEffectMode.tryParse(rawGlassMode);
      if (parsed == null) throw const FormatException('外观偏好格式无效');
      glassEffectMode = parsed;
    }
    return AppearancePreferences(
      wallpaperFileName: name.isEmpty ? null : name,
      themeMode: themeMode,
      horizontalGallery: horizontalGallery,
      coverColumns: coverColumns,
      scrollSpeed: scrollSpeed,
      embyContinueExpanded: embyContinueExpanded,
      tmdb: TmdbPreferences.fromJson(json['tmdb']),
      mdblist: MdblistPreferences.fromJson(json['mdblist']),
      themeSelection: selection,
      customTheme: customTheme,
      navBarAlignment: navBarAlignment,
      glassEffectMode: glassEffectMode,
      damagedThemeFields: damagedThemeFields,
      themeWarning: themeWarning,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': formatVersion,
    'wallpaperFileName': wallpaperFileName,
    'themeMode': themeMode.name,
    if (horizontalGallery) 'horizontalGallery': true,
    if (coverColumns != null) 'coverColumns': coverColumns,
    if (scrollSpeed != defaultScrollSpeed) 'scrollSpeed': scrollSpeed,
    if (embyContinueExpanded) 'embyContinueExpanded': true,
    if (navBarAlignment != NavBarAlignment.center)
      'navBarAlignment': navBarAlignment.name,
    if (glassEffectMode != GlassEffectMode.semi)
      'glassEffectMode': glassEffectMode.name,
    if (damagedThemeFields != null)
      ...damagedThemeFields!
    else ...{
      if (themeSelection != AppThemeSelection.defaultTheme)
        'themeSelection': themeSelection.name,
      if (customTheme != null) 'customTheme': customTheme!.toJson(),
    },
    if (tmdb != const TmdbPreferences()) 'tmdb': tmdb.toJson(),
    if (mdblist != const MdblistPreferences()) 'mdblist': mdblist.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is AppearancePreferences &&
      other.wallpaperFileName == wallpaperFileName &&
      other.themeMode == themeMode &&
      other.horizontalGallery == horizontalGallery &&
      other.coverColumns == coverColumns &&
      other.scrollSpeed == scrollSpeed &&
      other.embyContinueExpanded == embyContinueExpanded &&
      other.themeSelection == themeSelection &&
      other.customTheme == customTheme &&
      other.navBarAlignment == navBarAlignment &&
      other.glassEffectMode == glassEffectMode &&
      _damageCode(other.damagedThemeFields) ==
          _damageCode(damagedThemeFields) &&
      other.tmdb == tmdb &&
      other.mdblist == mdblist;

  @override
  int get hashCode => Object.hash(
    wallpaperFileName,
    themeMode,
    horizontalGallery,
    coverColumns,
    scrollSpeed,
    embyContinueExpanded,
    themeSelection,
    customTheme,
    navBarAlignment,
    glassEffectMode,
    _damageCode(damagedThemeFields),
    tmdb,
    mdblist,
  );

  @override
  String toString() =>
      'AppearancePreferences(wallpaperFileName: $wallpaperFileName, '
      'themeMode: ${themeMode.name}, horizontalGallery: $horizontalGallery, scrollSpeed: $scrollSpeed, embyContinueExpanded: $embyContinueExpanded, navBarAlignment: ${navBarAlignment.name}, glassEffectMode: ${glassEffectMode.name})';
}

String _damageCode(Object? value) =>
    jsonEncode(value, toEncodable: (raw) => raw.toString());
