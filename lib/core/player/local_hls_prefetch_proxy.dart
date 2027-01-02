import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../net/http_client_factory.dart';

/// Pure-Dart loopback HLS prefetch proxy shared across Windows, macOS, and Android.
///
/// Replaces FFmpeg/libmpv's single-threaded serial HLS segment fetcher with a
/// bounded multi-connection HTTP(S) prefetch pool (6 concurrent connections,
/// 8 segments lookahead, automatic retry on TLS/EOF hiccups, keep-alive pooling)
/// while inheriting app-level proxy routing and DoH from [HttpClientFactory].
class LocalHlsPrefetchProxy {
  LocalHlsPrefetchProxy({
    this.maxConcurrent = 6,
    this.prefetchAhead = 8,
    int? maxCacheBytes,
    this.httpClientFactory,
  }) : maxCacheBytes =
           maxCacheBytes ??
           (Platform.isAndroid ? 32 * 1024 * 1024 : 48 * 1024 * 1024);

  final int maxConcurrent;
  final int prefetchAhead;
  final int maxCacheBytes;
  final HttpClient Function()? httpClientFactory;

  HttpServer? _server;
  Future<void>? _starting;
  HttpClient? _client;
  bool _disposed = false;
  int _tokenSeq = 0;

  final Map<String, _ProxySession> _sessions = {};
  final Queue<({int ms, int bytes})> _speedSamples = Queue();
  int _speedWindowBytes = 0;
  static const int _speedWindowMs = 1500;

