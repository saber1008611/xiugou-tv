// Adapted from VeneraX 4.43.3 test/reader_drag_motion_test.dart (GPL-3.0).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/settings/models/appearance_preferences.dart';
import 'package:xiugou_tv/ui/desktop/catalog/cover_grid.dart';
import 'package:xiugou_tv/ui/performance/media_scroll.dart';
import 'package:xiugou_tv/ui/performance/reader_drag_motion.dart';

void main() {
  tearDown(() {
    MediaScrollConfig.speedMultiplier = MediaScrollConfig.defaultSpeed;
  });
  testWidgets('batched Android touch preserves the fling estimation window', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const MediaScrollBehavior(),
        theme: ThemeData(platform: TargetPlatform.android),
        home: const SizedBox(),
      ),
    );
    final context = tester.element(find.byType(SizedBox).last);
    final tracker = const MediaScrollBehavior().velocityTrackerBuilder(context)(
      const PointerDownEvent(),
    );
    for (int i = 0; i <= 200; i++) {
      tracker.addPosition(Duration(microseconds: 200 * i), Offset(0, -i * 0.4));
    }
    final estimate = tracker.getVelocityEstimate()!;
    expect(estimate.duration.inMilliseconds, greaterThanOrEqualTo(36));
    expect(estimate.pixelsPerSecond.dy, closeTo(-2000, 10));
  });

  testWidgets('overscroll does not consume a reverse drag at either edge', (
    tester,
  ) async {
    final scroll = MediaScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView.builder(
          controller: scroll,
          itemExtent: 60,
          itemCount: 50,
          itemBuilder: (_, i) => Text('item $i'),
        ),
      ),
    );
    const frame = Duration(milliseconds: 7);
    for (final sign in [1.0, -1.0]) {
      final edge = sign > 0 ? 0.0 : scroll.position.maxScrollExtent;
      scroll.jumpTo(edge);
      await tester.pump();
      final finger = await tester.startGesture(const Offset(200, 300));
      for (var i = 0; i < 8; i++) {
        await finger.moveBy(Offset(0, 20 * sign));
        await tester.pump(frame);
      }
      expect(scroll.offset, edge);
      for (var i = 0; i < 3; i++) {
        await finger.moveBy(Offset(0, -16 * sign));
        await tester.pump(frame);
      }
      expect((scroll.offset - edge) * sign, greaterThan(10));
      await finger.up();
      await tester.pumpAndSettle();
    }
  });

  test('a five-frame pause cannot turn steady input into a double step', () {
    final motion = ReaderDragMotion();
    var travel = 0.0;
    for (var i = 0; i < 35; i++) {
      motion.add(i == 8 ? 50 : 10);
      final step = motion.advance(144, elapsedFrames: i == 8 ? 5 : 1);
      travel += step;
      if (i >= 4) expect(step, inInclusiveRange(9.99, 12.51));
    }
    expect(travel + motion.remaining, closeTo(390, 1e-8));
    motion.reset();
    expect(motion.pending, isFalse);
  });

  test('reversing after a stall cannot surge in the old direction', () {
    for (final hz in [60.0, 90.0, 120.0, 144.0]) {
      for (final sign in [-1.0, 1.0]) {
        final motion = ReaderDragMotion();
        var input = 0.0;
        var travel = 0.0;
        for (var i = 0; i < 28; i++) {
          final delta =
              sign *
              (i < 8
                  ? 10
                  : i == 8
                  ? 50
                  : i < 23
                  ? -10
                  : 0);
          motion.add(delta);
          input += delta;
          final step = motion.advance(hz, elapsedFrames: i == 8 ? 5 : 1);
          travel += step;
          expect(travel + motion.remaining, closeTo(input, 1e-8));
          expect(step.abs(), lessThanOrEqualTo(11));
          if (i >= 14 && i < 23) expect(step * sign, closeTo(-10, 1e-8));
        }
        expect(motion.pending, isFalse);
      }
    }
  });

  test('steady long tablet drag absorbs uneven pointer batches', () {
    // 210 ms swipe at 144 Hz. Two delayed pointer batches arrived on
    // normal display ticks. The old picture moved 53, 40, 41, 49, 55.
    const batches = [
      8.54,
      47.53,
      54.32,
      40.74,
      47.53,
      47.53,
      47.53,
      47.53,
      47.53,
      47.53,
      47.53,
      47.53,
      47.53,
      47.53,
      40.74,
      54.32,
      40.74,
      27.16,
      67.90,
      47.53,
      13.58,
      74.68,
      61.11,
      33.95,
      54.32,
      6.79,
      88.26,
      47.53,
      47.53,
      47.53,
    ];
    for (final sign in [-1.0, 1.0]) {
      final motion = ReaderDragMotion();
      var total = 0.0;
      var previous = 0.0;
      for (var i = 0; i < batches.length; i++) {
        motion.add(batches[i] * sign);
        final step = motion.advance(144);
        if (i >= 6) {
          expect((step - previous).abs(), lessThan(5));
          expect(step * sign, inInclusiveRange(41, 54));
        }
        total += step;
        previous = step;
      }
      for (var i = 0; i < 3; i++) {
        final step = motion.advance(144);
        expect(step * sign, greaterThanOrEqualTo(0));
        total += step;
      }
      expect(motion.pending, isFalse);
      expect(total, closeTo(sign * batches.reduce((a, b) => a + b), 1e-8));
    }
  });

  test('no late burst if a long batch is followed by an empty tick', () {
    final motion = ReaderDragMotion();
    var sum = 0.0;
    for (var i = 0; i < 24; i++) {
      motion.add(
        i == 8
            ? 50
            : i == 9
            ? 0
            : 10,
      );
      final step = motion.advance(144, elapsedFrames: i == 8 ? 5 : 1);
      sum += step;
      if (i >= 4) expect(step, inInclusiveRange(9.99, 11.51));
    }
    expect(sum + motion.remaining, closeTo(270, 1e-8));
  });

  test(
    '144 Hz tablet trace with successive late ticks stays even up to lift',
    () {
      // Measured 185 ms reverse swipe. The last 71.63 batch slipped below
      // the old 2 * queued displacement threshold and produced a 59.35 step.
      const batches = [
        39.74,
        33.06,
        27.55,
        49.59,
        33.06,
        44.08,
        38.57,
        38.57,
        38.57,
        33.06,
        38.57,
        33.06,
        44.08,
        38.57,
        71.63,
        82.65,
        38.57,
        38.57,
        38.57,
        71.63,
        44.08,
        38.57,
        38.57,
      ];
      for (final sign in [-1, 1]) {
        final motion = ReaderDragMotion();
        var input = 0.0;
        var travel = 0.0;
        for (var i = 0; i < batches.length; i++) {
          final delta = sign * batches[i];
          motion.add(delta);
          input += delta;
          final late = i == 14 || i == 15 || i == 19;
          final step = motion.advance(144, elapsedFrames: late ? 2 : 1);
          if (i >= 5) expect(step.abs(), inInclusiveRange(34, 45));
          travel += step;
          expect(travel + motion.remaining, closeTo(input, 1e-8));
        }
      }
    },
  );

  for (final hz in [60.0, 90.0, 120.0, 144.0]) {
    test('drag distance survives batching and reversals at $hz Hz', () {
      final motion = ReaderDragMotion();
      var distance = 0.0;
      var input = 0.0;
      for (final d in [-22.5, -12.0, 0.0, 5.0, 8.0, -6.2]) {
        motion.add(d / 2);
        motion.add(d / 2);
        input += d;
        distance += motion.advance(hz);
        expect(distance + motion.remaining, closeTo(input, 1e-8));
      }
      for (var i = 0; i < 3; i++) {
        distance += motion.advance(hz);
      }
      expect(motion.pending, isFalse);
      expect(distance, closeTo(input, 1e-8));
    });
  }
  for (final period in [2, 3]) {
    test('144 Hz steady drag batched every $period frames', () {
      final motion = ReaderDragMotion();
      for (var frame = 0; frame < 50; frame++) {
        if (frame % period == 0) motion.add(12.0 * period);
        final step = motion.advance(144);
        if (frame >= 3) expect(step, closeTo(12, 1e-8));
      }
    });
  }
  testWidgets(
    'touch stops, reverses, slides on release and cancels at dispose',
    (tester) async {
      final controller = MediaScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListView.builder(
            controller: controller,
            itemExtent: 60,
            itemCount: 500,
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ),
      );
      const dt = Duration(microseconds: 6944);
      final finger = await tester.startGesture(const Offset(300, 540));
      for (var i = 0; i < 14; i++) {
        await finger.moveBy(const Offset(0, -18));
        await tester.pump(dt);
      }
      for (var i = 0; i < 7; i++) {
        await tester.pump(dt);
      }
      final stopped = controller.offset;
      expect(stopped, greaterThan(90));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.offset, stopped);
      for (var i = 0; i < 5; i++) {
        await finger.moveBy(const Offset(0, 12));
        await tester.pump(dt);
      }
      expect(controller.offset, lessThan(stopped));
      await finger.up();
      await tester.pumpAndSettle();
      await tester.fling(find.byType(ListView), const Offset(0, -280), 2200);
      await tester.pump(dt);
      final lifted = controller.offset;
      await tester.pump(const Duration(milliseconds: 35));
      expect(controller.offset, greaterThan(lifted));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  test('AppearancePreferences scrollSpeed defaults, clamps, and round-trips', () {
    const defaults = AppearancePreferences.none;
    expect(defaults.scrollSpeed, 1.5);
    expect(defaults.toJson().containsKey('scrollSpeed'), isFalse);
    expect(
      AppearancePreferences.fromJson({'version': 2}).scrollSpeed,
      1.5,
    );
    expect(AppearancePreferences.normalizeScrollSpeed(double.nan), 1.5);
    expect(AppearancePreferences.normalizeScrollSpeed(double.infinity), 1.5);
    expect(AppearancePreferences.normalizeScrollSpeed(0.1), 0.5);
    expect(AppearancePreferences.normalizeScrollSpeed(4.0), 2.5);
    expect(AppearancePreferences.normalizeScrollSpeed(1.66), 1.7);

    final updated = defaults.withScrollSpeed(2.5);
    expect(updated.scrollSpeed, 2.5);
    expect(updated == defaults, isFalse);
    expect(updated.hashCode == defaults.hashCode, isFalse);
    expect(updated.toJson()['scrollSpeed'], 2.5);
    final decoded = AppearancePreferences.fromJson(updated.toJson());
    expect(decoded.scrollSpeed, 2.5);
    expect(decoded, updated);

    final preserved = updated.withCoverColumns(4);
    expect(preserved.scrollSpeed, 2.5);
    expect(preserved.coverColumns, 4);
  });

  testWidgets('MediaScrollController drag and fling scale with speedMultiplier', (
    tester,
  ) async {
    Future<({double drag, double fling})> measure(double multiplier) async {
      MediaScrollConfig.speedMultiplier = multiplier;
      final controller = MediaScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListView.builder(
            key: ValueKey('list-$multiplier'),
            controller: controller,
            itemExtent: 60,
            itemCount: 800,
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ),
      );
      const dt = Duration(microseconds: 6944);
      final finger = await tester.startGesture(const Offset(300, 540));
      for (var i = 0; i < 14; i++) {
        await finger.moveBy(const Offset(0, -18));
        await tester.pump(dt);
      }
      for (var i = 0; i < 7; i++) {
        await tester.pump(dt);
      }
      final drag = controller.offset;
      await finger.up();
      await tester.pumpAndSettle();

      controller.jumpTo(0);
      await tester.pump();
      await tester.fling(
        find.byKey(ValueKey('list-$multiplier')),
        const Offset(0, -240),
        1800,
      );
      await tester.pumpAndSettle();
      return (drag: drag, fling: controller.offset);
    }

    final base = await measure(1.0);
    final mid = await measure(1.5);
    final fast = await measure(2.5);

    expect(mid.drag, closeTo(base.drag * 1.5, 4));
    expect(fast.drag, closeTo(base.drag * 2.5, 6));
    expect(mid.fling, greaterThan(base.fling * 1.35));
    expect(fast.fling, greaterThan(mid.fling * 1.4));
  });

  testWidgets('144 Hz alternating gap-frame drag stays smooth at 1.5x and 2.5x', (
    tester,
  ) async {
    for (final mult in [1.5, 2.5]) {
      MediaScrollConfig.speedMultiplier = mult;
      final controller = MediaScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListView.builder(
            key: ValueKey('gap-$mult'),
            controller: controller,
            itemExtent: 60,
            itemCount: 800,
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ),
      );
      const dt = Duration(microseconds: 6944);
      final finger = await tester.startGesture(const Offset(300, 540));
      final steps = <double>[];
      var lastOffset = controller.offset;
      // 14 px startup batch alternating with empty ticks: at 1.5x/2.5x,
      // pre-scaling input would exceed ReaderDragMotion's 18 px threshold and
      // clamp gap frames down to 2.5 px.
      for (var i = 0; i < 20; i++) {
        if (i.isEven) {
          await finger.moveBy(const Offset(0, -14));
        }
        await tester.pump(dt);
        steps.add(controller.offset - lastOffset);
        lastOffset = controller.offset;
      }
      await finger.up();
      await tester.pumpAndSettle();
      // Once settled (after frame 6), no gap frame should brake to <= 3 px.
      final steady = steps.sublist(6);
      expect(
        steady.every((step) => step > 3.0),
        isTrue,
        reason: 'multiplier $mult produced stalled gap frame: $steady',
      );
    }
  });

  testWidgets(
    'desktop mediaScrollController scales wheel and drag offsets',
    (tester) async {
      final controller = mediaScrollController();
      expect(controller, isA<MediaScrollController>());
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListView.builder(
            controller: controller,
            itemExtent: 60,
            itemCount: 200,
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ),
      );

      MediaScrollConfig.speedMultiplier = 1.0;
      controller.position.pointerScroll(100);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, greaterThan(0));
      expect(controller.offset, lessThan(100));
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(100, 1.5));

      MediaScrollConfig.speedMultiplier = 1.5;
      controller.position.pointerScroll(100);
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(250, 2.0));

      // Reversing mid-scroll turns around immediately from the current offset.
      MediaScrollConfig.speedMultiplier = 1.0;
      controller.position.pointerScroll(120);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final mid = controller.offset;
      expect(mid, greaterThan(250));
      controller.position.pointerScroll(-60);
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(mid - 60, 2.0));

      final dragStart = controller.offset;
      MediaScrollConfig.speedMultiplier = 2.5;
      final position = controller.position as ScrollPositionWithSingleContext;
      final drag = position.drag(DragStartDetails(), () {});
      drag.update(
        DragUpdateDetails(
          globalPosition: Offset.zero,
          delta: const Offset(0, -40),
          primaryDelta: -40,
        ),
      );
      drag.end(DragEndDetails(primaryVelocity: 0));
      expect(controller.offset, closeTo(dragStart + 100, 0.5));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('ScrollSpeedSlider displays speed and resets to default 1.5', (
    tester,
  ) async {
    double speed = 1.5;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          home: Scaffold(
            body: CoverGridScope(
              columns: null,
              onChanged: (_) {},
              scrollSpeed: speed,
              onScrollSpeedChanged: (v) => setState(() => speed = v),
              child: const ScrollSpeedSlider(),
            ),
          ),
        ),
      ),
    );

    expect(find.text('滑动速度'), findsOneWidget);
    expect(find.text('1.5×'), findsOneWidget);
    expect(
      tester.widget<TextButton>(find.widgetWithText(TextButton, '默认')).onPressed,
      isNull,
    );

    final sliderFinder = find.byKey(const ValueKey('more-scroll-speed-slider'));
    await tester.drag(sliderFinder, const Offset(150, 0));
    await tester.pump();
    expect(speed, greaterThan(1.5));
    expect(
      tester.widget<TextButton>(find.widgetWithText(TextButton, '默认')).onPressed,
      isNotNull,
    );

    await tester.tap(find.widgetWithText(TextButton, '默认'));
    await tester.pump();
    expect(speed, 1.5);
    expect(find.text('1.5×'), findsOneWidget);
  });
}
