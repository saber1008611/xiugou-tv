import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/api/models/vod_models.dart';
import 'package:xiugou_tv/core/settings/models/appearance_preferences.dart';
import 'package:xiugou_tv/ui/desktop/catalog/vod_grid_view.dart';
import 'package:xiugou_tv/ui/desktop/home/netflix_home_view.dart';
import 'package:xiugou_tv/ui/desktop/window/desktop_window_manager.dart';

void main() {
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
