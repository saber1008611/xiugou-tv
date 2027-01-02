import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/api/models/vod_models.dart';
import 'package:xiugou_tv/core/settings/models/appearance_preferences.dart';
import 'package:xiugou_tv/ui/desktop/catalog/vod_grid_view.dart';
import 'package:xiugou_tv/ui/desktop/catalog/cover_grid.dart';
import 'package:xiugou_tv/ui/desktop/widgets/category_dock.dart';
import 'package:xiugou_tv/ui/desktop/widgets/desktop_config_source_menu.dart';
import 'package:xiugou_tv/core/config/models/config_source_summary.dart';
import 'package:xiugou_tv/ui/desktop/home/netflix_home_view.dart';
import 'package:xiugou_tv/ui/desktop/window/desktop_window_manager.dart';

void main() {
  testWidgets('a real cover distinguishes tap, hold and vertical drag', (
    tester,
  ) async {
    int taps = 0, holds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NetflixHomeView(
            activeItems: List.generate(
              90,
              (i) => VodItem(id: '$i', name: 'Film $i', pic: ''),
            ),
            billboardItems: const [],
            categories: const [],
            categoryItemsMap: const {},
            onItemTap: (_) => taps++,
            onItemSearch: (_) => holds++,
            onCategoryTap: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final target = find.text('Film 0').first;
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(taps, 1);
    final hold = await tester.startGesture(tester.getCenter(target));
    await tester.pump(const Duration(milliseconds: 1499));
    expect(holds, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(holds, 1);
    await hold.up();
    await tester.drag(target, const Offset(0, -140));
    await tester.pumpAndSettle();
    expect((taps, holds), (1, 1));
  });

  testWidgets('scroll reuses mounted grid cells and resize updates geometry', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var builds = 0;
    final items = List.generate(
      120,
      (i) => VodItem(id: '$i', name: 'Film $i', pic: ''),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NetflixHomeView(
            scrollController: scroll,
            activeItems: items,
            billboardItems: const [],
            categories: const [],
            categoryItemsMap: const {},
            onItemTap: (_) {},
            onCategoryTap: (_) {},
            gridImageProviderFor: (item) {
              if (item.id == '0') builds++;
              return null;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final initial = builds;
    expect(initial, greaterThan(0));
    for (var i = 1; i <= 12; i++) {
      scroll.jumpTo(i * 2.0);
      await tester.pump();
    }
    expect(builds, initial);
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    expect(builds, greaterThan(initial));
  });

  test('cover counts follow width and persist independently of the mode', () {
    const android = TargetPlatform.android;
    const win = TargetPlatform.windows;
    expect(CoverGridScope.count(360, android, null), 3);
    expect(CoverGridScope.count(390, android, null), 3);
    expect(CoverGridScope.count(1280, android, null), 7);
    expect(CoverGridScope.count(1920, win, null), 10);
    expect(CoverGridScope.count(390, android, 10), 7);
    expect(CoverGridScope.count(1920, win, 1), 2);
    final prefs = AppearancePreferences.none
        .withCoverColumns(6)
        .withHorizontalGallery(true)
        .withThemeMode(AppThemeMode.dark)
        .withThemeFrom(AppearancePreferences.none);
    expect(prefs.coverColumns, 6);
    expect(AppearancePreferences.fromJson(prefs.toJson()), prefs);
    expect(
      prefs.withCoverColumns(null).toJson(),
      isNot(contains('coverColumns')),
    );
    expect(
      AppearancePreferences.fromJson({
        ...prefs.toJson(),
        'coverColumns': 55,
      }).coverColumns,
      isNull,
    );
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets(
      'More slider updates actual grid and returns to auto on $platform',
      (tester) async {
        final phone = platform == TargetPlatform.android;
        final max = phone ? 7 : 10;
        await tester.binding.setSurfaceSize(Size(phone ? 360 : 900, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        int? columns;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, update) => CoverGridScope(
              columns: columns,
              onChanged: (v) => update(() => columns = v),
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                home: Scaffold(
                  body: Column(
                    children: [
                      DesktopConfigSourceMenu(
                        summary: const ConfigSourceSummary(
                          displayName: '测试',
                          canSwitch: false,
                        ),
                        entries: const [],
                        busy: false,
                        playbackActive: false,
                        displayMode: SourceMenuDisplayMode.overflowMoreButton,
                        onSelect:
                            (
                              _, {
                              required navigateDepot,
                              required tryBeginCommit,
                              required cancelToken,
                            }) => throw UnimplementedError(),
                        onManage: () {},
                        onToggleGallery: () {},
                      ),
                      Expanded(
                        child: VodGridView(
                          items: List.generate(
                            30,
                            (i) => VodItem(
                              id: '$i',
                              name: '电影系列第 $i 部',
                              pic: '',
                              score: '8.9',
                              remarks: '连载中',
                              year: '2026',
                            ),
                          ),
                          onItemTap: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        int count() =>
            (tester.widget<GridView>(find.byType(GridView)).gridDelegate
                    as SliverGridDelegateWithFixedCrossAxisCount)
                .crossAxisCount;
        expect(count(), phone ? 3 : 6);
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        expect(find.text('封面数量'), findsOneWidget);
        final slider = find.byType(Slider);
        expect(tester.widget<Slider>(slider).max, max.toDouble());
        await tester.drag(slider, const Offset(270, 0));
        await tester.pumpAndSettle();
        expect(columns, max);
        expect(count(), max);
        await tester.drag(slider, const Offset(-270, 0));
        await tester.pumpAndSettle();
        expect(count(), 2);
        await tester.tap(find.text('自动'));
        await tester.pumpAndSettle();
        expect(columns, isNull);
        expect(count(), phone ? 3 : 6);
        await tester.binding.setSurfaceSize(Size(phone ? 1000 : 1700, 780));
        await tester.pumpAndSettle();
        expect(count(), max);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'rail title opens landscape grid, sticky selection, swipe and restore rails',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final cats = List.generate(
        8,
        (i) => VodCategory(id: '$i', name: '分类名称$i'),
      );
      final rows = {
        for (final c in cats)
          c.id: List.generate(
            75,
            (i) => VodItem(
              id: '${c.id}-$i',
              name: '作品${c.id}-$i',
              pic: '',
              score: '8.9',
              remarks: '更新中',
            ),
          ),
      };
      String? selected;
      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(height: 50, child: CategoryDock.bar()),
                Expanded(
                  child: StatefulBuilder(
                    builder: (_, update) => NetflixHomeView(
                      horizontalGallery: true,
                      scrollController: controller,
                      categories: cats,
                      categoryItemsMap: rows,
                      activeCategoryId: selected ?? '0',
                      onCategoryTap: (cat) => update(() => selected = cat.id),
                      onBackToGallery: selected == null
                          ? null
                          : () => update(() => selected = null),
                      onSelectInPageCategory: (cat) =>
                          update(() => selected = cat!.id),
                      onItemTap: (item) => opened = item.id,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('分类名称6'),
        170,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final offset = controller.offset;
      await tester.tap(find.text('分类名称6'));
      await tester.pumpAndSettle();
      expect(selected, '6');
      expect(find.byType(SliverGrid), findsOneWidget);
      expect(find.byType(CategoryDock), findsOneWidget);
      final card = find.byKey(const ValueKey('gallery-poster-card')).first;
      final size = tester.getSize(card);
      expect(size.aspectRatio, closeTo(16 / 9, .01));
      await tester.tap(card);
      expect(opened, '6-0');
      controller.jumpTo(580);
      await tester.pumpAndSettle();
      expect(find.text('分类名称6').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.text('分类名称6')).dy, lessThan(50));
      await tester.dragFrom(const Offset(190, 420), const Offset(-160, 0));
      await tester.pumpAndSettle();
      expect(selected, '7');
      await tester.tap(find.byTooltip('返回横向画廊'));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(find.byType(CategoryDock), findsNothing);
      expect(controller.offset, closeTo(offset, 1));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'display dimensions select orientation, unknown or square keeps flexibility',
    () {
      expect(videoOrientations(1080, 1920), [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      expect(videoOrientations(1920, 1080), [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      expect(videoOrientations(0, 1080), DeviceOrientation.values);
      expect(videoOrientations(500, 500), DeviceOrientation.values);
    },
  );
  test('gallery is opt-in and survives appearance edits and serialization', () {
    const prefs = AppearancePreferences.none;
    expect(prefs.horizontalGallery, isFalse);
    final gallery = prefs
        .withHorizontalGallery(true)
        .withThemeMode(AppThemeMode.dark);
    expect(AppearancePreferences.fromJson(gallery.toJson()), gallery);
    expect(gallery.horizontalGallery, isTrue);
    expect(gallery.withHorizontalGallery(false).horizontalGallery, isFalse);
  });
  testWidgets(
    'switching grid and rails loads a category beyond the preloaded set once',
    (tester) async {
      final mode = ValueNotifier(false);
      addTearDown(mode.dispose);
      final categories = List.generate(
        8,
        (i) => VodCategory(id: '$i', name: '分类 $i'),
      );
      final requests = <String>[];
      final rows = {
        for (final c in categories.take(5))
          c.id: [VodItem(id: c.id, name: '作品 ${c.id}', pic: '')],
      };
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: mode,
              builder: (_, gallery, _) => NetflixHomeView(
                scrollController: controller,
                horizontalGallery: gallery,
                categories: categories.take(5).toList(),
                quickCategories: categories,
                categoryItemsMap: rows,
                onCategoryTap: (_) {},
                onItemTap: (_) {},
                onLoadMoreCategory: (c) => requests.add(c.id),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(VodGridView), findsOneWidget);
      mode.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(VodGridView), findsNothing);
      await tester.scrollUntilVisible(
        find.text('分类 5'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(requests.where((id) => id == '5'), hasLength(1));
      mode.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(VodGridView), findsOneWidget);
      expect(controller.offset, 0);
      expect(tester.takeException(), isNull);
    },
  );
  for (final size in [
    const Size(1180, 720),
    const Size(390, 780),
    const Size(700, 320),
  ]) {
    testWidgets('gallery selection, pagination and details at $size', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const cats = [
        VodCategory(id: '1', name: '电影'),
        VodCategory(id: '2', name: '电视剧'),
      ];
      final cat = cats.first;
      String? opened;
      final requested = <String>[];
      final rows = {
        for (final c in cats)
          c.id: List.generate(
            12,
            (n) => VodItem(
              id: '${c.id}:$n',
              name: '作品${c.id}-$n',
              pic: '',
              year: '2025',
            ),
          ),
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => NetflixHomeView(
                horizontalGallery: true,
                categories: [cats.first],
                quickCategories: cats,
                activeCategoryId: cat.id,
                categoryItemsMap: rows,
                onItemTap: (item) => opened = item.id,
                onCategoryTap: (_) {},
                categoryHasMore: const {'1': true},
                onLoadMoreCategory: (c) => requested.add(c.id),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(VodGridView), findsNothing);
      expect(find.byKey(const ValueKey('hero-billboard')), findsOneWidget);
      expect(find.byType(PageView), findsNothing);
      final firstRail = find.byKey(const PageStorageKey<Key?>(ValueKey('1')));
      await tester.scrollUntilVisible(
        find.text('电影'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(firstRail, findsOneWidget);
      await tester.fling(firstRail, const Offset(-3500, 0), 5600);
      await tester.pumpAndSettle();
      expect(requested, contains('1'));
      await tester.scrollUntilVisible(
        find.text('电视剧'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('作品2-0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('作品2-0'));
      expect(opened, '2:0');
      expect(tester.takeException(), isNull);
    });
  }
}
