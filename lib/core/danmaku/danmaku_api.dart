import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/app_env.dart';
import '../net/http_client_factory.dart';
import 'danmaku_models.dart';
import 'bilibili_client.dart';
import '../net/windows_manual_proxy.dart';
import 'danmaku_protocol.dart';
import 'danmaku_source.dart';

/// Optional deployment-specific endpoints. Public sources are defined separately.
String get kDanmakuApiBase => composeDanmakuApiBase(
    AppEnv.get('XIUGOU_DANMAKU_URL'), AppEnv.get('XIUGOU_DANMAKU_TOKEN'));

/// 各接口独立取配置：备用地址已包含其访问路径，不复用默认接口的令牌。
///
/// [customBase] 是用户在设置里填的自定义地址（已填未校验亦可，内部会规范化）。
String danmakuApiBaseFor(DanmakuSource source, {String customBase = ''}) =>
    switch (source) {
      DanmakuSource.automatic => '',
      DanmakuSource.site => '',
      DanmakuSource.public3 || DanmakuSource.public6 ||
          DanmakuSource.public11 || DanmakuSource.public13 => source.endpoint,
      DanmakuSource.bilibili => BilibiliClient.origin,
      DanmakuSource.primary => kDanmakuApiBase,
      DanmakuSource.secondary => _backupApiBase('XIUGOU_DANMAKU_SECONDARY_URL'),
      DanmakuSource.backupTwo => _backupApiBase('XIUGOU_DANMAKU_BACKUP_TWO_URL'),
      DanmakuSource.backupThree =>
        _backupApiBase('XIUGOU_DANMAKU_BACKUP_THREE_URL'),
      DanmakuSource.backupFour =>
        _backupApiBase('XIUGOU_DANMAKU_BACKUP_FOUR_URL'),
      DanmakuSource.custom => normalizeDanmakuBase(customBase),
    };

String _backupApiBase(String key) => composeDanmakuApiBase(AppEnv.get(key), '');

/// 规范化用户填写的自定义地址：去首尾空白与末尾斜杠，没写协议时按 `https://` 补全。
///
/// 只接受「协议 + 主机」的裸地址（令牌当作路径第一段，与内置接口同口径），
/// 带查询串 / 片段或不是 http(s) 的一律当作未配置（返回空串）。
String normalizeDanmakuBase(String raw) {
  var base = raw.trim();
  if (base.isEmpty) return '';
  if (!base.contains('://')) base = 'https://$base';
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  return _isHttpBase(base) ? base : '';
}

/// 设置页的即时校验：填了地址但不合法时给提示。
bool isValidDanmakuBase(String raw) => normalizeDanmakuBase(raw).isNotEmpty;

/// 当前可用的接口：用户自定义的排在最前（自动模式优先用它），其后是本次构建内置的。
///
/// 自定义接口是「用户显式指定」，所以比内置接口优先；它不可达时自动模式仍会退到内置接口。
List<DanmakuSource> configuredDanmakuSources({String customBase = '', Set<String> disabled = const {}}) => [
      if (normalizeDanmakuBase(customBase).isNotEmpty) DanmakuSource.custom,
      for (final source in DanmakuSource.values)
        if (!disabled.contains(source.id) && source != DanmakuSource.automatic &&
            source != DanmakuSource.custom &&
            _isHttpBase(danmakuApiBaseFor(source)))
          source,
    ];

bool _isHttpBase(String base) {
  final uri = Uri.tryParse(base);
  return uri != null &&
      (uri.isScheme('http') || uri.isScheme('https')) &&
      uri.host.isNotEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment;
}

/// 固定偏好即使在本次构建中缺少配置，也不能静默换到另一个接口。
DanmakuSource resolveDanmakuSource(DanmakuSource preferred) => preferred;

/// 是否配置了弹幕服务（为 false 时弹幕功能整体不出现）。
/// 只算本次构建内置的接口。
bool get danmakuServiceConfigured => configuredDanmakuSources().isNotEmpty;

/// 算上用户在设置里填的自定义接口后，弹幕功能是否可用。
bool danmakuServiceConfiguredWith(String customBase) =>
    configuredDanmakuSources(customBase: customBase).isNotEmpty;

/// `https://host/` + `tk` → `https://host/tk`；地址为空返回空串；令牌可空（服务未设令牌时）。
String composeDanmakuApiBase(String url, String token) {
  var base = url.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  if (base.isEmpty) return '';
  final t = token.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  return t.isEmpty ? base : '$base/$t';
}

