import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/danmaku/anime_flow_client.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_source.dart';
import 'package:xiugou_tv/core/player/mpv_settings_target.dart';
import 'package:xiugou_tv/core/settings/settings_repository.dart';
import 'package:xiugou_tv/ui/desktop/player/player_taps.dart';
import 'package:xiugou_tv/ui/desktop/settings/settings_page.dart';

void main() {
  test(
    'AnimeFlow distinguishes a busy server and a quota limit from invalid JSON',
    () {
      expect(
        () => AnimeFlowClient.unwrap('{"code":500,"data":"error"}'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('繁忙'),
          ),
        ),
      );
      expect(
        () => AnimeFlowClient.unwrap(
          '{"code":200,"data":{"success":false,"errorCode":429}}',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('配额'),
          ),
        ),
      );
    },
  );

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

  test('AnimeFlow returns a wrapped object and rejects failed responses', () {
    expect(DanmakuSource.fromJson('animeFlow'), DanmakuSource.animeFlow);
    expect(
      AnimeFlowClient.unwrap('{"code":200,"data":{"comments":[]}}'),
      '{"comments":[]}',
    );
    expect(
      () => AnimeFlowClient.unwrap('{"code":401,"data":{}}'),
      throwsFormatException,
    );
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
      expect(find.text('动漫超分（Anime4K）', skipOffstage: false), findsOneWidget);
      expect(find.text('解码方式', skipOffstage: false), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
