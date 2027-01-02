import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xiugou_tv/core/config/cat_local_package.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('xiugou_local_pkg_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('pure Dart unzip extracts STORE/DEFLATE, Chinese names, rewrites paths, and skips local PHP', () async {
    final config = {
      'spider': 'clan://localhost/TVBox/pg.jar;md5;0123456789abcdef0123456789abcdef',
      'sites': [
        {
          'key': 'cms_ok',
          'name': '正常站',
          'type': 1,
          'api': 'https://example.com/api.php/provide/vod/',
        },
        {
          'key': 'js_ok',
          'name': '中文脚本',
          'type': 3,
          'api': 'clan://localhost/TVBox/js/测试脚本.js',
        },
        {
          'key': 'jar_ok',
          'name': 'JAR站点',
          'type': 3,
          'api': 'csp_Demo',
        },
        {
          'key': 'php_local',
          'name': '本地PHP',
          'type': 3,
          'api': './local.php',
        },
      ],
      'lives': [
        {
          'name': '本地直播',
          'type': 0,
          'url': 'file:///sdcard/TVBox/lives/live.txt',
        },
      ],
    };

    final zipBytes = _buildZip([
      _ZipInput('pg/jsm.json', utf8.encode(jsonEncode(config)), deflate: true),
      _ZipInput('pg/pg.jar', utf8.encode('fake-jar-bytes'), deflate: false),
      _ZipInput('js/测试脚本.js', utf8.encode('export default {};'), deflate: true),
      _ZipInput('lives/live.txt', utf8.encode('CCTV-1,https://example.com/1.m3u8'), deflate: true),
      _ZipInput('pg/local.php', utf8.encode('<?php echo 1;'), deflate: false),
    ]);

    final zipFile = File(p.join(tempDir.path, 'tvbox_test.zip'));
    await zipFile.writeAsBytes(zipBytes);

    String? warning;
    final importer = CatLocalPackageImporter(
      dataDirectory: tempDir.path,
      confirmPartial: (message) async {
        warning = message;
      },
    );

    final result = await importer.import(zipFile.path);
    expect(result.siteCount, 3);
    expect(warning, isNotNull);
    expect(warning, contains('本地PHP'));
    expect(result.jarPath.replaceAll('\\', '/'), endsWith('/pg/pg.jar'));

    final saved = jsonDecode(await File(result.configPath).readAsString())
        as Map<String, dynamic>;
    expect(saved['spider'], startsWith('./pg.jar;md5;'));
    final sites = (saved['sites'] as List).cast<Map<String, dynamic>>();
    expect(sites.map((s) => s['key']), ['cms_ok', 'js_ok', 'jar_ok']);
    expect(sites[1]['api'], '../js/%E6%B5%8B%E8%AF%95%E8%84%9A%E6%9C%AC.js');
    final lives = (saved['lives'] as List).cast<Map<String, dynamic>>();
    expect(lives.first['url'], '../lives/live.txt');
  });

  test('rejects zip-slip entry paths before extraction', () async {
    final zipBytes = _buildZip([
      _ZipInput('../escape.txt', utf8.encode('bad'), deflate: false),
    ]);
    final zipFile = File(p.join(tempDir.path, 'bad.zip'));
    await zipFile.writeAsBytes(zipBytes);

    final importer = CatLocalPackageImporter(dataDirectory: tempDir.path);
    await expectLater(
      importer.import(zipFile.path),
      throwsA(
        isA<CatLocalPackageException>().having(
          (e) => e.message,
          'message',
          contains('越级路径'),
        ),
      ),
    );
  });
}

class _ZipInput {
  _ZipInput(this.name, this.data, {required this.deflate});
  final String name;
  final List<int> data;
  final bool deflate;
}

Uint8List _buildZip(List<_ZipInput> inputs) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  for (final input in inputs) {
    final nameBytes = utf8.encode(input.name);
    final compressed = input.deflate
        ? ZLibEncoder(raw: true).convert(input.data)
        : input.data;
    final method = input.deflate ? 8 : 0;
    final localOffset = out.length;

    final local = ByteData(30);
    local.setUint32(0, 0x04034b50, Endian.little);
    local.setUint16(4, 20, Endian.little);
    local.setUint16(6, 0x0800, Endian.little); // UTF-8
    local.setUint16(8, method, Endian.little);
    local.setUint32(14, 0, Endian.little);
    local.setUint32(18, compressed.length, Endian.little);
    local.setUint32(22, input.data.length, Endian.little);
    local.setUint16(26, nameBytes.length, Endian.little);
    local.setUint16(28, 0, Endian.little);
    out.add(local.buffer.asUint8List());
    out.add(nameBytes);
    out.add(compressed);

    final cd = ByteData(46);
    cd.setUint32(0, 0x02014b50, Endian.little);
    cd.setUint16(4, 20, Endian.little);
    cd.setUint16(6, 20, Endian.little);
    cd.setUint16(8, 0x0800, Endian.little); // UTF-8
    cd.setUint16(10, method, Endian.little);
    cd.setUint32(16, 0, Endian.little);
    cd.setUint32(20, compressed.length, Endian.little);
    cd.setUint32(24, input.data.length, Endian.little);
    cd.setUint16(28, nameBytes.length, Endian.little);
    cd.setUint32(42, localOffset, Endian.little);
    central.add(cd.buffer.asUint8List());
    central.add(nameBytes);
  }
  final centralBytes = central.toBytes();
  final centralOffset = out.length;
  out.add(centralBytes);

  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, inputs.length, Endian.little);
  eocd.setUint16(10, inputs.length, Endian.little);
  eocd.setUint32(12, centralBytes.length, Endian.little);
  eocd.setUint32(16, centralOffset, Endian.little);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}
