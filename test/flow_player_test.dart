import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/app.dart' show settingsRepositoryProvider;
import 'package:xiugou_tv/core/player/embedded_playback.dart';
import 'package:xiugou_tv/core/player/models/anime4k.dart';
import 'package:xiugou_tv/core/player/models/player_state.dart';
import 'package:xiugou_tv/core/player/mpv_player_engine.dart';
import 'package:xiugou_tv/core/settings/settings_repository.dart';
import 'package:xiugou_tv/ui/desktop/catalog/detail_inline_player.dart';
import 'package:xiugou_tv/ui/desktop/player/flow_controls.dart';
import 'package:xiugou_tv/ui/desktop/widgets/category_dock.dart';

class _Session extends Fake implements EmbeddedPlaybackSession {
  @override
  NativePlaybackBackend get backend => NativePlaybackBackend.exo;
  @override
  int get textureId => 42;
}

class _Engine extends MpvPlayerEngine {
  @override
  PlaybackStatus get status => PlaybackStatus.playing;
  @override
  final embeddedSession = ValueNotifier<EmbeddedPlaybackSession?>(_Session());
  @override
  VideoDimensions dimensions = const VideoDimensions(width: 640, height: 360);
  @override
  Duration position = const Duration(seconds: 30);
  @override
  Duration get duration => const Duration(seconds: 140);
  @override
  double rate = 1;
  @override
  Future<void> seek(Duration value) async {
    position = value;
  }

  @override
  Future<void> setRate(double value) async {
    rate = value;
  }
}

void main() {
  test('Anime4K modes persist and all files exist', () {
    for (final mode in Anime4K.values) {
      expect(Anime4K.parse(mode.name), mode);
      for (final file in mode.files) {
        expect(File('assets/anime4k/$file').existsSync(), isTrue, reason: file);
      }
    }
    expect(Anime4K.flowLight.files, hasLength(4));
    expect(
      skipIntroTarget(const Duration(seconds: 60), const Duration(seconds: 90)),
      const Duration(seconds: 90),
    );
  });

  testWidgets(
    'inline Exo texture fills stage, retains portrait aspect and quick actions work',
    (tester) async {
      final engine = _Engine();
      final settings = SettingsRepository();
      Widget app(double width, double height) => ProviderScope(
        overrides: [settingsRepositoryProvider.overrideWithValue(settings)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                height: height,
                child: DetailInlinePlayer(
                  key: ValueKey(width),
                  engine: engine,
                  showResolution: true,
                  activeSpec: const MediaPlaySpec(url: 'video.mp4'),
                  prepareIntent: null,
                  attachVideoSurface: true,
                  fallbackArtwork: const SizedBox(),
                  onBack: () {},
                  onFullscreen: () {},
                  onToggleDanmaku: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(768, 432));
      expect(tester.getSize(find.byType(Texture)), const Size(768, 432));
      final badge = find.byKey(const ValueKey('player-resolution'));
      final overlay = find.ancestor(
        of: badge,
        matching: find.byType(AnimatedOpacity),
      );
      expect(tester.widget<AnimatedOpacity>(overlay).opacity, 1);
      await tester.pump(const Duration(milliseconds: 3300));
      expect(tester.widget<AnimatedOpacity>(overlay).opacity, 0);
      await tester.tapAt(tester.getCenter(find.byType(Texture)));
      await tester.pump();
      expect(tester.widget<AnimatedOpacity>(overlay).opacity, 1);
      await tester.tap(find.text('85s'));
      expect(engine.position, const Duration(seconds: 115));
      await tester.tap(find.text('2.0'));
      expect(engine.rate, 2);
      await tester.tap(find.text('2.0'));
      expect(engine.rate, 1);
      engine.dimensions = const VideoDimensions(width: 360, height: 640);
      await tester.pumpWidget(app(400, 320));
      expect(tester.getSize(find.byType(Texture)), const Size(180, 320));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'category row pins at title bar then returns without a duplicate',
    (tester) async {
      final scroll = ScrollController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                CustomScrollView(
                  controller: scroll,
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 400)),
                    CategoryDock(
                      headerHeight: 56,
                      builder: (compact, controller) => SizedBox(
                        height: compact ? 38 : 68,
                        child: ListView(
                          controller: controller,
                          scrollDirection: Axis.horizontal,
                          children: [Text(compact ? 'pinned' : 'inline')],
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 1200)),
                  ],
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  height: 56,
                  child: CategoryDock.bar(),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('inline'), findsOneWidget);
      scroll.jumpTo(361);
      await tester.pumpAndSettle();
      expect(find.text('pinned'), findsOneWidget);
      expect(find.text('inline'), findsNothing);
      scroll.jumpTo(800);
      await tester.pumpAndSettle();
      expect(find.text('pinned'), findsOneWidget);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('inline'), findsOneWidget);
      expect(find.text('pinned'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
    },
  );
}
