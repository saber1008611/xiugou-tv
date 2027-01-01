import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/config/models/vod_config.dart';
import 'package:xiugou_tv/core/settings/models/appearance_preferences.dart';
import 'package:xiugou_tv/core/settings/settings_repository.dart';
import 'package:xiugou_tv/core/settings/settings_storage.dart';
import 'package:xiugou_tv/core/settings/wallpaper_store.dart';
import 'package:xiugou_tv/ui/desktop/settings/settings_page.dart';
import 'package:xiugou_tv/ui/desktop/dialogs/site_selector_dialog.dart';

class _Storage implements SettingsStorage {
  Map<String, dynamic>? last;
  @override
  Future<void> saveAppearancePreferences(AppearancePreferences p) async {
    last = p.toJson();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final legacy in ['classic', 'popular', 'liquidGlass']) {
    test('ignore legacy $legacy without losing appearance fields', () {
      final saved = AppearancePreferences.fromJson({
        'version': 2,
        'profile': legacy,
        'themeMode': 'dark',
        'wallpaperFileName': 'poster.png',
        'horizontalGallery': true,
        'navBarAlignment': 'right',
        'glassEffectMode': 'clear',
        if (legacy == 'liquidGlass') 'themeSelection': legacy,
      });
      expect(saved.horizontalGallery, isTrue);
      expect(saved.themeWarning, isNull);
      final json = saved.withHorizontalGallery(false).toJson();
      expect(json.containsKey('profile'), isFalse);
      final prefs = AppearancePreferences.fromJson(json);
      expect(prefs.horizontalGallery, isFalse);
      expect(prefs.wallpaperFileName, 'poster.png');
      expect(prefs.themeMode, AppThemeMode.dark);
      expect(prefs.navBarAlignment, NavBarAlignment.right);
      expect(prefs.glassEffectMode, GlassEffectMode.clear);
    });
  }
  for (final width in [360.0, 1152.0]) {
    testWidgets('switch appearance modes without a restart at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final storage = _Storage();
      final settings = SettingsRepository(storage: storage);
      final wallpaper = WallpaperStore();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppearancePanel(
              settingsRepository: settings,
              wallpaperStore: wallpaper,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final title in ['经典版', '流行版', '液态玻璃', '布局风格', '重启后生效']) {
        expect(find.text(title), findsNothing);
      }
      for (final (title, gallery) in [
        ('横向画廊', true),
        ('封面模式', false),
        ('横向画廊', true),
      ]) {
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(settings.appearancePreferences.horizontalGallery, gallery);
        expect(
          AppearancePreferences.fromJson(storage.last!).horizontalGallery,
          gallery,
        );
        expect(tester.takeException(), isNull);
      }
      final transparency = find.descendant(
        of: find.byKey(const ValueKey('appearance-glass-mode')),
        matching: find.byType(Slider),
      );
      await tester.drag(transparency, const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(
        settings.appearancePreferences.glassEffectMode,
        GlassEffectMode.clear,
      );
      await tester.tap(find.text('靠左'));
      await tester.pumpAndSettle();
      expect(
        settings.appearancePreferences.navBarAlignment,
        NavBarAlignment.left,
      );
      for (final theme in AppThemeMode.values) {
        await tester.tap(find.text(theme.label).first);
        await tester.pumpAndSettle();
        expect(settings.appearancePreferences.themeMode, theme);
        expect(settings.appearancePreferences.horizontalGallery, isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      settings.dispose();
    });
  }
  testWidgets('site menu anchors at button, filters sites and selects', (
    tester,
  ) async {
    final sites = List.generate(
      30,
      (i) => Site(key: 's$i', name: '站源$i', api: ''),
    );
    Site? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                RawDialogRoute<void>(
                  pageBuilder: (_, _, _) => SiteSelectorDialog(
                    anchor: const Offset(80, 52),
                    sites: sites,
                    currentSite: sites.last,
                    onSiteSelected: (site) => selected = site,
                  ),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('curtain-anchored-site-picker'));
    expect(tester.getTopLeft(menu).dx, 80);
    expect(tester.getTopLeft(menu).dy, inInclusiveRange(52, 64));
    expect(find.text('站源29'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 's15');
    await tester.pumpAndSettle();
    await tester.tap(find.text('站源15'));
    await tester.pumpAndSettle();
    expect(selected?.key, 's15');
    expect(find.byType(SiteSelectorDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
