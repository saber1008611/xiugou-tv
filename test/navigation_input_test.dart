import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/api/models/vod_models.dart';
import 'package:xiugou_tv/ui/desktop/home/netflix_home_view.dart';
import 'package:xiugou_tv/ui/desktop/keyboard/mouse_side_back.dart';
import 'package:xiugou_tv/ui/desktop/widgets/category_dock.dart';

void main() {
  testWidgets('a slightly diagonal start does not swallow vertical scroll', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CoverCategorySwipe(
          selected: '0',
          onStep: (_) => fail('unexpected category change'),
          child: ListView(
            controller: scroll,
            children: const [SizedBox(height: 3000)],
          ),
        ),
      ),
    );
    final finger = await tester.startGesture(const Offset(280, 450));
    await finger.moveBy(const Offset(20, -17));
    await finger.moveBy(const Offset(3, -58));
    await finger.moveBy(const Offset(1, -90));
    await tester.pump();
    expect(scroll.offset, greaterThan(60));
    await finger.up();
    await tester.pumpAndSettle();
  });
  testWidgets(
    'Android cover swipes move by one, respect bounds and leave vertical scroll and pills alone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final categories = List.generate(
        10,
        (i) => VodCategory(id: '$i', name: '分类名称$i'),
      );
      final seen = <String>[];
      var current = categories.first;
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => NetflixHomeView(
                scrollController: scroll,
                activeCategoryId: current.id,
                quickCategories: categories,
                categories: categories.take(2).toList(),
                categoryItemsMap: const {},
                onItemTap: (_) {},
                onCategoryTap: (_) => fail('wrong callback'),
                categoryHeader: const SliverToBoxAdapter(
                  child: SizedBox(height: 2000),
                ),
                onSelectInPageCategory: (next) {
                  seen.add(next!.id);
                  update(() => current = next);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> drag(Offset delta) async {
        await tester.dragFrom(const Offset(205, 400), delta);
        await tester.pumpAndSettle();
      }

      await drag(const Offset(130, 0));
      await drag(const Offset(-22, 0));
      expect(seen, isEmpty);
      await drag(const Offset(-160, 4));
      expect(seen, ['1']);
      await drag(const Offset(138, 8));
      expect(seen, ['1', '0']);
      await tester.dragFrom(
        tester.getCenter(find.text('分类名称1')),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      expect(seen, hasLength(2));
      for (int i = 0; i < 10; i++) {
        await drag(const Offset(-150, 0));
      }
      expect(seen.last, '9');
      expect(seen, hasLength(11));
      expect(find.text('分类名称9').hitTestable(), findsOneWidget);
      expect(scroll.offset, 0);
      await drag(const Offset(13, -185));
      expect(scroll.offset, greaterThan(0));
      expect(seen, hasLength(11));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('mouse side keys invoke one back per press only on Windows', (
    tester,
  ) async {
    var calls = 0;
    Future<void> mount(TargetPlatform platform) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: MouseSideBack(
            onBack: () => calls++,
            child: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> press(int button) async {
      final g = await tester.startGesture(
        const Offset(100, 100),
        kind: PointerDeviceKind.mouse,
        buttons: button,
      );
      await g.moveBy(const Offset(3, 0));
      await g.up();
      await tester.pump();
    }

    await mount(TargetPlatform.windows);
    for (final b in [
      kPrimaryMouseButton,
      kSecondaryMouseButton,
      kMiddleMouseButton,
    ]) {
      await press(b);
    }
    expect(calls, 0);
    await press(kBackMouseButton);
    expect(calls, 1);
    await press(kForwardMouseButton);
    expect(calls, 2);
    await mount(TargetPlatform.android);
    await press(kBackMouseButton);
    expect(calls, 2);
  });
  testWidgets('cover gesture ignores mouse drags and Android back edge', (
    tester,
  ) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            systemGestureInsets: EdgeInsets.symmetric(horizontal: 24),
          ),
          child: CoverCategorySwipe(
            selected: '1',
            onStep: (_) => count++,
            child: const ColoredBox(color: Colors.white),
          ),
        ),
      ),
    );
    await tester.dragFrom(const Offset(4, 200), const Offset(200, 0));
    await tester.dragFrom(
      const Offset(100, 200),
      const Offset(200, 0),
      kind: PointerDeviceKind.mouse,
    );
    expect(count, 0);
    await tester.dragFrom(const Offset(100, 200), const Offset(200, 0));
    expect(count, 1);
  });
}