  static bool isCandidate(String? url) {
    if (url == null) return false;
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
      return false;
    }
    final path = uri.path.toLowerCase();
    return path.endsWith('.m3u8') ||
        path.endsWith('.m3u') ||
        path.contains('m3u8');
  }

  /// Registers a remote HLS VOD URL and returns the loopback playlist URL.
  Future<({String sessionId, Uri localUri})> register(
    String url, {
    Map<String, String>? headers,
  }) async {
    if (_disposed) {
      throw StateError('LocalHlsPrefetchProxy has been disposed');
    }
    await _ensureStarted();
    final server = _server!;
    final id = '${++_tokenSeq}-${DateTime.now().microsecondsSinceEpoch}';
    final session = _ProxySession(
      id: id,
      originUrl: Uri.parse(url.trim()),
      headers: _sanitizeRequestHeaders(headers),
      port: server.port,
      proxy: this,
    );
    _sessions[id] = session;
    return (
      sessionId: id,
      localUri: Uri.parse('http://127.0.0.1:${server.port}/s/$id/playlist.m3u8'),
    );
  }

  void closeSession(String? sessionId) {
    if (sessionId == null) return;
    final session = _sessions.remove(sessionId);
    session?.close();
    if (_sessions.isEmpty) {
      _speedSamples.clear();
      _speedWindowBytes = 0;
    }
  }

  /// Aggregated real upstream download throughput in bytes/sec across all
  /// concurrent segment connections over the last 1.5 seconds.
  double get currentBytesPerSecond {
    final now = DateTime.now().millisecondsSinceEpoch;
    _pruneSpeedSamples(now);
    if (_speedSamples.isEmpty || _speedWindowBytes <= 0) return 0;
    final spanMs = math.max(500, now - _speedSamples.first.ms);
    return _speedWindowBytes * 1000.0 / spanMs;
  }

  void _recordBytes(int count) {
    if (count <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _speedSamples.addLast((ms: now, bytes: count));
    _speedWindowBytes += count;
    _pruneSpeedSamples(now);
  }

  void _pruneSpeedSamples(int nowMs) {
    final cutoff = nowMs - _speedWindowMs;
    while (_speedSamples.isNotEmpty && _speedSamples.first.ms < cutoff) {
      _speedWindowBytes -= _speedSamples.removeFirst().bytes;
    }
    if (_speedWindowBytes < 0) _speedWindowBytes = 0;
  }

  Future<void> _ensureStarted() {
    if (_server != null) return Future<void>.value();
    return _starting ??= () async {
      final client = httpClientFactory != null
          ? httpClientFactory!()
          : HttpClientFactory.createHttpClient();
      client.maxConnectionsPerHost = math.max(8, maxConcurrent + 2);
      client.idleTimeout = const Duration(seconds: 15);
      client.connectionTimeout = const Duration(seconds: 12);
      client.autoUncompress = false;
      _client = client;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen(
        _handleRequest,
        onError: (_) {},
        cancelOnError: false,
      );
    }();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final session in _sessions.values.toList()) {
      session.close();
    }
    _sessions.clear();
    _speedSamples.clear();
    _speedWindowBytes = 0;
    final server = _server;
    _server = null;
    final client = _client;
    _client = null;
    client?.close(force: true);
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      final segments = request.uri.pathSegments;
      if (segments.length < 3 || segments[0] != 's') {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final session = _sessions[segments[1]];
      if (session == null || session.closed) {
        response.statusCode = HttpStatus.gone;
        await response.close();
        return;
      }

      final kind = segments[2];
      if (kind == 'playlist.m3u8') {
        await _servePlaylist(session, session.originUrl, response);
      } else if (kind == 'sub' && segments.length >= 4) {
        final subKey = segments[3].replaceAll(RegExp(r'\.m3u8$'), '');
        final target = session.subPlaylists[subKey];
        if (target == null) {
          response.statusCode = HttpStatus.notFound;
          await response.close();
          return;
        }
        await _servePlaylist(session, target, response);
      } else if (kind == 'asset' && segments.length >= 4) {
        final assetKey = segments[3].split('.').first;
        final target = session.assets[assetKey];
        if (target == null) {
          response.statusCode = HttpStatus.notFound;
          await response.close();
          return;
        }
        final bytes = await session.fetchAsset(assetKey, target);
        if (session.closed) {
          response.statusCode = HttpStatus.gone;
          await response.close();
          return;
        }
        response.statusCode = HttpStatus.ok;
        response.headers.contentType = ContentType.binary;
        _writeBytesOrRange(request, response, bytes);
        await response.close();
      } else if (kind == 'seg' && segments.length >= 5) {
        final playlistId = segments[3];
        final indexRaw = segments[4].split('.').first;
        final index = int.tryParse(indexRaw);
        final playlist = session.playlists[playlistId];
        if (playlist == null ||
            index == null ||
            index < 0 ||
            index >= playlist.segments.length) {
          response.statusCode = HttpStatus.notFound;
          await response.close();
          return;
        }
        final bytes = await session.getSegment(playlist, index);
        if (session.closed) {
          response.statusCode = HttpStatus.gone;
          await response.close();
          return;
        }
        response.headers.contentType = ContentType('video', 'mp2t');
        _writeBytesOrRange(request, response, bytes);
        await response.close();
      } else {
        response.statusCode = HttpStatus.notFound;
        await response.close();
      }
    } catch (_) {
      try {
        response.statusCode = HttpStatus.badGateway;
        await response.close();
      } catch (_) {}
    }
  }

  void _writeBytesOrRange(
    HttpRequest request,
    HttpResponse response,
    Uint8List bytes,
  ) {
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(rangeHeader.trim());
      if (match != null && bytes.isNotEmpty) {
        final startStr = match.group(1)!;
        final endStr = match.group(2)!;
        int start = startStr.isEmpty ? 0 : int.parse(startStr);
        int end = endStr.isEmpty ? bytes.length - 1 : int.parse(endStr);
        if (start >= bytes.length) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */${bytes.length}',
          );
          return;
        }
        end = math.min(end, bytes.length - 1);
        final slice = Uint8List.sublistView(bytes, start, end + 1);
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${bytes.length}',
        );
        response.headers.contentLength = slice.length;
        response.add(slice);
        return;
      }
    }
    response.statusCode = HttpStatus.ok;
    response.headers.contentLength = bytes.length;
    response.add(bytes);
  }

  Future<void> _servePlaylist(
    _ProxySession session,
    Uri url,
    HttpResponse response,
  ) async {
    final fetched = await _fetchBytesWithRetry(
      url,
      headers: session.headers,
      isClosed: () => session.closed || _disposed,
      recordSpeed: false,
      allowCompressedText: true,
    );
    if (session.closed || _disposed) {
      response.statusCode = HttpStatus.gone;
      await response.close();
      return;
    }
    var text = utf8.decode(fetched.bytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final trimmed = text.trimLeft();
    if (!trimmed.startsWith('#EXTM3U')) {
      // Not an HLS playlist (e.g. unexpected MP4 or HTML redirect): let mpv handle upstream.
      response.statusCode = HttpStatus.found;
      response.headers.set(HttpHeaders.locationHeader, fetched.effectiveUri.toString());
      await response.close();
      return;
    }

    final rewritten = session.rewritePlaylist(
      text,
      baseUri: fetched.effectiveUri,
    );
    final encoded = utf8.encode(rewritten.body);
    response.statusCode = HttpStatus.ok;
    response.headers.contentType =
        ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8');
    response.headers.contentLength = encoded.length;
    response.add(encoded);
    await response.close();

    final playlist = rewritten.playlist;
    if (playlist != null) {
      session.schedulePrefetch(playlist, 0);
    }
  }

  Future<({Uint8List bytes, Uri effectiveUri})> _fetchBytesWithRetry(
    Uri url, {
    required Map<String, String> headers,
    required bool Function() isClosed,
    required bool recordSpeed,
    bool allowCompressedText = false,
  }) async {
    const backoffs = [Duration(milliseconds: 150), Duration(milliseconds: 400)];
    Object? lastError;
    for (var attempt = 0; attempt <= backoffs.length; attempt++) {
      if (isClosed()) throw const _SessionClosedException();
      try {
        final client = _client;
        if (client == null) throw const _SessionClosedException();
        final req = await client.getUrl(url);
        req.followRedirects = true;
        req.maxRedirects = 8;
        headers.forEach(req.headers.set);
        if (!allowCompressedText) {
          req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        }
        final res = await req.close();
        if (res.statusCode >= 500 || res.statusCode == HttpStatus.tooManyRequests) {
          await res.drain<void>();
          throw HttpException('HTTP ${res.statusCode}', uri: url);
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          await res.drain<void>();
          throw HttpException('HTTP ${res.statusCode}', uri: url);
        }
        final builder = BytesBuilder(copy: false);
        await for (final chunk in res) {
          if (isClosed()) throw const _SessionClosedException();
          builder.add(chunk);
          if (recordSpeed) _recordBytes(chunk.length);
        }
        var data = builder.takeBytes();
        if (allowCompressedText) {
          final enc = res.headers
              .value(HttpHeaders.contentEncodingHeader)
              ?.toLowerCase();
          if (enc == 'gzip') {
            data = Uint8List.fromList(gzip.decode(data));
          } else if (enc == 'deflate') {
            data = Uint8List.fromList(zlib.decode(data));
          }
        }
        final effectiveUri = res.redirects.isEmpty
            ? url
            : _resolveRedirect(url, res.redirects);
        return (bytes: data, effectiveUri: effectiveUri);
      } on _SessionClosedException {
        rethrow;
      } catch (error) {
        lastError = error;
        if (attempt >= backoffs.length || isClosed()) break;
        await Future<void>.delayed(backoffs[attempt]);
      }
    }
    throw lastError ?? HttpException('Failed to fetch $url', uri: url);
  }

  static Uri _resolveRedirect(Uri initial, List<RedirectInfo> redirects) {
    var current = initial;
    for (final info in redirects) {
      current = current.resolveUri(info.location);
    }
    return current;
  }

  static Map<String, String> _sanitizeRequestHeaders(
    Map<String, String>? headers,
  ) {
    final result = <String, String>{};
    if (headers == null) return result;
    const blocked = {
      'host',
      'connection',
      'content-length',
      'accept-encoding',
      'transfer-encoding',
    };
    headers.forEach((key, value) {
      final lower = key.trim().toLowerCase();
      if (lower.isEmpty || blocked.contains(lower)) return;
      result[key.trim()] = value;
    });
    return result;
  }
}

