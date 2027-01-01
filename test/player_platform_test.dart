import 'package:xiugou_tv/ui/desktop/player/playback_behavior_controller.dart';
import 'package:xiugou_tv/ui/desktop/widgets/media_hold.dart';
import 'package:xiugou_tv/ui/desktop/player/video_resolution_badge.dart';
import 'package:xiugou_tv/core/player/models/player_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_source.dart';
import 'package:xiugou_tv/core/player/mpv_settings_target.dart';
import 'package:xiugou_tv/core/settings/settings_repository.dart';
import 'package:xiugou_tv/ui/desktop/player/player_taps.dart';
import 'package:xiugou_tv/ui/desktop/settings/settings_page.dart';

void main() {
  test(
    'foreground playback enters fullscreen once and preserves state when hidden',
    () {
      var hidden = false;
      final events = <String>[];
      final behavior = PlaybackBehaviorController(
        isPlaying: () => true,
        isPaused: () => false,
        isPip: () => false,
        isFullScreen: () => false,
        isMinimized: () => hidden,
        isFocused: () => !hidden,
        isVisible: () => !hidden,
        canAutoPip: () => false,
        pause: () async => events.add('pause'),
        resume: () async => events.add('resume'),
        enterFullScreen: () async => events.add('fullscreen'),
        enterPip: () async => events.add('pip'),
        autoFullScreenOnPlay: true,
        backgroundPlayback: true,
      );
      addTearDown(behavior.dispose);
      behavior.onPlaybackStatusChanged(PlaybackStatus.playing);
      hidden = true;
      behavior.onWindowStateChanged();
      hidden = false;
      behavior.onWindowStateChanged();
      behavior.onPlaybackStatusChanged(PlaybackStatus.playing);
      expect(events, ['fullscreen']);
    },
  );

  testWidgets('media hold respects 1500 ms and cancels when dragged', (
    tester,
  ) async {
    int holds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaHold(
          onHold: () => holds++,
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(35, 35));
    await tester.pump(const Duration(milliseconds: 1499));
    expect(holds, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(holds, 1);
    await gesture.up();
    final second = await tester.startGesture(const Offset(35, 35));
    await second.moveBy(const Offset(0, 110));
    await tester.pump(const Duration(seconds: 2));
    await second.up();
    expect(holds, 1);
  });
  testWidgets('shared resolution label ignores unknown dimensions', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: VideoResolutionBadge(VideoDimensions())),
    );
    expect(find.byKey(const ValueKey('player-resolution')), findsNothing);
    await tester.pumpWidget(
      const MaterialApp(
        home: VideoResolutionBadge(VideoDimensions(width: 1080, height: 1920)),
      ),
    );
    expect(find.text('1080 × 1920'), findsOneWidget);
  });
  test(
    'mpv can read back shader paths with a comma, but order and length must match',
    () {
      expect(shaderListMatches('/a:/b:/c', '/a,/b,/c', separator: ':'), isTrue);
      expect(
        shaderListMatches('/a:/b:/c', '/a,/c,/b', separator: ':'),
        isFalse,
      );
      expect(shaderListMatches('/a:/b:/c', '/a,/b', separator: ':'), isFalse);
      expect(shaderListMatches('/a:/b', '', separator: ':'), isFalse);
      expect(shaderListMatches('a;b', 'a,b', separator: ';'), isTrue);
    },
  );

  test('retired source migrates to automatic', () {
    expect(DanmakuSource.fromJson('animeFlow'), DanmakuSource.automatic);
  });
  testWidgets(
    'single tap is immediate, nearby second tap triggers fullscreen',
    (tester) async {
      final taps = PlayerTaps();
      var single = 0, twice = 0;
      await tester.pumpWidget(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => taps.release(d, () => single++, () => twice++),
          onTapCancel: taps.cancel,
          child: const SizedBox.expand(),
        ),
      );
      await tester.tapAt(const Offset(50, 50));
      expect(single, 1);
      await tester.tapAt(const Offset(50, 50));
      expect(twice, 1);
      expect(single, 1);
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('player preferences for $platform', (tester) async {
      final settings = SettingsRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: PlayerSettingsPanel(settingsRepository: settings),
          ),
        ),
      );
      await tester.pump();
      for (final label in [
        '独立播放窗口',
        '播放时自动隐藏鼠标',
        '自动画中画',
        '播放时隐藏标题栏',
        '自动加载系统 ICC 校色',
        '长按倍速倍率',
      ]) {
        expect(
          find.text(label, skipOffstage: false),
          platform == TargetPlatform.windows ? findsOneWidget : findsNothing,
          reason: label,
        );
      }
      expect(find.text('开始播放时自动全屏', skipOffstage: false), findsOneWidget);
      expect(find.text('后台播放', skipOffstage: false), findsNothing);
      expect(find.text('动漫超分（Anime4K）', skipOffstage: false), findsOneWidget);
      expect(find.text('解码方式', skipOffstage: false), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
