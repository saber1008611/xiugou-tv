import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiugou_tv/core/player/local_hls_prefetch_proxy.dart';

void main() {
  test('isCandidate matches remote HLS URLs and skips loopback/non-HLS', () {
    expect(
      LocalHlsPrefetchProxy.isCandidate('https://cdn.example.com/a/index.m3u8?t=1'),
      isTrue,
    );
    expect(
      LocalHlsPrefetchProxy.isCandidate('https://cdn.example.com/hls/m3u8/stream'),
      isTrue,
    );
    expect(
      LocalHlsPrefetchProxy.isCandidate('http://127.0.0.1:8080/index.m3u8'),
      isFalse,
    );
    expect(
      LocalHlsPrefetchProxy.isCandidate('https://cdn.example.com/video.mp4'),
      isFalse,
    );
  });

  test('rewrites master/media playlists, caches key once, prefetches concurrently, handles seek/eviction/Range', () async {
    var keyHits = 0;
    var mapHits = 0;
    final segHits = <int, int>{};
    final segPayload = Uint8List.fromList(List.filled(64 * 1024, 0x42));
    final keyPayload = Uint8List.fromList(List.filled(16, 0x11));
    final mapPayload = Uint8List.fromList(List.filled(1024, 0x22));
    var maxActiveSegs = 0;
    var activeSegs = 0;

    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));

    upstream.listen((req) async {
      final path = req.uri.path;
      if (path == '/master.m3u8') {
        req.response.write(
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2000000\n'
          '/sub/media.m3u8\n',
        );
        await req.response.close();
        return;
      }
      if (path == '/sub/media.m3u8') {
        final buf = StringBuffer()
          ..writeln('#EXTM3U')
          ..writeln('#EXT-X-TARGETDURATION:6')
          ..writeln('#EXT-X-KEY:METHOD=AES-128,URI="/keys/k.woff"')
          ..writeln('#EXT-X-MAP:URI="init.mp4"');
        for (var i = 0; i < 12; i++) {
          buf.writeln('#EXTINF:6.0,');
          buf.writeln('/cdn/seg-$i.woff2?e=123');
        }
        buf.writeln('#EXT-X-ENDLIST');
        req.response.write(buf.toString());
        await req.response.close();
        return;
      }
      if (path == '/keys/k.woff') {
        keyHits++;
        req.response.add(keyPayload);
        await req.response.close();
        return;
      }
      if (path == '/sub/init.mp4') {
        mapHits++;
        req.response.add(mapPayload);
        await req.response.close();
        return;
      }
      final segMatch = RegExp(r'^/cdn/seg-(\d+)\.woff2$').firstMatch(path);
      if (segMatch != null) {
        final idx = int.parse(segMatch.group(1)!);
        segHits[idx] = (segHits[idx] ?? 0) + 1;
        activeSegs++;
        if (activeSegs > maxActiveSegs) maxActiveSegs = activeSegs;
        try {
          // Simulate per-connection latency so serial vs concurrent is distinct.
          await Future<void>.delayed(const Duration(milliseconds: 120));
          req.response.add(segPayload);
          await req.response.close();
        } finally {
          activeSegs--;
        }
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });

    final proxy = LocalHlsPrefetchProxy(
      maxConcurrent: 6,
      prefetchAhead: 6,
      maxCacheBytes: 256 * 1024, // Force eviction across 64KB segments.
      httpClientFactory: HttpClient.new,
    );
    addTearDown(proxy.dispose);

    final reg = await proxy.register(
      'http://127.0.0.1:${upstream.port}/master.m3u8',
      headers: const {'User-Agent': 'TestAgent/1.0'},
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    Future<({int status, String text, Uint8List bytes})> get(
      String url, {
      String? range,
    }) async {
      final req = await client.getUrl(Uri.parse(url));
      if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
      final res = await req.close();
      final bytes = Uint8List.fromList(
        await res.fold<List<int>>([], (a, b) => a..addAll(b)),
      );
      return (status: res.statusCode, text: utf8.decode(bytes, allowMalformed: true), bytes: bytes);
    }

    // 1. Master playlist rewritten to local sub playlist.
    final master = await get(reg.localUri.toString());
    expect(master.status, 200);
    final subUrl = master.text
        .split('\n')
        .firstWhere((l) => l.startsWith('http://127.0.0.1:'));
    expect(subUrl, contains('/sub/'));

    // 2. Media playlist rewritten cleanly and starts concurrent prefetch immediately.
    final media = await get(subUrl);
    expect(media.status, 200);
    final keyUrl = RegExp(r'#EXT-X-KEY:.*URI="([^"]+)"')
        .firstMatch(media.text)!
        .group(1)!;
    final mapUrl = RegExp(r'#EXT-X-MAP:.*URI="([^"]+)"')
        .firstMatch(media.text)!
        .group(1)!;
    final segUrls = media.text
        .split('\n')
        .where((l) => l.contains('/seg/'))
        .toList();
    expect(segUrls, hasLength(12));

    // Wait briefly for concurrent prefetch burst.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(maxActiveSegs, greaterThanOrEqualTo(4));
    expect(proxy.currentBytesPerSecond, greaterThan(0));

    // 3. Key is cached and fetched only once; map fetched once.
    final k1 = await get(keyUrl);
    final k2 = await get(keyUrl);
    expect(k1.bytes, keyPayload);
    expect(k2.bytes, keyPayload);
    expect(keyHits, 1);

    final m1 = await get(mapUrl);
    expect(m1.bytes, mapPayload);
    expect(mapHits, 1);

    // 4. Range request on segment works.
    final partial = await get(segUrls[0], range: 'bytes=0-99');
    expect(partial.status, 206);
    expect(partial.bytes.length, 100);

    // 5. Seek to seg 9 immediately downloads seg 9 and shifts prefetch window.
    final seeked = await get(segUrls[9]);
    expect(seeked.status, 200);
    expect(seeked.bytes.length, segPayload.length);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    expect(segHits[10], isNotNull);

    // 6. Closing session clears speed tracker.
    proxy.closeSession(reg.sessionId);
    expect(proxy.currentBytesPerSecond, 0);
  });

  test('falls back to absolute upstream URIs on EXT-X-BYTERANGE playlists', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((req) async {
      req.response.write(
        '#EXTM3U\n'
        '#EXT-X-VERSION:4\n'
        '#EXT-X-TARGETDURATION:6\n'
        '#EXTINF:6.0,\n'
        '#EXT-X-BYTERANGE:1000@0\n'
        'video.mp4\n'
        '#EXT-X-ENDLIST\n',
      );
      await req.response.close();
    });

    final proxy = LocalHlsPrefetchProxy(httpClientFactory: HttpClient.new);
    addTearDown(proxy.dispose);
    final reg = await proxy.register('http://127.0.0.1:${upstream.port}/br.m3u8');
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final req = await client.getUrl(reg.localUri);
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    expect(res.statusCode, 200);
    expect(body, contains('http://127.0.0.1:${upstream.port}/video.mp4'));
    expect(body, isNot(contains('/seg/')));
  });
}