class _SessionClosedException implements Exception {
  const _SessionClosedException();
}

class _PrefetchPlaylist {
  _PrefetchPlaylist(this.id, this.segments);

  final String id;
  final List<Uri> segments;
  final Map<int, Uint8List> cache = {};
  final Map<int, Future<Uint8List>> inFlight = {};
  final Queue<int> queue = Queue();
  int playhead = 0;
  int activeWorkers = 0;
  int cachedBytes = 0;

  void clear() {
    cache.clear();
    inFlight.clear();
    queue.clear();
    cachedBytes = 0;
  }
}

class _ProxySession {
  _ProxySession({
    required this.id,
    required this.originUrl,
    required this.headers,
    required this.port,
    required this.proxy,
  });

  final String id;
  final Uri originUrl;
  final Map<String, String> headers;
  final int port;
  final LocalHlsPrefetchProxy proxy;

  bool closed = false;
  int _seq = 0;
  final Map<String, Uri> subPlaylists = {};
  final Map<String, Uri> assets = {};
  final Map<String, Uint8List> _assetCache = {};
  final Map<String, Future<Uint8List>> _assetInFlight = {};
  final Map<String, _PrefetchPlaylist> playlists = {};

  String get _origin => 'http://127.0.0.1:$port/s/$id';

  static final _uriAttrPattern = RegExp(r'URI="([^"]+)"');

