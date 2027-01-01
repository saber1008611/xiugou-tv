import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../storage/data_directory_manager.dart';

/// Fast two-tier (in-memory LRU + local disk) raw image byte cache for posters.
///
/// Prevents posters from flashing back to placeholders and re-downloading over
/// HTTP whenever Flutter's decoded RAM `ImageCache` evicts thumbnails during
/// long scrolling or tab switches.
class PosterDiskCache {
  PosterDiskCache._();

  static final PosterDiskCache instance = PosterDiskCache._();

  static const int _maxMemoryBytes = 32 * 1024 * 1024;
  static const int _maxDiskBytes = 150 * 1024 * 1024;
  static const int _maxSingleFileBytes = 6 * 1024 * 1024;

  final LinkedHashMap<String, Uint8List> _mem = LinkedHashMap();
  int _memBytes = 0;
  Directory? _dir;
  bool _pruning = false;
  int _writesSincePrune = 0;

  String _keyFor(String url) => sha1.convert(utf8.encode(url)).toString();

  Future<Directory?> _cacheDir() async {
    final existing = _dir;
    if (existing != null) return existing;
    try {
      final base = DataDirectoryManager.currentPath;
      final dir = Directory(p.join(base, 'poster_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _dir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Synchronous fast-path check for hot in-memory compressed bytes.
  Uint8List? getMemory(String url) {
    final k = _keyFor(url);
    final hit = _mem.remove(k);
    if (hit != null) {
      _mem[k] = hit;
    }
    return hit;
  }

  final _pending = <String, Future<Uint8List>>{};

  /// Each codec owns its buffer. Only the compressed network response is shared.
  Future<ui.ImmutableBuffer> loadBuffer(
    String url,
    Future<Uint8List> Function() fetch,
  ) async {
    final memory = getMemory(url);
    if (memory != null) return ui.ImmutableBuffer.fromUint8List(memory);
    final dir = await _cacheDir();
    if (dir != null) {
      final file = File(p.join(dir.path, '${_keyFor(url)}.img'));
      if (await file.exists()) {
        try {
          final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
          if (buffer.length > 0) return buffer;
          buffer.dispose();
        } on Exception {
          // A cache cleanup can remove the file between lookup and open.
        }
      }
    }
    final bytes =
        getMemory(url) ??
        await _pending.putIfAbsent(url, () async {
          try {
            final data = await fetch();
            put(url, data);
            return data;
          } finally {
            _pending.remove(url);
          }
        });
    return ui.ImmutableBuffer.fromUint8List(bytes);
  }

  /// Stores compressed image bytes in memory and asynchronously writes to disk.
  void put(String url, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > _maxSingleFileBytes) return;
    final k = _keyFor(url);
    _putMemory(k, bytes);
    unawaited(_writeDisk(k, bytes));
  }

  void _putMemory(String key, Uint8List bytes) {
    final prev = _mem.remove(key);
    if (prev != null) _memBytes -= prev.length;
    while (_mem.isNotEmpty && _memBytes + bytes.length > _maxMemoryBytes) {
      final evicted = _mem.remove(_mem.keys.first);
      if (evicted != null) _memBytes -= evicted.length;
    }
    if (bytes.length <= _maxMemoryBytes) {
      _mem[key] = bytes;
      _memBytes += bytes.length;
    }
  }

  Future<void> _writeDisk(String key, Uint8List bytes) async {
    final dir = await _cacheDir();
    if (dir == null) return;
    try {
      final target = File(p.join(dir.path, '$key.img'));
      final tmp = File(p.join(dir.path, '$key.tmp'));
      await tmp.writeAsBytes(bytes, flush: false);
      if (await tmp.exists()) {
        await tmp.rename(target.path);
      }
      _writesSincePrune++;
      if (_writesSincePrune >= 80 && !_pruning) {
        _writesSincePrune = 0;
        unawaited(_pruneDisk(dir));
      }
    } catch (_) {
      // Ignore transient disk write failures.
    }
  }

  Future<void> _pruneDisk(Directory dir) async {
    if (_pruning) return;
    _pruning = true;
    try {
      final entries = <(File, FileStat)>[];
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.img')) continue;
        try {
          final stat = await entity.stat();
          total += stat.size;
          entries.add((entity, stat));
        } catch (_) {}
      }
      if (total <= _maxDiskBytes) return;
      entries.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      final targetTotal = (_maxDiskBytes * 0.8).round();
      for (final (file, stat) in entries) {
        if (total <= targetTotal) break;
        try {
          await file.delete();
          total -= stat.size;
        } catch (_) {}
      }
    } catch (_) {
      // Ignore prune failures.
    } finally {
      _pruning = false;
    }
  }

  /// Clears in-memory and on-disk cached posters (e.g. from Settings cleanup).
  Future<void> clear() async {
    _mem.clear();
    _memBytes = 0;
    final dir = await _cacheDir();
    if (dir == null) return;
    try {
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }
}