/// 取不到弹幕的原因（只用于状态提示，不打断播放）。
class DanmakuException implements Exception {
  const DanmakuException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 可取消标记：换集 / 换线 / 退出时置位，在途请求立刻中止。
class DanmakuCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List.of(_listeners)) {
      l();
    }
    _listeners.clear();
  }

  /// 注册取消监听，返回请求结束后使用的注销函数。
  void Function() onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
    return () {
      _listeners.remove(listener);
    };
  }
}

/// 弹幕服务客户端。
///
/// - 匹配：`GET <base>/danmaku?name=&episode=`（FongMi 兼容接口，候选已按片名 + 集数打分排序；
///   网盘文件名式集名如「[1.76 GB]01-4K.高码率.mkv」也能识别，实测见 docs/DANMAKU_PLAN.md §2）；
/// - 取数：候选 `url` 换成 `format=json`。
///
/// 网络沿用 Windows 系统代理快照；注册表读取由应用在后台 isolate 刷新，避免请求回调阻塞 UI。
class DanmakuApi {
  DanmakuApi({
    String? base,
    DanmakuSource source = DanmakuSource.primary,
    String customBase = '',
    DanmakuProtocol customProtocol = DanmakuProtocol.fongmi,
    this._client,
    String? Function()? proxy,
  })  : _base = _trimSlash(base ?? danmakuApiBaseFor(source, customBase: customBase)),
        _source = source,
        _protocol = customProtocol,
        _proxy = proxy ?? systemProxy;

  static String _trimSlash(String s) => s.endsWith('/') ? s.substring(0, s.length - 1) : s;

  final String _base;
  final DanmakuSource _source;
  final _bili = BilibiliClient();
  bool get _bilibili => _source == DanmakuSource.bilibili;
  bool get _site => _source == DanmakuSource.site;
  final DanmakuProtocol _protocol;
  final HttpClient? _client;
  final String? Function() _proxy;
  final _activeRequests = <void Function()>{};
  bool _closed = false;

  static const Duration searchTimeout = Duration(seconds: 30);

  /// 单集弹幕可达 4 万条 / 4 MB，Serverless 冷启动 + 源站实抓实测 11–44 s。
  static const Duration commentTimeout = Duration(seconds: 90);

  static HttpClient _defaultClient(String? Function() proxy) {
    return HttpClientFactory.createHttpClient(
      connectionTimeout: const Duration(seconds: 12),
      userAgent: 'xiugou-tv',
      proxy: proxy,
    );
  }

  /// 按片名 + 集名搜索候选（已按匹配度排序）。
  Future<List<DanmakuCandidate>> search(String name, String episode,
      {DanmakuCancelToken? cancel}) =>
      _bilibili ? _searchBilibili(name, cancel) : _searchByProtocol(
        fongmi: () => _search({'name': name, 'episode': episode}, cancel),
        dandanplay: () => _searchDandanplay(name, cancel),
        cancel: cancel,
      );

  /// 只按关键词（片名）搜索候选：播放页「搜索弹幕」拿当前片名当关键词，
  /// 服务端会把该片各集的候选一起返回（实测 `?name=醉梦` 可用）。
  Future<List<DanmakuCandidate>> searchKeyword(String keyword,
          {DanmakuCancelToken? cancel}) =>
      _bilibili ? _searchBilibili(keyword, cancel) : _searchByProtocol(
        fongmi: () => _search({'name': keyword}, cancel),
        dandanplay: () => _searchDandanplay(keyword, cancel),
        cancel: cancel,
      );

  Future<List<DanmakuCandidate>> _searchBilibili(
      String keyword, DanmakuCancelToken? cancel) async {
    try {
      return await _bili.search(keyword, (uri) => _get(uri, const Duration(seconds: 8), cancel));
    } on FormatException {
      throw const DanmakuException('哔哩哔哩番剧数据不可用');
    }
  }

