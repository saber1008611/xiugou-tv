// Adapted from VeneraX 4.43.3 test/reader_drag_motion_test.dart (GPL-3.0).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/ui/performance/media_scroll.dart';
import 'package:xiugou_tv/ui/performance/reader_drag_motion.dart';

void main() {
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
}
