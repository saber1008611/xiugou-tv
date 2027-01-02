import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../../core/platform/android_system_bridge.dart';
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

/// Live network speed label shown ONLY while mounted (during preparing / buffering).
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

  StreamSubscription<OsdMediaMetrics>? _osdSub;
  Timer? _androidTimer;
  int? _lastRxBytes;
  DateTime? _lastSampleAt;
  double? _bytesPerSecond;
  bool _samplingAndroid = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant BufferingSpeedLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.engine, widget.engine) ||
        oldWidget.active != widget.active) {
      _stop();
      if (widget.active) _start();
    }
  }

  void _start() {
    if (Platform.isAndroid) {
      _lastRxBytes = null;
      _lastSampleAt = null;
      _androidTimer = Timer.periodic(_androidInterval, (_) => _sampleAndroid());
      unawaited(_sampleAndroid());
      return;
    }
    final engine = widget.engine;
    if (engine is MpvPlayerEngine) {
      _bytesPerSecond ??= 0;
      _osdSub = engine
          .watchOsdMetrics((speed: true, codec: false, fps: false))
          .listen((metrics) {
            if (!mounted) return;
            final speed = metrics.bytesPerSecond ?? 0;
            if (speed != _bytesPerSecond) {
              setState(() => _bytesPerSecond = speed);
            }
          });
    }
  }

  Future<void> _sampleAndroid() async {
    if (_samplingAndroid || !mounted) return;
    _samplingAndroid = true;
    try {
      final nowBytes = await AndroidSystemBridge.instance.getAppRxBytes();
      if (!mounted) return;
      if (nowBytes == null) {
        // Fallback to mpv cache-speed if TrafficStats is unsupported on device.
        if (_osdSub == null && widget.engine is MpvPlayerEngine) {
          _androidTimer?.cancel();
          _androidTimer = null;
          _osdSub = (widget.engine as MpvPlayerEngine)
              .watchOsdMetrics((speed: true, codec: false, fps: false))
              .listen((metrics) {
                if (!mounted) return;
                if (metrics.bytesPerSecond != _bytesPerSecond) {
                  setState(() => _bytesPerSecond = metrics.bytesPerSecond);
                }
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
          final bps = delta * 1000.0 / elapsedMs;
          if (mounted) setState(() => _bytesPerSecond = bps);
        }
      } else if (_bytesPerSecond == null) {
        setState(() => _bytesPerSecond = 0);
      }
    } finally {
      _samplingAndroid = false;
    }
  }

  void _stop() {
    _androidTimer?.cancel();
    _androidTimer = null;
    _osdSub?.cancel();
    _osdSub = null;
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
