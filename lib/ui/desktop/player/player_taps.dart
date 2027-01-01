import 'package:flutter/gestures.dart';

/// Deliver the first tap on release. Only track a short-lived second tap,
/// without holding up the first one in the gesture arena.
class PlayerTaps {
  final _clock = Stopwatch()..start();
  Duration? _last;
  Offset _position = Offset.zero;

  void cancel() => _last = null;

  void release(
    TapUpDetails details,
    void Function() single,
    void Function()? doubleTap,
  ) {
    final now = _clock.elapsed;
    final previous = _last;
    _last = null;
    if (doubleTap != null) {
      if (previous != null &&
          now - previous <= kDoubleTapTimeout &&
          (details.localPosition - _position).distance <= kDoubleTapSlop) {
        doubleTap();
        return;
      }
      _last = now;
      _position = details.localPosition;
    }
    single();
  }
}
