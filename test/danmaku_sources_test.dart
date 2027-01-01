import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/danmaku/bilibili_client.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_controller.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_models.dart';
import 'package:xiugou_tv/core/danmaku/danmaku_source.dart';

void main() {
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
