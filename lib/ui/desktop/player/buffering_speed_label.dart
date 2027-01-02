import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../../core/platform/android_system_bridge.dart';
import '../../../core/player/models/player_state.dart';
import '../../../core/player/mpv_player_engine.dart';
import '../../../core/player/player_engine.dart';
import '../../theme/app_tokens.dart';
import '../../theme/liquid_glass.dart';
import 'player_glass.dart';

/// Formats bytes/sec identically to FongMi TV's `Traffic.java` (`KB/s` / `MB/s`).
String formatNetworkSpeed(double bytesPerSecond) {
  if (!bytesPerSecond.isFinite || bytesPerSecond <= 0) return '0 KB/s';
  final kb = bytesPerSecond / 1024.0;
  if (kb < 1000.0) {
    return '${kb.round()} KB/s';
  }
  return '${(kb / 1024.0).toStringAsFixed(1)} MB/s';
}

/// Smooths bursty HLS / HTTP download throughput so playback gaps between
/// segments don't flash `0 KB/s` or swing wildly on every sample.
class NetworkSpeedSmoother {
  double _smoothedBps = 0;
  int _zeroTicks = 0;
  DateTime? _lastPositiveAt;

  double get value => _smoothedBps;

  double addSample(
    double rawBytesPerSecond, {
    required bool isPlaying,
    required DateTime now,
  }) {
    final raw = rawBytesPerSecond.isFinite && rawBytesPerSecond > 0
        ? rawBytesPerSecond
        : 0.0;
    if (raw > 0) {
      _zeroTicks = 0;
      _lastPositiveAt = now;
      _smoothedBps = _smoothedBps <= 0 ? raw : (_smoothedBps * 0.6 + raw * 0.4);
      return _smoothedBps;
    }

    _zeroTicks++;
    if (_smoothedBps <= 0) return 0;

    if (isPlaying) {
      final silent = _lastPositiveAt == null
          ? const Duration(seconds: 13)
          : now.difference(_lastPositiveAt!);
      if (silent <= const Duration(seconds: 4)) {
        return _smoothedBps;
      }
      if (silent > const Duration(seconds: 12)) {
        _smoothedBps = 0;
        return 0;
      }
      _smoothedBps *= 0.65;
      if (_smoothedBps < 1024) _smoothedBps = 0;
      return _smoothedBps;
    }

    // Buffering / preparing: tolerate a single sampling jitter, then decay fast.
    if (_zeroTicks == 1) return _smoothedBps;
    if (_zeroTicks >= 3) {
      _smoothedBps = 0;
      return 0;
    }
    _smoothedBps *= 0.4;
    if (_smoothedBps < 1024) _smoothedBps = 0;
    return _smoothedBps;
  }

  void reset() {
    _smoothedBps = 0;
    _zeroTicks = 0;
    _lastPositiveAt = null;
  }
}

/// Live network speed label shown during preparing / buffering / playback.
///
/// Keeps sampling warm while controls are hidden (without rebuilding UI) so
/// bringing controls back never flashes a stale `0 KB/s`.
///
/// - Android: samples app-wide `TrafficStats.getUidRxBytes(uid)` (same source as
///   FongMi TV `Traffic.java`, covering spider RPC, ExoPlayer, and libmpv).
/// - Desktop (Windows / macOS): subscribes to `MpvPlayerEngine.watchOsdMetrics`
///   (`cache-speed`) when an [MpvPlayerEngine] is available.
class BufferingSpeedLabel extends StatefulWidget {
  const BufferingSpeedLabel({
    super.key,
    this.engine,
    this.style,
    this.hideWhenZero = false,
    this.active = true,
  });

  final PlayerEngine? engine;
  final TextStyle? style;
  final bool hideWhenZero;
  final bool active;

  @override
  State<BufferingSpeedLabel> createState() => _BufferingSpeedLabelState();
}

/// Frosted pill matching [VideoResolutionBadge] for displaying real-time speed
/// directly above the resolution badge alongside player controls.
class PlayerSpeedBadge extends StatelessWidget {
  const PlayerSpeedBadge({
    super.key,
    required this.engine,
    this.active = true,
  });

  final PlayerEngine? engine;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('player-speed'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: context.isGlass
          ? PlayerGlass.lens(tint: const Color(0x850D1016), shadow: false)
          : BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(AppRadii.xs),
            ),
      child: BufferingSpeedLabel(
        engine: engine,
        active: active,
        style: const TextStyle(
          color: Colors.white,
          fontSize: AppType.caption,
          fontWeight: FontWeight.w500,
          fontFeatures: AppType.numbers,
        ),
      ),
    );
  }
}

class _BufferingSpeedLabelState extends State<BufferingSpeedLabel> {
  static const _androidInterval = Duration(milliseconds: 800);
  static const _proxyInterval = Duration(milliseconds: 500);

