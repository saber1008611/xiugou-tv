import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/api/auto_detail.dart';
import 'package:xiugou_tv/core/api/models/vod_models.dart';
import 'package:xiugou_tv/core/api/search_cancel_token.dart';
import 'package:xiugou_tv/core/api/search_engine.dart';
import 'package:xiugou_tv/core/config/local_python_config_importer.dart';
import 'package:xiugou_tv/core/config/models/vod_config.dart';
import 'package:xiugou_tv/core/net/http_client_factory.dart';
import 'package:xiugou_tv/core/settings/models/network_preferences.dart';
import 'package:xiugou_tv/ui/theme/app_theme_style.dart';
import 'package:xiugou_tv/core/settings/models/custom_theme_style.dart';

void main() {
  test('one stable manifest per folder, direct .py files only', () async {
    final root = await Directory.systemTemp.createTemp('py-sources-');
    addTearDown(() => root.delete(recursive: true));
    final folder = await Directory('${root.path}/本地 源').create();
    await expectLater(
      LocalPythonConfigImporter.scanFolder(folder.path),
      throwsFormatException,
    );
    for (final name in ['乙.py', '甲(1).PY', 'ignored.txt', 'sub/nested.py']) {
      await (await File(
        '${folder.path}/$name',
      ).create(recursive: true)).writeAsString('raise Exception()');
    }
    Future<String> save() async => LocalPythonConfigImporter.saveFolder(
      await LocalPythonConfigImporter.scanFolder(folder.path),
      root.path,
    );
    final first = await save();
    expect(await save(), first);
    final sites =
        (jsonDecode(await File(first).readAsString())['sites'] as List)
            .map((s) => Site.fromJson(s))
            .toList();
    expect(sites.map((s) => s.key).toSet(), hasLength(2));
    expect(
      sites.every((s) => s.isPythonSource && Uri.parse(s.api).isScheme('file')),
      isTrue,
    );
    expect(sites.map((s) => s.name), unorderedEquals(['甲(1)', '乙']));
  });

  test('script type depends on path suffix, never CDN name or query', () {
    Site from(String url) => Site(key: 's', name: 's', type: 1, api: url);
    final python = from('https://fastly.jsdelivr.net/a.PY?v=1');
    expect(python.isPythonSource, isTrue);
    expect(python.isJavaScriptSource, isFalse);
    expect(
      from('https://fastly.jsdelivr.net/live.json?u=x.py').usesCompanion,
      isFalse,
    );
    expect(from('https://host/a.mjs#v1').isJavaScriptSource, isTrue);
  });

  const source = Site(key: 'one', name: 'one', api: 'csp_A', type: 3);
  const card = VodItem(
    id: 'msearch:title',
    name: 'Title',
    pic: '',
    year: '2025',
  );
  SearchBatch batch(Site s) => SearchBatch(
    site: s,
    items: [
      card,
      card.copyWith(id: '1', name: 'Title 2'),
      card.copyWith(id: '2', year: '2024'),
      card.copyWith(id: '3'),
      card.copyWith(id: '4'),
    ],
    completed: 1,
    total: 1,
  );
  test(
    'quick match skips disabled sources, duplicates, remakes and empty lines',
    () async {
      final disabled = Site.fromJson({...source.toJson(), 'changeable': 0});
      final fetched = <String>[];
      final hit = await firstPlayableDetail(
        origin: card,
        results: Stream.fromIterable([batch(disabled), batch(source)]),
        token: SearchCancelToken(),
        load: (site, item) async {
          fetched.add(item.id);
          if (item.id == '3') return null;
          return VodDetail.fromJson({
            'vod_id': item.id,
            'vod_name': item.name,
            'vod_play_from': r'A$$$B',
            'vod_play_url': r'1$first$$$1$second',
          });
        },
      );
      expect(fetched, ['3', '4']);
      expect(hit!.detail.sources.length, 2);
      expect(hit.site, source);
    },
  );
  test('cancelled match does not fetch another detail', () async {
    final token = SearchCancelToken()..cancel();
    expect(
      await firstPlayableDetail(
        origin: card,
        token: token,
        results: Stream.value(batch(source)),
        load: (_, _) => throw StateError('unexpected load'),
      ),
      isNull,
    );
  });
  test(
    'direct setting ignores the system proxy for posters, player and companion',
    () {
      final uri = Uri.parse('https://example.org/media');
      void mode(OutboundProxyMode policy) =>
          HttpClientFactory.configureOutboundProxy(
            NetworkPreferences(proxyMode: policy),
            systemProxy: () => '127.0.0.1:7897',
          );
      mode(OutboundProxyMode.system);
      expect(HttpClientFactory.mediaProxyFor(uri), isNotEmpty);
      mode(OutboundProxyMode.direct);
      expect(
        HttpClientFactory.mediaProxyFor(
          uri,
          legacyProxy: () => '127.0.0.1:7897',
        ),
        '',
      );
      expect(HttpClientFactory.siteWebViewProxyFor(uri), 'DIRECT');
      expect(
        HttpClientFactory.companionProxyPolicy(legacyProxy: '127.0.0.1:7897'),
        {'mode': 'direct', 'http': '', 'https': ''},
      );
    },
  );
  test('five presets round trip both brightness variants', () {
    expect(PosterPalette.values.length, 5);
    for (final p in PosterPalette.values) {
      expect(CustomThemeStyle.parse(p.style.toCode()), p.style);
    }
  });
}