  ({String body, _PrefetchPlaylist? playlist}) rewritePlaylist(
    String rawText, {
    required Uri baseUri,
  }) {
    final isMaster = rawText.contains('#EXT-X-STREAM-INF');
    final hasByteRange = rawText.contains('#EXT-X-BYTERANGE');
    final lines = rawText.split(RegExp(r'\r?\n'));
    final out = <String>[];
    final segments = <Uri>[];
    final playlistId = '${++_seq}';
    var expectStreamInfUri = false;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        out.add('');
        continue;
      }
      if (line.startsWith('#')) {
        if (line.startsWith('#EXT-X-STREAM-INF')) {
          expectStreamInfUri = true;
          out.add(rawLine);
          continue;
        }
        if (line.startsWith('#EXT-X-KEY') || line.startsWith('#EXT-X-MAP')) {
          final isMap = line.startsWith('#EXT-X-MAP');
          final rewritten = line.replaceAllMapped(_uriAttrPattern, (m) {
            final resolved = baseUri.resolve(m.group(1)!);
            final assetId = '${++_seq}';
            assets[assetId] = resolved;
            final ext = isMap ? '.mp4' : '.key';
            return 'URI="$_origin/asset/$assetId$ext"';
          });
          out.add(rewritten);
          continue;
        }
        if (isMaster && line.startsWith('#EXT-X-MEDIA')) {
          final rewritten = line.replaceAllMapped(_uriAttrPattern, (m) {
            final resolved = baseUri.resolve(m.group(1)!);
            final subId = '${++_seq}';
            subPlaylists[subId] = resolved;
            return 'URI="$_origin/sub/$subId.m3u8"';
          });
          out.add(rewritten);
          continue;
        }
        out.add(rawLine);
        continue;
      }