  /// 按配置的协议方言选路：内置接口固定 FongMi；自定义接口可选弹弹play V2 或自动识别。
  ///
  /// 自动识别只看「服务端认不认」：FongMi 请求被拒（自部署实例常回 404）时，
  /// 再用弹弹play V2 重试一次。
  Future<List<DanmakuCandidate>> _searchByProtocol({
    required Future<List<DanmakuCandidate>> Function() fongmi,
    required Future<List<DanmakuCandidate>> Function() dandanplay,
    DanmakuCancelToken? cancel,
  }) async {
    if (_source != DanmakuSource.custom) return fongmi();
    switch (_protocol) {
      case DanmakuProtocol.fongmi:
        return fongmi();
      case DanmakuProtocol.dandanplay:
        return dandanplay();
      case DanmakuProtocol.auto:
        try {
          return await fongmi();
        } on DanmakuException catch (error) {
          if (error.message == '已取消' || (cancel?.isCancelled ?? false)) rethrow;
          return dandanplay();
        }
    }
  }

  /// 弹弹play V2「站点协议」：`search?keyword=` → `bangumi/<animeId>` → `comment/<episodeId>`。
  ///
  /// 这个协议没有「片名 + 集号」一次到位的接口（`/api/v2/search/episodes` 依赖弹弹play
  /// 自己的弹幕库，自部署实例通常返回空），所以先搜作品、再取分集，把整部剧的分集
  /// 都交给 [DanmakuMatcher] 按集号挑。
  Future<List<DanmakuCandidate>> _searchDandanplay(
      String keyword, DanmakuCancelToken? cancel) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const [];
    final searchUri = Uri.tryParse('$_base/api/v2/search');
    if (searchUri == null) throw const DanmakuException('未配置弹幕服务');
    final body = await _get(
      searchUri.replace(queryParameters: {'keyword': trimmed}),
      searchTimeout,
      cancel,
    );
    final animes = _parseDandanplayAnimes(body);
    final out = <DanmakuCandidate>[];
    String? firstError;
    for (final anime in animes.take(_dandanplayAnimeLimit)) {
      if (cancel?.isCancelled ?? false) throw const DanmakuException('已取消');
      try {
        if (anime.episodes != null && anime.episodes!.isNotEmpty) {
          out.addAll(_episodeCandidates(anime.title, anime.episodes!));
          if (out.length >= _dandanplayCandidateLimit) break;
          continue;
        }
        final detailUri = Uri.tryParse('$_base/api/v2/bangumi/${anime.id}');
        if (detailUri == null) continue;
        final detail = await _get(detailUri, searchTimeout, cancel);
        out.addAll(_parseDandanplayEpisodes(anime.title, detail));
        if (out.length >= _dandanplayCandidateLimit) break;
      } on DanmakuException catch (error) {
        if (error.message == '已取消') rethrow;
        firstError ??= error.message;
      }
    }
    // 全部作品都取不到分集：把服务端的错误抛出去（而不是伪装成「无弹幕」）。
    if (out.isEmpty && firstError != null) throw DanmakuException(firstError);
    return out.length > _dandanplayCandidateLimit
        ? out.sublist(0, _dandanplayCandidateLimit)
        : out;
  }

  /// 一次搜索最多取几个作品：整部剧动辄 40+ 集，三个作品足够覆盖重名 / 重拍版。
  static const int _dandanplayAnimeLimit = 3;
  static const int _dandanplayCandidateLimit = 400;

  /// `{"animes":[{"animeId":1,"animeTitle":"…"}]}` → 作品列表（忽略无法解析的项）。
  static List<({int id, String title, List? episodes})> _parseDandanplayAnimes(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const DanmakuException('弹幕搜索响应格式错误');
    }
    if (decoded is! Map) throw const DanmakuException('弹幕搜索响应格式错误');
    _checkDandanplaySuccess(decoded);
    final animes = decoded['animes'];
    if (animes is! List) throw const DanmakuException('弹幕搜索响应格式错误');
    final out = <({int id, String title, List? episodes})>[];
    for (final item in animes) {
      if (item is! Map) continue;
      final id = item['animeId'];
      final parsed = id is int ? id : int.tryParse('${id ?? ''}');
      final title = item['animeTitle']?.toString().trim() ?? '';
      if (parsed == null || title.isEmpty) continue;
      out.add((id: parsed, title: title, episodes:
          item['episodes'] is List ? item['episodes'] as List : null));
    }
    if (animes.isNotEmpty && out.isEmpty) {
      throw const DanmakuException('弹幕搜索响应格式错误');
    }
    return out;
  }

  static void _checkDandanplaySuccess(Map decoded) {
    final code = decoded['errorCode'];
    if (code == 429) throw const DanmakuException('弹幕接口达到调用限额，请稍后重试');
    if (decoded['success'] == false || (code != null && code != 0 && code != '0')) {
      throw const DanmakuException('弹幕服务返回失败');
    }
  }

  /// `{"bangumi":{"episodes":[{"episodeId":1,"episodeTitle":"…第1集"}]}}` → 候选。
  ///
  /// 候选名固定成「作品名 - 分集名」：[DanmakuMatcher.parseCandidate] 按 ` - ` 切出片名，
  /// 分集名里的「第 N 集」再用于对集号。
  List<DanmakuCandidate> _parseDandanplayEpisodes(String animeTitle, String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const DanmakuException('弹幕分集响应格式错误');
    }
    if (decoded is! Map) throw const DanmakuException('弹幕分集响应格式错误');
    _checkDandanplaySuccess(decoded);
    final bangumi = decoded['bangumi'];
    final episodes = bangumi is Map ? bangumi['episodes'] : null;
    if (episodes is! List) throw const DanmakuException('弹幕分集响应格式错误');
    return _episodeCandidates(animeTitle, episodes);
  }

  List<DanmakuCandidate> _episodeCandidates(String animeTitle, List episodes) {
    final out = <DanmakuCandidate>[];
    for (final item in episodes) {
      if (item is! Map) continue;
      final id = item['episodeId'];
      final parsed = id is int ? id : int.tryParse('${id ?? ''}');
      if (parsed == null) continue;
      var episodeTitle = item['episodeTitle']?.toString().trim() ?? '';
      {
        final number = int.tryParse('${item['episodeNumber']}');
        if (number != null && number > 0 &&
            !RegExp(r'第\s*\d+\s*[集话話]').hasMatch(episodeTitle)) {
          episodeTitle = '第$number集 $episodeTitle'.trim();
        }
      }
      out.add(DanmakuCandidate(
        name: episodeTitle.isEmpty ? animeTitle : '$animeTitle - $episodeTitle',
        url: '$_base/api/v2/comment/$parsed',
      ));
    }
    if (episodes.isNotEmpty && out.isEmpty) {
      throw const DanmakuException('弹幕分集响应格式错误');
    }
    return out;
  }

  Future<List<DanmakuCandidate>> _search(
      Map<String, String> queryParameters, DanmakuCancelToken? cancel) async {
    if (_site) {
      final template = _base.contains('{name}') || _base.contains('{episode}');
      final url = _base.replaceAll('{name}', Uri.encodeComponent(queryParameters['name'] ?? ''))
          .replaceAll('{episode}', Uri.encodeComponent(queryParameters['episode'] ?? ''));
      final uri = Uri.tryParse(url);
      if (uri == null) throw const DanmakuException('站源弹幕接口无效');
      final body = await _get(uri, const Duration(seconds: 8), cancel,
          form: template ? null : queryParameters);
      try {
        return DanmakuCandidate.listFromJson(jsonDecode(body), strict: true);
      } on FormatException {
        throw const DanmakuException('站源弹幕搜索响应格式错误');
      }
    }
    final endpoint = Uri.tryParse('$_base/danmaku');
    if (endpoint == null) throw const DanmakuException('未配置弹幕服务');
    final uri = endpoint.replace(queryParameters: queryParameters);
    final body = await _get(uri, _source.endpoint.isEmpty ? searchTimeout : const Duration(seconds: 8), cancel);
    try {
      return DanmakuCandidate.listFromJson(jsonDecode(body), strict: true);
    } on FormatException {
      throw const DanmakuException('弹幕搜索响应格式错误');
    }
  }

  /// 取某个候选的弹幕原始 JSON 文本（交给缓存层落盘，再由 [DanmakuTrack] 解析）。
  Future<String> fetchComments(DanmakuCandidate candidate, {DanmakuCancelToken? cancel}) async {
    try {
      return await _get(Uri.parse((_site || _bilibili) ? candidate.url : candidate.jsonUrl), commentTimeout, cancel);
    } on FormatException {
      throw const DanmakuException('弹幕取数地址无效');
    }
  }

  Future<String> _get(Uri uri, Duration timeout, DanmakuCancelToken? cancel, {Map<String,String>? form}) async {
    if (_closed || (cancel?.isCancelled ?? false)) throw const DanmakuException('已取消');
    if (!_site && !_isHttpBase(_base)) throw const DanmakuException('未配置弹幕服务');
    if (!(uri.isScheme('http') || uri.isScheme('https')) || uri.host.isEmpty) {
      throw const DanmakuException('弹幕请求地址无效');
    }

    // 每个线上请求独占客户端：getUrl 还未交出 request 时也能取消连接，且不会中断另一个操作。
    final client = _client ?? _defaultClient(_proxy);
    final cancelled = Completer<String>();
    HttpClientRequest? request;
    StreamIterator<List<int>>? chunks;
    var interrupted = false;
    void abort() {
      if (interrupted) return;
      interrupted = true;
      if (_client == null) client.close(force: true);
      request?.done.ignore();
      request?.abort();
      chunks?.cancel().ignore();
    }

    void cancelRequest() {
      if (interrupted) return;
      abort();
      cancelled.completeError(const DanmakuException('已取消'));
    }

    Future<String> readResponse() async {
      if (interrupted) throw const DanmakuException('已取消');
      final req = request = await client.openUrl(form == null ? 'GET' : 'POST', uri);
      if (interrupted) {
        req.done.ignore();
        req.abort();
        throw const DanmakuException('已取消');
      }
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (_bilibili) _bili.prepare(req);
      if (form != null) {
        req.headers.contentType = ContentType('application','x-www-form-urlencoded',charset:'utf-8');
        req.write(Uri(queryParameters: form).query);
      }
      final response = await req.close();
      if (interrupted || response.statusCode != HttpStatus.ok) {
        response.listen(null).cancel().ignore();
        if (interrupted) throw const DanmakuException('已取消');
        throw DanmakuException('弹幕服务返回 ${response.statusCode}');
      }

      final iterator = chunks = StreamIterator<List<int>>(response);
      final bytes = BytesBuilder(copy:false);
      while (await iterator.moveNext()) {
        if (bytes.length + iterator.current.length > 32 * 1024 * 1024) {
          abort();
          throw const DanmakuException('弹幕响应过大');
        }
        bytes.add(iterator.current);
      }
      if (interrupted) throw const DanmakuException('已取消');
      if (_bilibili && uri.path == BilibiliClient.commentsPath) {
        return BilibiliClient.decodeComments(bytes.takeBytes());
      }
      return utf8.decode(bytes.takeBytes());
    }

    _activeRequests.add(cancelRequest);
    final unsubscribe = cancel?.onCancel(cancelRequest);
    try {
      final result = Future.any<String>([cancelled.future, readResponse()]);
      return await result.timeout(timeout, onTimeout: () {
        abort();
        throw const DanmakuException('弹幕服务超时');
      });
    } on DanmakuException {
      rethrow;
    } on TimeoutException {
      throw const DanmakuException('弹幕服务超时');
    } on FormatException {
      throw const DanmakuException('弹幕响应编码错误');
    } on HttpException {
      if (interrupted) throw const DanmakuException('已取消');
      throw const DanmakuException('弹幕服务 HTTP 请求失败');
    } catch (_) {
      if (cancel?.isCancelled ?? false) throw const DanmakuException('已取消');
      throw const DanmakuException('弹幕服务不可达');
    } finally {
      unsubscribe?.call();
      _activeRequests.remove(cancelRequest);
      abort();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final cancel in _activeRequests.toList()) {
      cancel();
    }
    _client?.close(force: true);
  }

  /// Uses the asynchronously refreshed Windows proxy snapshot; request callbacks never spawn processes.
  static String? systemProxy() =>
      parseProxyServer(WindowsManualProxy.cachedServer() ?? '');

  /// `127.0.0.1:7890` / `http=127.0.0.1:7890;https=127.0.0.1:7891` / `http://h:p` → `host:port`。
  static String? parseProxyServer(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return null;
    if (value.contains('=')) {
      final entries = <String, String>{};
      for (final part in value.split(';')) {
        final i = part.indexOf('=');
        if (i > 0) entries[part.substring(0, i).trim().toLowerCase()] = part.substring(i + 1).trim();
      }
      value = entries['https'] ?? entries['http'] ?? '';
      if (value.isEmpty) return null;
    }
    value = value.replaceFirst(RegExp(r'^[a-z]+://', caseSensitive: false), '');
    if (value.endsWith('/')) value = value.substring(0, value.length - 1);
    return RegExp(r'^[^\s:/]+:\d+$').hasMatch(value) ? value : null;
  }
}
