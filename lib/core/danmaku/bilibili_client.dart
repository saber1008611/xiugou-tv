import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import 'danmaku_models.dart';

/// Adapted from AnimeFlow's bilibili_match.dart and bilibili_danmaku_api.dart
/// (AGPL-3.0, originally AniCh lib/src/utils/bilibili_match.dart, GPL-3.0).
/// Use 修狗TV's cancellable HTTP transport and validate episodes in DanmakuMatcher.
class BilibiliClient {
  static const origin = 'https://api.bilibili.com';
  static const commentsPath = '/x/v1/dm/list.so';
  String _cookie = '';
  String _key = '';
  DateTime? _validUntil;
  final _cache = <String, List<DanmakuCandidate>>{};

  void prepare(HttpClientRequest request) {
    if (request.uri.origin != origin) throw const FormatException('番剧地址无效');
    request.followRedirects = false;
    request.headers
      ..set('Referer', 'https://www.bilibili.com/')
      ..set('Accept', '*/*')
      ..set(
        'User-Agent',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36',
      );
    if (_cookie.isNotEmpty) request.headers.set('Cookie', _cookie);
  }

  Future<List<DanmakuCandidate>> search(
    String title,
    Future<String> Function(Uri) get,
  ) async {
    final keyword = title.trim();
    if (keyword.isEmpty) return const [];
    Future<Map> read(String path, [Map<String, String>? args]) async {
      final body = jsonDecode(
        await get(Uri.parse(origin + path).replace(queryParameters: args)),
      );
      if (body is! Map) throw const FormatException();
      return body;
    }

    if (_key.isEmpty ||
        _validUntil == null ||
        DateTime.now().isAfter(_validUntil!)) {
      _cache.clear();
      final finger = (await read('/x/frontend/finger/spi'))['data'];
      if (finger is Map) {
        _cookie = [
          for (final i in [3, 4])
            if (finger['b_$i'] is String) 'buvid$i=${finger['b_$i']}',
        ].join('; ');
      }
      final data = (await read('/x/web-interface/nav'))['data'];
      final images = data is Map ? data['wbi_img'] : null;
      if (images is! Map) throw const FormatException();
      final raw =
          _keyOf(images['img_url']?.toString() ?? '') +
          _keyOf(images['sub_url']?.toString() ?? '');
      if (raw.length < 64) throw const FormatException();
      _key = _mixinKeyEncTab.take(32).map((i) => raw[i]).join();
      _validUntil = DateTime.now().add(const Duration(hours: 6));
    }
    final cached = _cache[keyword];
    if (cached != null) return cached;
    final body = await read(
      '/x/web-interface/wbi/search/type',
      _sign({
        'search_type': 'media_bangumi',
        'keyword': keyword,
        'page': '1',
        'page_size': '20',
      }, _key),
    );
    if (body['code'] != 0) throw const FormatException();
    final hits = <_SeasonHit>[];
    for (final item in _resultList(Map<String, dynamic>.from(body))) {
      if (item is! Map) continue;
      final id = _asInt(item['season_id']);
      if (id <= 0) continue;
      hits.add(
        _SeasonHit(
          seasonId: id,
          title: _cleanTitle(item['title']?.toString() ?? ''),
          episodeCount: _asInt(item['ep_size'] ?? item['total_ep']),
        ),
      );
    }
    if (hits.isEmpty) return const [];
    final hit = _score(keyword, hits);
    final season = await read('/pgc/view/web/season', {
      'season_id': '${hit.seasonId}',
    });
    final result = season['result'];
    if (result is! Map || result['episodes'] is! List) {
      throw const FormatException();
    }
    final items = episodes(hit.title, result['episodes'] as List);
    if (items.isNotEmpty) {
      if (_cache.length >= 24) _cache.remove(_cache.keys.first);
      _cache[keyword] = items;
    }
    return items;
  }

  static List<DanmakuCandidate> episodes(String title, List episodes) {
    final items = <DanmakuCandidate>[];
    for (final ep in episodes) {
      if (ep is! Map) continue;
      final cid = _asInt(ep['cid']);
      if (cid <= 0) continue;
      final label = ep['title']?.toString().trim() ?? '';
      final number = int.tryParse(label);
      final name = number == null ? label : '第$number集';
      items.add(
        DanmakuCandidate(
          name: '$title - $name ${ep['long_title'] ?? ''}'.trim(),
          url: '$origin$commentsPath?oid=$cid',
        ),
      );
    }
    return List.unmodifiable(items);
  }

  static Future<String> decodeComments(List<int> bytes) => Isolate.run(() {
    if (bytes.isEmpty) throw const FormatException();
    if (bytes.first == 60) return utf8.decode(bytes, allowMalformed: true);
    for (final raw in [true, false]) {
      try {
        final inflated = ZLibDecoder(raw: raw).convert(bytes);
        return utf8.decode(inflated, allowMalformed: true);
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
    }
    throw const FormatException();
  });
  static const List<int> _mixinKeyEncTab = <int>[
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52,
  ];

  /// 会让搜索结果跑偏的词（中配/国语版通常排在前面）。
  static const List<String> _noiseWords = <String>[
    '中配版',
    '中配',
    '国语版',
    '国语',
    '粤语版',
    '粤语',
    '日语版',
  ];

  static _SeasonHit _score(String keyword, List<_SeasonHit> hits) {
    final target = _normalize(keyword);
    var best = hits.first;
    var bestScore = -1 << 30;
    for (final hit in hits) {
      final name = _normalize(hit.title);
      var score = 0;
      if (name == target) {
        score += 100;
      } else if (name.startsWith(target) || target.startsWith(name)) {
        score += 60;
      } else if (name.contains(target) || target.contains(name)) {
        score += 30;
      }
      for (final word in _noiseWords) {
        if (hit.title.contains(word) && !keyword.contains(word)) score -= 40;
      }
      score += hit.episodeCount.clamp(0, 60);
      if (score > bestScore) {
        bestScore = score;
        best = hit;
      }
    }
    return best;
  }

  static String _normalize(String s) => s
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll(RegExp(r'[「」【】\[\]（）()：:·,，.。!！?？~～\-—_]'), '')
      .toLowerCase();

  static String _keyOf(String url) {
    if (url.isEmpty) return '';
    final file = url.split('/').last;
    final dot = file.indexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }

  static Map<String, String> _sign(Map<String, String> params, String key) {
    final signed = Map<String, String>.from(params);
    signed['wts'] = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    final keys = signed.keys.toList()..sort();
    final query = keys
        .map(
          (k) =>
              '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(signed[k]!)}',
        )
        .join('&');
    signed['w_rid'] = md5.convert(utf8.encode('$query$key')).toString();
    return signed;
  }

  static List<dynamic> _resultList(Map<String, dynamic> body) {
    final data = body['data'];
    final fromData = data is Map ? data['result'] : null;
    if (fromData is List && fromData.isNotEmpty) return fromData;
    final top = body['result'];
    if (top is List) return top;
    return fromData is List ? fromData : const <dynamic>[];
  }

  static String _cleanTitle(String title) =>
      title.replaceAll(RegExp(r'<[^>]+>'), '').replaceAll('&quot;', '"').trim();

  static int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is String) return int.tryParse(v) ?? 0;
    if (v is num) return v.toInt();
    return 0;
  }
}

class _SeasonHit {
  const _SeasonHit({
    required this.seasonId,
    required this.title,
    required this.episodeCount,
  });

  final int seasonId;
  final String title;
  final int episodeCount;
}
