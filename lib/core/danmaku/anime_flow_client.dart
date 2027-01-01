import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../config/app_env.dart';

/// AnimeFlow's v1 episode catalogue. Keep its client configuration separate
/// from FongMi, custom endpoints, and the user's AnimeFlow login.
abstract final class AnimeFlowClient {
  static const origin = 'https://ligg.top';
  static const prefix = '/api/v1/danmaku';
  static String get _id => AppEnv.get('ANIME_FLOW_APP_ID');
  static String get _secret => AppEnv.get('ANIME_FLOW_SECRET');
  static bool get configured => _id.isNotEmpty && _secret.isNotEmpty;
  static Duration _skew = Duration.zero;

  static void prepare(HttpClientRequest request) {
    final uri = request.uri;
    if (!configured ||
        uri.origin != origin ||
        !uri.path.startsWith('$prefix/')) {
      throw const FormatException('AnimeFlow 服务配置无效');
    }
    request.followRedirects = false;
    final timestamp = DateTime.now().add(_skew).millisecondsSinceEpoch ~/ 1000;
    final data = '$_id$timestamp${uri.path}$_secret';
    final version = AppEnv.get('ANIME_FLOW_VERSION');
    request.headers
      ..set(
        HttpHeaders.userAgentHeader,
        'AnimeFlow/${version.isEmpty ? 'unknown' : version} (XTV; ${Platform.operatingSystem}; zh-CN)',
      )
      ..set('X-Auth', '1')
      ..set('X-AppId', _id)
      ..set('X-Timestamp', '$timestamp')
      ..set(
        'X-Signature',
        base64Encode(sha256.convert(utf8.encode(data)).bytes),
      );
  }

  static bool syncClock(DateTime? date) {
    if (date == null) return false;
    final delta = date.difference(DateTime.now());
    if (delta.abs() > const Duration(hours: 12) ||
        (delta - _skew).abs() < const Duration(seconds: 5)) {
      return false;
    }
    _skew = delta;
    return true;
  }

  static String unwrap(String body) {
    final result = jsonDecode(body);
    if (result is! Map) throw const FormatException('AnimeFlow 数据格式错误');
    if (result['code'] != 200) {
      throw FormatException(switch (result['code']) {
        401 || 403 => 'AnimeFlow 服务未授权',
        429 => 'AnimeFlow 服务配额已用完，请稍后重试',
        500 => 'AnimeFlow 服务器繁忙，请稍后再试',
        _ => 'AnimeFlow 服务返回失败',
      });
    }
    final data = result['data'];
    if (data == null) return '{}';
    if (data is! Map) throw const FormatException('AnimeFlow 数据格式错误');
    if (data['errorCode'] == 429) {
      throw const FormatException('AnimeFlow 服务配额已用完，请稍后重试');
    }
    if (data['success'] == false) throw const FormatException('AnimeFlow 取数失败');
    return jsonEncode(data);
  }
}