      final resolved = baseUri.resolve(line);
      if (isMaster && expectStreamInfUri) {
        expectStreamInfUri = false;
        final subId = '${++_seq}';
        subPlaylists[subId] = resolved;
        out.add('$_origin/sub/$subId.m3u8');
        continue;
      }
      if (hasByteRange) {
        // Preserve absolute URI so libmpv can issue byte-range requests directly.
        out.add(resolved.toString());
        continue;
      }
      final segIndex = segments.length;
      segments.add(resolved);
      out.add('$_origin/seg/$playlistId/$segIndex.ts');
    }

    _PrefetchPlaylist? playlist;
    if (!isMaster && !hasByteRange && segments.isNotEmpty) {
      playlist = _PrefetchPlaylist(playlistId, segments);
      playlists[playlistId] = playlist;
    }
    return (body: out.join('\n'), playlist: playlist);
  }

  Future<Uint8List> fetchAsset(String key, Uri target) {
    final cached = _assetCache[key];
    if (cached != null) return Future<Uint8List>.value(cached);
    final pending = _assetInFlight[key];
    if (pending != null) return pending;
    final future = () async {
      try {
        final fetched = await proxy._fetchBytesWithRetry(
          target,
          headers: headers,
          isClosed: () => closed || proxy._disposed,
          recordSpeed: true,
        );
        if (!closed) _assetCache[key] = fetched.bytes;
        return fetched.bytes;
      } finally {
        _assetInFlight.remove(key);
      }
    }();
    _assetInFlight[key] = future;
    return future;
  }

  Future<Uint8List> getSegment(_PrefetchPlaylist playlist, int index) {
    playlist.playhead = index;
    final cached = playlist.cache[index];
    if (cached != null) {
      schedulePrefetch(playlist, index);
      return Future<Uint8List>.value(cached);
    }
    final inFlight = playlist.inFlight[index];
    if (inFlight != null) {
      schedulePrefetch(playlist, index);
      return inFlight;
    }
    // Requested segment starts immediately (bypasses queue on seeks).
    final future = _downloadSegment(playlist, index);
    schedulePrefetch(playlist, index);
    return future;
  }

  void schedulePrefetch(_PrefetchPlaylist playlist, int fromIndex) {
    if (closed || proxy._disposed) return;
    playlist.playhead = fromIndex;
    playlist.queue.clear();
    final end = math.min(
      playlist.segments.length,
      fromIndex + proxy.prefetchAhead,
    );
    for (var i = fromIndex; i < end; i++) {
      if (!playlist.cache.containsKey(i) &&
          !playlist.inFlight.containsKey(i)) {
        playlist.queue.addLast(i);
      }
    }
    while (playlist.activeWorkers < proxy.maxConcurrent &&
        playlist.queue.isNotEmpty) {
      final next = playlist.queue.removeFirst();
      if (playlist.cache.containsKey(next) ||
          playlist.inFlight.containsKey(next)) {
        continue;
      }
      unawaited(
        _downloadSegment(playlist, next).catchError((Object _) => Uint8List(0)),
      );
    }
  }

  Future<Uint8List> _downloadSegment(_PrefetchPlaylist playlist, int index) {
    final existing = playlist.inFlight[index];
    if (existing != null) return existing;
    playlist.activeWorkers++;
    final future = () async {
      try {
        final fetched = await proxy._fetchBytesWithRetry(
          playlist.segments[index],
          headers: headers,
          isClosed: () => closed || proxy._disposed,
          recordSpeed: true,
        );
        if (!closed && !proxy._disposed) {
          playlist.cache[index] = fetched.bytes;
          playlist.cachedBytes += fetched.bytes.length;
          _evictIfNeeded(playlist);
        }
        return fetched.bytes;
      } finally {
        playlist.inFlight.remove(index);
        playlist.activeWorkers--;
        if (!closed && !proxy._disposed) {
          _pumpQueue(playlist);
        }
      }
    }();
    playlist.inFlight[index] = future;
    return future;
  }

  void _pumpQueue(_PrefetchPlaylist playlist) {
    while (playlist.activeWorkers < proxy.maxConcurrent &&
        playlist.queue.isNotEmpty) {
      final next = playlist.queue.removeFirst();
      if (playlist.cache.containsKey(next) ||
          playlist.inFlight.containsKey(next)) {
        continue;
      }
      if (next < playlist.playhead - 1 ||
          next >= playlist.playhead + proxy.prefetchAhead) {
        continue;
      }
      unawaited(
        _downloadSegment(playlist, next).catchError((Object _) => Uint8List(0)),
      );
    }
  }

  void _evictIfNeeded(_PrefetchPlaylist playlist) {
    if (playlist.cachedBytes <= proxy.maxCacheBytes) return;
    final keys = playlist.cache.keys.toList()..sort();
    // 1. Evict segments already behind the playhead first.
    for (final key in keys) {
      if (playlist.cachedBytes <= proxy.maxCacheBytes) return;
      if (key < playlist.playhead - 1) {
        final removed = playlist.cache.remove(key);
        if (removed != null) playlist.cachedBytes -= removed.length;
      }
    }
    // 2. If still over budget, evict farthest future segments.
    for (final key in keys.reversed) {
      if (playlist.cachedBytes <= proxy.maxCacheBytes) return;
      if (key > playlist.playhead + 1) {
        final removed = playlist.cache.remove(key);
        if (removed != null) playlist.cachedBytes -= removed.length;
      }
    }
  }

  void close() {
    if (closed) return;
    closed = true;
    subPlaylists.clear();
    assets.clear();
    _assetCache.clear();
    _assetInFlight.clear();
    for (final playlist in playlists.values) {
      playlist.clear();
    }
    playlists.clear();
  }
}
