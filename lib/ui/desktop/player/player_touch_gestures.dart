import '../widgets/media_hold.dart';
import '../../theme/xtv_icons.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'player_taps.dart';
import 'package:flutter/services.dart';

import '../../../core/platform/android_system_bridge.dart';
import '../../theme/app_tokens.dart';
import '../../theme/ios_glass.dart';

enum _TouchGestureKind { none, brightness, volume, seek }

/// Mobile / tablet touch gesture overlay for the video player surface:
/// - Left vertical drag: window brightness + iOS frosted HUD
/// - Right vertical drag: media volume + iOS frosted HUD
/// - Horizontal drag: seek preview + iOS frosted HUD (commits on release)
/// - Long press: temporary 2.5x speed boost pill
/// - Single tap: toggle controls (or briefly reveal unlock button while locked)
/// - Double tap: toggle fullscreen
/// - Side floating controls: Screen Lock & Landscape/Portrait Rotate toggle
class PlayerTouchGestureLayer extends StatefulWidget {
  const PlayerTouchGestureLayer({
    super.key,
    required this.child,
    required this.pip,
    required this.isLive,
    required this.chromeVisible,
    required this.position,
    required this.duration,
    required this.currentRate,
    required this.onToggleChrome,
    required this.onToggleFullscreen,
    required this.onSeekCommit,
    required this.onSetRate,
    required this.onLockChanged,
  });

  final Widget child;
  final bool pip;
  final bool isLive;
  final bool chromeVisible;
  final Duration position;
  final Duration duration;
  final double currentRate;
  final VoidCallback onToggleChrome;
  final VoidCallback onToggleFullscreen;
  final ValueChanged<Duration> onSeekCommit;
  final ValueChanged<double> onSetRate;
  final ValueChanged<bool> onLockChanged;

  @override
  State<PlayerTouchGestureLayer> createState() =>
      _PlayerTouchGestureLayerState();
}

class _PlayerTouchGestureLayerState extends State<PlayerTouchGestureLayer> {
  bool _locked = false;
  bool _showUnlockButton = false;
  Timer? _unlockHideTimer;

  _TouchGestureKind _gesture = _TouchGestureKind.none;
  double _startValue = 0.5;
  double _currentValue = 0.5;
  Duration _seekStart = Duration.zero;
  Duration _seekTarget = Duration.zero;
  double _dragTotalDx = 0;
  double _dragTotalDy = 0;

  bool _speedBoosting = false;
  double _rateBeforeBoost = 1.0;

  bool get _isLandscape => MediaQuery.orientationOf(context) == Orientation.landscape;

  @override
  void dispose() {
    _unlockHideTimer?.cancel();
    if (_speedBoosting) {
      widget.onSetRate(_rateBeforeBoost);
    }
    super.dispose();
  }