  final _smoother = NetworkSpeedSmoother();
  StreamSubscription<OsdMediaMetrics>? _osdSub;
  StreamSubscription<PlaybackStatus>? _statusSub;
  Timer? _androidTimer;
  Timer? _proxyTimer;
  PlaybackStatus _playbackStatus = PlaybackStatus.idle;
  int? _lastRxBytes;
  DateTime? _lastSampleAt;
  double? _bytesPerSecond;
  bool _samplingAndroid = false;

  bool get _isPlaying => _playbackStatus == PlaybackStatus.playing;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant BufferingSpeedLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.engine, widget.engine)) {
      _stop();
      _smoother.reset();
      _bytesPerSecond = null;
      _start();
      return;
    }
    if (!oldWidget.active && widget.active) {
      final latest = _smoother.value;
      if (_bytesPerSecond != latest) {
        _bytesPerSecond = latest;
      }
    }
  }

  void _applySample(double rawBps, {DateTime? now}) {
    final smoothed = _smoother.addSample(
      rawBps,
      isPlaying: _isPlaying,
      now: now ?? DateTime.now(),
    );
    if (smoothed == _bytesPerSecond) return;
    _bytesPerSecond = smoothed;
    if (mounted && widget.active) {
      setState(() {});
    }
  }

  void _listenStatus() {
    final engine = widget.engine;
    if (engine == null) {
      _playbackStatus = PlaybackStatus.idle;
      return;
    }
    _playbackStatus = engine.status;
    _statusSub = engine.statusStream.listen((status) {
      _playbackStatus = status;
      if (status == PlaybackStatus.idle || status == PlaybackStatus.error) {
        _smoother.reset();
        _bytesPerSecond = 0;
        if (mounted && widget.active) setState(() {});
      }
    });
  }

  void _start() {
    _listenStatus();
    final engine = widget.engine;
    if (engine is MpvPlayerEngine) {
      _proxyTimer = Timer.periodic(_proxyInterval, (_) {
        if (!mounted) return;
        final proxyBps = engine.activeProxyBytesPerSecond;
        if (proxyBps != null) {
          _applySample(proxyBps);
        }
      });
    }
    if (Platform.isAndroid) {
      _lastRxBytes = null;
      _lastSampleAt = null;
      _androidTimer = Timer.periodic(_androidInterval, (_) => _sampleAndroid());
      unawaited(_sampleAndroid());
      return;
    }
    if (engine is MpvPlayerEngine) {
      _bytesPerSecond ??= 0;
      _osdSub = engine
          .watchOsdMetrics((speed: true, codec: false, fps: false))
          .listen((metrics) {
            if (!mounted) return;
            if (engine.activeProxyBytesPerSecond != null) return;
            _applySample(metrics.bytesPerSecond ?? 0);
          });
    }
  }

  Future<void> _sampleAndroid() async {
    if (_samplingAndroid || !mounted) return;
    final engine = widget.engine;
    if (engine is MpvPlayerEngine && engine.activeProxyBytesPerSecond != null) {
      return;
    }
    _samplingAndroid = true;
    try {
      final nowBytes = await AndroidSystemBridge.instance.getAppRxBytes();
      if (!mounted) return;
      if (nowBytes == null) {
        // Fallback to mpv cache-speed if TrafficStats is unsupported on device.
        if (_osdSub == null && engine is MpvPlayerEngine) {
          _androidTimer?.cancel();
          _androidTimer = null;
          _osdSub = engine
              .watchOsdMetrics((speed: true, codec: false, fps: false))
              .listen((metrics) {
                if (!mounted) return;
                if (engine.activeProxyBytesPerSecond != null) return;
                _applySample(metrics.bytesPerSecond ?? 0);
              });
        }
        return;
      }
      final now = DateTime.now();
      final prevBytes = _lastRxBytes;
      final prevAt = _lastSampleAt;
      _lastRxBytes = nowBytes;
      _lastSampleAt = now;
      if (prevBytes != null && prevAt != null) {
        final elapsedMs = now.difference(prevAt).inMilliseconds;
        final delta = nowBytes - prevBytes;
        if (elapsedMs > 0 && delta >= 0) {
          _applySample(delta * 1000.0 / elapsedMs, now: now);
        }
      } else if (_bytesPerSecond == null) {
        _bytesPerSecond = 0;
        if (widget.active) setState(() {});
      }
    } finally {
      _samplingAndroid = false;
    }
  }

  void _stop() {
    _proxyTimer?.cancel();
    _proxyTimer = null;
    _androidTimer?.cancel();
    _androidTimer = null;
    _osdSub?.cancel();
    _osdSub = null;
    _statusSub?.cancel();
    _statusSub = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bps = _bytesPerSecond;
    if (bps == null || (widget.hideWhenZero && bps <= 0)) {
      return const SizedBox.shrink();
    }
    return Text(
      formatNetworkSpeed(bps),
      maxLines: 1,
      style:
          widget.style ??
          const TextStyle(
            color: Color(0xCCFFFFFF),
            fontSize: AppType.caption,
            fontWeight: FontWeight.w600,
            fontFeatures: AppType.numbers,
          ),
    );
  }
}
