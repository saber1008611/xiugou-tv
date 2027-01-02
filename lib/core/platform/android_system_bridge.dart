import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

typedef AndroidMediaAction = ({String action, int? positionMs});

/// Dart wrapper over native `AndroidSystemBridge.kt` (`xiugou/android_system`).
/// Safe no-op on desktop platforms.
class AndroidSystemBridge {
  AndroidSystemBridge._();

  static final AndroidSystemBridge instance = AndroidSystemBridge._();

  Future<String?> pickPythonFolder() =>
      _channel.invokeMethod<String>('pickPythonFolder');

  static const MethodChannel _channel = MethodChannel('xiugou/android_system');

  bool _initialized = false;
  final _pipController = StreamController<bool>.broadcast();
  final _mediaActionController =
      StreamController<AndroidMediaAction>.broadcast();

  Stream<bool> get pipStream => _pipController.stream;
  Stream<AndroidMediaAction> get mediaActionStream =>
      _mediaActionController.stream;

  void ensureInitialized() {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'pipChanged':
          final inPip = call.arguments == true;
          _pipController.add(inPip);
        case 'mediaAction':
          final map = call.arguments;
          if (map is Map) {
            final action = map['action']?.toString();
            final pos = map['positionMs'] is num
                ? (map['positionMs'] as num).toInt()
                : null;
            if (action != null && action.isNotEmpty) {
              _mediaActionController.add((action: action, positionMs: pos));
            }
          }
      }
      return null;
    });
  }

  Future<bool> enterPip({int width = 16, int height = 9}) async {
    if (!Platform.isAndroid) return false;
    ensureInitialized();
    try {
      return await _channel.invokeMethod<bool>('enterPip', {
            'width': width,
            'height': height,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> setAutoPip({
    required bool enabled,
    int width = 16,
    int height = 9,
  }) async {
    if (!Platform.isAndroid) return;
    ensureInitialized();
    try {
      await _channel.invokeMethod<void>('setAutoPip', {
        'enabled': enabled,
        'width': width,
        'height': height,
      });
    } on PlatformException {
      // Ignore on unsupported devices.
    }
  }

  Future<double> getBrightness() async {
    if (!Platform.isAndroid) return 0.5;
    try {
      return (await _channel.invokeMethod<num>('getBrightness'))?.toDouble() ??
          0.5;
    } on PlatformException {
      return 0.5;
    }
  }

  Future<void> setBrightness(double value) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setBrightness', {
        'value': value.clamp(0.01, 1.0),
      });
    } on PlatformException {
      // Ignore.
    }
  }

  Future<double> getVolume() async {
    if (!Platform.isAndroid) return 0.5;
    try {
      return (await _channel.invokeMethod<num>('getVolume'))?.toDouble() ?? 0.5;
    } on PlatformException {
      return 0.5;
    }
  }

  Future<void> setVolume(double value) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setVolume', {
        'value': value.clamp(0.0, 1.0),
      });
    } on PlatformException {
      // Ignore.
    }
  }

  Future<void> updateMediaSession({
    required String title,
    String? subtitle,
    required bool playing,
    required Duration position,
    required Duration duration,
  }) async {
    if (!Platform.isAndroid) return;
    ensureInitialized();
    try {
      await _channel.invokeMethod<void>('updateMediaSession', {
        'title': title,
        'subtitle': subtitle,
        'playing': playing,
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
      });
    } on PlatformException {
      // Ignore.
    }
  }

  Future<void> clearMediaSession() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('clearMediaSession');
    } on PlatformException {
      // Ignore.
    }
  }

  Future<({bool completed, String? url, String? cookie})>
  openVerificationWebView(String url, {String? userAgent}) async {
    if (!Platform.isAndroid) {
      return (completed: false, url: null, cookie: null);
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'openVerificationWebView',
        {'url': url, 'userAgent': userAgent},
      );
      return (
        completed: res?['completed'] == true,
        url: res?['url']?.toString(),
        cookie: res?['cookie']?.toString(),
      );
    } on PlatformException {
      return (completed: false, url: null, cookie: null);
    }
  }

  Future<void> setTvBusCore(Map<String, dynamic>? core) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setTvBusCore', {'core': core});
    } on PlatformException {
      // Ignore.
    }
  }

  Future<({bool saved, String? displayName})> createBackupDocument({
    required String suggestedName,
    required String content,
  }) async {
    if (!Platform.isAndroid) return (saved: false, displayName: null);
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'createBackupDocument',
      {'suggestedName': suggestedName, 'content': content},
    );
    return (
      saved: res?['saved'] == true,
      displayName: res?['displayName']?.toString(),
    );
  }

  Future<({String path, String? displayName})?> openBackupDocument() async {
    if (!Platform.isAndroid) return null;
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'openBackupDocument',
    );
    final path = res?['path']?.toString();
    if (path == null || path.isEmpty) return null;
    return (path: path, displayName: res?['displayName']?.toString());
  }

  Future<bool> installApk(String path) async {
    if (!Platform.isAndroid || path.trim().isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('installApk', {'path': path}) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openExternalUrl(String url) async {
    if (!Platform.isAndroid || url.trim().isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('openExternalUrl', {
            'url': url,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<int?> getAppRxBytes() async {
    if (!Platform.isAndroid) return null;
    try {
      final bytes = await _channel.invokeMethod<int>('getAppRxBytes');
      return bytes != null && bytes >= 0 ? bytes : null;
    } on PlatformException {
      return null;
    }
  }
}