  void _toggleLock() {
    final next = !_locked;
    _unlockHideTimer?.cancel();
    setState(() {
      _locked = next;
      _showUnlockButton = next;
      _gesture = _TouchGestureKind.none;
    });
    widget.onLockChanged(next);
    if (next) {
      _unlockHideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && _locked) {
          setState(() => _showUnlockButton = false);
        }
      });
    }
  }

  void _toggleOrientation() {
    final nextLandscape = !_isLandscape;
    unawaited(
      SystemChrome.setPreferredOrientations(
        nextLandscape
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [DeviceOrientation.portraitUp],
      ),
    );
  }

  final _taps = PlayerTaps();
  void _handleSingleTap() {
    if (_locked) {
      _unlockHideTimer?.cancel();
      setState(() => _showUnlockButton = !_showUnlockButton);
      if (_showUnlockButton) {
        _unlockHideTimer = Timer(const Duration(seconds: 3), () {
          if (mounted && _locked) {
            setState(() => _showUnlockButton = false);
          }
        });
      }
      return;
    }
    widget.onToggleChrome();
  }

  Future<void> _beginVertical(DragStartDetails details, Size size) async {
    if (_locked || widget.pip) return;
    final isLeft = details.localPosition.dx < size.width * 0.5;
    final kind =
        isLeft ? _TouchGestureKind.brightness : _TouchGestureKind.volume;
    _dragTotalDy = 0;
    final initial = isLeft
        ? await AndroidSystemBridge.instance.getBrightness()
        : await AndroidSystemBridge.instance.getVolume();
    if (!mounted) return;
    setState(() {
      _gesture = kind;
      _startValue = initial.clamp(0.0, 1.0);
      _currentValue = _startValue;
    });
  }

  void _updateVertical(DragUpdateDetails details, Size size) {
    if (_locked || widget.pip || _gesture == _TouchGestureKind.none) return;
    _dragTotalDy -= details.delta.dy;
    final sensitivity = (size.height * 0.65).clamp(160.0, 420.0);
    final next = (_startValue + _dragTotalDy / sensitivity).clamp(0.0, 1.0);
    if ((next - _currentValue).abs() < 0.005) return;
    setState(() => _currentValue = next);
    if (_gesture == _TouchGestureKind.brightness) {
      unawaited(AndroidSystemBridge.instance.setBrightness(next.clamp(0.01, 1.0)));
    } else if (_gesture == _TouchGestureKind.volume) {
      unawaited(AndroidSystemBridge.instance.setVolume(next));
    }
  }

  void _endVertical() {
    if (_gesture == _TouchGestureKind.brightness ||
        _gesture == _TouchGestureKind.volume) {
      setState(() => _gesture = _TouchGestureKind.none);
    }
  }

  bool _edgeSwipe = false;
  void _beginHorizontal(DragStartDetails details) {
    if (_edgeSwipe) return;
    if (_locked ||
        widget.pip ||
        widget.isLive ||
        widget.duration <= Duration.zero) {
      return;
    }
    _dragTotalDx = 0;
    setState(() {
      _gesture = _TouchGestureKind.seek;
      _seekStart = widget.position;
      _seekTarget = widget.position;
    });
  }

  void _updateHorizontal(DragUpdateDetails details, Size size) {
    if (_gesture != _TouchGestureKind.seek) return;
    _dragTotalDx += details.delta.dx;
    final width = size.width.clamp(240.0, 1400.0);
    // Full screen width swipe maps to ±90 seconds.
    final deltaMs = (_dragTotalDx / width * 90000).round();
    final targetMs = (_seekStart.inMilliseconds + deltaMs).clamp(
      0,
      widget.duration.inMilliseconds,
    );
    setState(() => _seekTarget = Duration(milliseconds: targetMs));
  }

  void _endHorizontal() {
    if (_gesture != _TouchGestureKind.seek) return;
    final target = _seekTarget;
    setState(() => _gesture = _TouchGestureKind.none);
    widget.onSeekCommit(target);
  }

  void _startSpeedBoost(LongPressStartDetails _) {
    if (_locked || widget.pip || widget.isLive) return;
    _rateBeforeBoost = widget.currentRate;
    setState(() => _speedBoosting = true);
    widget.onSetRate(2.5);
  }

  void _stopSpeedBoost() {
    if (!_speedBoosting) return;
    setState(() => _speedBoosting = false);
    widget.onSetRate(_rateBeforeBoost);
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Widget _buildHud() {
    if (_gesture == _TouchGestureKind.brightness ||
        _gesture == _TouchGestureKind.volume) {
      final isBright = _gesture == _TouchGestureKind.brightness;
      final pct = (_currentValue * 100).round();
      final icon = isBright
          ? XtvIcons.sun
          : _currentValue <= 0.01
          ? XtvIcons.volumeX
          : XtvIcons.volume2;
      return Center(
        child: IgnorePointer(
          child: SizedBox(
            width: 170,
            child: IosGlassSurface(
              radius: BorderRadius.circular(18),
              overArtwork: true,
              elevated: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, color: Colors.white, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          '$pct%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: AppType.body,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppType.numbers,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _currentValue,
                        minHeight: 4,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (_gesture == _TouchGestureKind.seek) {
      final diff = _seekTarget - _seekStart;
      final sign = diff.isNegative ? '-' : '+';
      return Center(
        child: IgnorePointer(
          child: IosGlassSurface(
            radius: BorderRadius.circular(18),
            overArtwork: true,
            elevated: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_fmt(_seekTarget)} / ${_fmt(widget.duration)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppType.title,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppType.numbers,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$sign${_fmt(diff.abs())}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .78),
                      fontSize: AppType.caption,
                      fontFeatures: AppType.numbers,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _sideCircleButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool active = false,
  }) => Semantics(
    button: true,
    label: tooltip,
    child: Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: SizedBox.square(
        dimension: 42,
        child: IosGlassSurface(
          key: key,
          radius: BorderRadius.circular(999),
          overArtwork: true,
          elevated: true,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(
              child: Icon(
                icon,
                size: 19,
                color: active ? const Color(0xFF0A84FF) : Colors.white,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) return widget.child;
    final showLock = !widget.pip && (_locked ? _showUnlockButton : widget.chromeVisible);
    final showRotate = !widget.pip && !_locked && widget.chromeVisible;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            MediaHold(
              onStart: _startSpeedBoost,
              onEnd: (_) => _stopSpeedBoost(),
              onCancel: _stopSpeedBoost,
              child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _taps.release(details, _handleSingleTap,
                  _locked ? null : widget.onToggleFullscreen),
              onTapCancel: _taps.cancel,
              onVerticalDragStart: (d) => unawaited(_beginVertical(d, size)),
              onVerticalDragUpdate: (d) => _updateVertical(d, size),
              onVerticalDragEnd: (_) => _endVertical(),
              onVerticalDragCancel: _endVertical,
              onHorizontalDragDown: (details) {
                _edgeSwipe = details.localPosition.dx <= 24;
              },
              onHorizontalDragStart: _beginHorizontal,
              onHorizontalDragUpdate: (d) => _updateHorizontal(d, size),
              onHorizontalDragEnd: (_) => _endHorizontal(),
              onHorizontalDragCancel: () {
                if (_gesture == _TouchGestureKind.seek) {
                  setState(() => _gesture = _TouchGestureKind.none);
                }
              },
              child: widget.child,
              ),
            ),
            if (_gesture != _TouchGestureKind.none) _buildHud(),
            if (_speedBoosting)
              Positioned(
                top: 22,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: IosGlassSurface(
                      radius: BorderRadius.circular(999),
                      overArtwork: true,
                      elevated: true,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              XtvIcons.fastForward,
                              size: 14,
                              color: Colors.white,
                            ),
                            SizedBox(width: 6),
                            Text(
                              '2.5x 倍速播放中',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: AppType.caption,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (showLock)
              Positioned(
                left: 18,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _sideCircleButton(
                    key: const ValueKey('player-touch-lock'),
                    icon: _locked
                        ? XtvIcons.lock
                        : XtvIcons.lockOpen,
                    tooltip: _locked ? '解除锁屏' : '锁定屏幕',
                    active: _locked,
                    onTap: _toggleLock,
                  ),
                ),
              ),
            if (showRotate)
              Positioned(
                left: 18,
                top: 96,
                bottom: 0,
                child: Center(
                  child: _sideCircleButton(
                    key: const ValueKey('player-touch-rotate'),
                    icon: XtvIcons.rotateCw,
                    tooltip: _isLandscape ? '切换竖屏' : '切换横屏',
                    onTap: _toggleOrientation,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
