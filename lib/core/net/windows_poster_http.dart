import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

typedef _Handle = Pointer<Void>;
typedef _Text = Pointer<Uint16>;

/// Schannel fallback for HTTPS IP endpoints that close Dart's TLS handshake.
/// Only used for direct, headerless image requests. No redirects, ambient
/// credentials or proxy discovery. WinHTTP retains certificate validation.
abstract final class WindowsPosterHttp {
  static final _waiting = Queue<Completer<void>>();
  static int _active = 0;

  static Future<Uint8List> read(Uri uri) async {
    if (!Platform.isWindows ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        InternetAddress.tryParse(uri.host) == null) {
      throw ArgumentError('Expected an HTTPS image on an IP host');
    }
    if (_active >= 4) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _active++;
    }
    try {
      return await Isolate.run(() => _get(uri));
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  static final _http = DynamicLibrary.open('winhttp.dll');
  static final _kernel = DynamicLibrary.open('kernel32.dll');
  static final _alloc = _kernel
      .lookupFunction<
        _Handle Function(Uint32, UintPtr),
        _Handle Function(int, int)
      >('GlobalAlloc');
  static final _free = _kernel
      .lookupFunction<_Handle Function(_Handle), _Handle Function(_Handle)>(
        'GlobalFree',
      );
  static final _open = _http
      .lookupFunction<
        _Handle Function(_Text, Uint32, _Text, _Text, Uint32),
        _Handle Function(_Text, int, _Text, _Text, int)
      >('WinHttpOpen');
  static final _connect = _http
      .lookupFunction<
        _Handle Function(_Handle, _Text, Uint16, Uint32),
        _Handle Function(_Handle, _Text, int, int)
      >('WinHttpConnect');
  static final _request = _http
      .lookupFunction<
        _Handle Function(
          _Handle,
          _Text,
          _Text,
          _Text,
          _Text,
          Pointer<_Text>,
          Uint32,
        ),
        _Handle Function(
          _Handle,
          _Text,
          _Text,
          _Text,
          _Text,
          Pointer<_Text>,
          int,
        )
      >('WinHttpOpenRequest');
  static final _timeouts = _http
      .lookupFunction<
        Int32 Function(_Handle, Int32, Int32, Int32, Int32),
        int Function(_Handle, int, int, int, int)
      >('WinHttpSetTimeouts');
  static final _option = _http
      .lookupFunction<
        Int32 Function(_Handle, Uint32, _Handle, Uint32),
        int Function(_Handle, int, _Handle, int)
      >('WinHttpSetOption');
  static final _send = _http
      .lookupFunction<
        Int32 Function(
          _Handle,
          _Text,
          Uint32,
          _Handle,
          Uint32,
          Uint32,
          UintPtr,
        ),
        int Function(_Handle, _Text, int, _Handle, int, int, int)
      >('WinHttpSendRequest');
  static final _receive = _http
      .lookupFunction<
        Int32 Function(_Handle, _Handle),
        int Function(_Handle, _Handle)
      >('WinHttpReceiveResponse');
  static final _query = _http
      .lookupFunction<
        Int32 Function(
          _Handle,
          Uint32,
          _Text,
          _Handle,
          Pointer<Uint32>,
          Pointer<Uint32>,
        ),
        int Function(
          _Handle,
          int,
          _Text,
          _Handle,
          Pointer<Uint32>,
          Pointer<Uint32>,
        )
      >('WinHttpQueryHeaders');
  static final _read = _http
      .lookupFunction<
        Int32 Function(_Handle, _Handle, Uint32, Pointer<Uint32>),
        int Function(_Handle, _Handle, int, Pointer<Uint32>)
      >('WinHttpReadData');
  static final _close = _http
      .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
        'WinHttpCloseHandle',
      );

  static Uint8List _get(Uri uri) {
    final handles = <_Handle>[];
    final blocks = <_Handle>[];
    void check(int ok) {
      if (ok == 0) throw const HttpException('Windows image request failed');
    }

    _Handle retain(_Handle h) {
      check(h.address);
      handles.add(h);
      return h;
    }

    _Handle block(int size) {
      final b = _alloc(0x40, size);
      check(b.address);
      blocks.add(b);
      return b;
    }

    _Text text(String value) {
      final buf = block(2 * (value.length + 1)).cast<Uint16>();
      buf.asTypedList(value.length).setAll(0, value.codeUnits);
      return buf;
    }

    try {
      final session = retain(_open(text('XiugouTV'), 1, nullptr, nullptr, 0));
      check(_timeouts(session, 5000, 6000, 6000, 8000));
      final connection = retain(_connect(session, text(uri.host), uri.port, 0));
      final path =
          (uri.path.isEmpty ? '/' : uri.path) +
          (uri.hasQuery ? '?${uri.query}' : '');
      final request = retain(
        _request(
          connection,
          text('GET'),
          text(path),
          nullptr,
          nullptr,
          nullptr,
          0x00800000,
        ),
      );
      final flags = block(4).cast<Uint32>()..value = 1 | 2 | 4;
      check(_option(request, 63, flags.cast(), 4));
      check(_send(request, nullptr, 0, nullptr, 0, 0, 0));
      check(_receive(request, nullptr));
      final length = block(4).cast<Uint32>()..value = 4;
      check(
        _query(
          request,
          19 | 0x20000000,
          nullptr,
          flags.cast(),
          length,
          nullptr,
        ),
      );
      if (flags.value != 200) throw HttpException('HTTP ${flags.value}');
      final bytes = BytesBuilder();
      final buffer = block(32768);
      final timer = Stopwatch()..start();
      while (true) {
        check(_read(request, buffer, 32768, length));
        if (length.value == 0) return bytes.takeBytes();
        if (bytes.length + length.value > 6 * 1024 * 1024 ||
            timer.elapsed.inSeconds > 15) {
          throw const HttpException('Image exceeds download budget');
        }
        bytes.add(buffer.cast<Uint8>().asTypedList(length.value));
      }
    } finally {
      for (final h in handles.reversed) {
        _close(h);
      }
      for (final b in blocks) {
        _free(b);
      }
    }
  }
}
