import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/ui/performance/cover_activity.dart';

void main() {
  testWidgets('only four cold starts per frame, hot posters bypass the queue', (
    tester,
  ) async {
    final bytes = Uint8List.fromList([
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
      0,
      0,
      0,
      13,
      73,
      72,
      68,
      82,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      1,
      8,
      6,
      0,
      0,
      0,
      31,
      21,
      196,
      137,
      0,
      0,
      0,
      13,
      73,
      68,
      65,
      84,
      8,
      215,
      99,
      248,
      207,
      192,
      240,
      31,
      0,
      5,
      0,
      1,
      255,
      137,
      153,
      61,
      29,
      0,
      0,
      0,
      0,
      73,
      69,
      78,
      68,
      174,
      66,
      96,
      130,
    ]);
    final providers = List.generate(
      10,
      (_) => MemoryImage(Uint8List.fromList(bytes)),
    );
    Widget grid() => MaterialApp(
      home: Wrap(
        children: [
          for (final provider in [...providers, providers.first])
            ScheduledPoster(
              image: Image(
                image: GridPosterProvider(provider),
                errorBuilder: (_, _, _) => const SizedBox(),
              ),
              placeholder: const SizedBox(),
            ),
        ],
      ),
    );
    await tester.pumpWidget(grid());
    expect(find.byType(Image), findsNWidgets(5));
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(9));
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(11));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'motion delays decode starts and releases after actual movement stops',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: CoverActivity(
            child: ListView(
              controller: controller,
              children: const [SizedBox(height: 4000)],
            ),
          ),
        ),
      );
      final slots = CoverFrameBudget();
      controller.jumpTo(40);
      expect(CoverActivity.moving, isTrue);
      expect(slots.acquire(), isNull);
      var accepted = false;
      unawaited(slots.acquire()!.then((_) => accepted = true));
      expect(accepted, isFalse);
      await tester.pump();
      expect(accepted, isTrue);
      await tester.pump(const Duration(milliseconds: 170));
      expect(CoverActivity.moving, isFalse);
      expect(slots.acquire(), isNull);
      expect(slots.acquire(), isNull);
      expect(slots.acquire(), isNotNull);
      await tester.pumpAndSettle();
    },
  );
}
