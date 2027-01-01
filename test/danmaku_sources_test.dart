import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/danmaku/bilibili_client.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_settings.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_api.dart';
import 'package:xiugou_tv/core/companion/companion_spider_api.dart';
import 'package:xiugou_tv/core/config/models/vod_config.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_controller.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_models.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_source.dart';

void main() {
  test('site danmaku survives parsing without opening a live session', () {
    final config = VodConfig.fromJson({
      'danmaku': 'https://example.org/?w={name}',
    });
    expect(VodConfig.fromJson(config.toJson()).danmaku, config.danmaku);
    final play = SpiderPlayResult.fromJson({
      'url': 'https://example.org/a.mp4',
      'danmaku': [
        {'name': '本站', 'url': 'https://example.org/1.xml'},
      ],
    });
    expect(play.liveDanmakuSources, isEmpty);
    expect(
      DanmakuController.parseSiteTracks(play.vodDanmaku).single.name,
      '本站',
    );
    expect(DanmakuController.parseSiteTracks('file:///tmp/x'), isEmpty);
    expect(
      DanmakuController.parseSiteTracks(
        'http://localhost/script-danmaku/start',
      ),
      isEmpty,
    );
    expect(
      DanmakuController.parseSiteTracks('https://example.org/1.xml').single.url,
      endsWith('1.xml'),
    );
  });

  test(
    'library preferences filter automatic routes and survive serialization',
    () {
      const settings = DanmakuSettings.defaults;
      expect(settings.disabledSources, isEmpty);
      final changed = settings.copyWith(disabledSources: {'public3', 'site'});
      expect(DanmakuSettings.fromJson(changed.toJson()), changed);
      final active = configuredDanmakuSources(
        disabled: changed.disabledSources,
      );
      expect(active, isNot(contains(DanmakuSource.public3)));
      expect(active, contains(DanmakuSource.public6));
    },
  );

  test(
    'direct XML, GET template, POST form and disable all on the same episode',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      final calls = <String>[];
      server.listen((req) async {
        req.response.headers.contentType = ContentType.json;
        calls.add('${req.method} ${req.uri.path}');
        if (req.uri.path == '/list') {
          final params = req.method == 'POST'
              ? Uri.splitQueryString(await utf8.decoder.bind(req).join())
              : req.uri.queryParameters;
          expect(params['name'], contains('测试'));
          req.response.write(
            jsonEncode([
              {'url': '$base/track', 'name': '站源'},
            ]),
          );
        } else {
          req.response.write(
            '<i><d p="1.5,1,25,16777215,0,0,u,1">test</d></i>',
          );
        }
        await req.response.close();
      });
      final disabled = {
        for (final source in DanmakuSource.values)
          if (source != DanmakuSource.site && source != DanmakuSource.automatic)
            source.id,
      };
      final c = DanmakuController(
        source: DanmakuSource.automatic,
        disabled: disabled,
      );
      addTearDown(c.dispose);
      for (final pair in [
        ('$base/list', '$base/track'),
        ('$base/list?q={episode}&name={name}', ''),
        ('$base/list', ''),
      ]) {
        c.setSiteTracks(pair.$1, pair.$2);
        await c.load(
          name: '测试影片',
          episode: '第1集',
          episodeIndex: 0,
          episodeCount: 2,
        );
        expect(
          c.value.phase,
          DanmakuLoadPhase.ready,
          reason: '$calls ${c.value.message}',
        );
        expect(c.value.candidateSource, DanmakuSource.site);
      }
      expect(calls, [
        'GET /track',
        'GET /list',
        'GET /track',
        'POST /list',
        'GET /track',
      ]);
      await c.updateDisabled({...disabled, 'site'});
      expect(c.value.track, isNull);
      expect(calls.length, 5);
    },
  );
  test(
    'manual search keeps its own binding scope without submitting a file name',
    () async {
      final controller = DanmakuController();
      addTearDown(controller.dispose);
      controller.beginManualSession();
      final original = controller.value.requestKey;
      expect(original, isNotNull);
      expect(controller.currentQuery, isNull);
      await controller.selectSource(DanmakuSource.bilibili);
      expect(controller.value.requestKey, isNotNull);
      expect(controller.value.requestKey, isNot(original));
      expect(controller.currentQuery, isNull);
      controller.clear();
      expect(controller.value.requestKey, isNull);
    },
  );
  test('Bilibili episode numbers do not shift when an entry has no cid', () {
    final eps = BilibiliClient.episodes('动画', [
      {'cid': 0, 'title': '1'},
      {'cid': '42', 'title': '2', 'long_title': '启程'},
      {'cid': 43, 'title': 'SP'},
    ]);
    expect(eps.first.name, '动画 - 第2集 启程');
    expect(Uri.parse(eps.first.url).queryParameters['oid'], '42');
    expect(eps.last.name, '动画 - SP');
  });
  test('Bilibili supports XML, deflate and zlib responses', () async {
    final raw = utf8.encode('<i><d p="1.5,1,25,16777215,0,0,u,1">测试</d></i>');
    for (final bytes in [
      raw,
      ZLibEncoder(raw: true).convert(raw),
      zlib.encode(raw),
    ]) {
      final xml = await BilibiliClient.decodeComments(bytes);
      expect(DanmakuTrack.fromResponse(xml).length, 1);
    }
  });
}
