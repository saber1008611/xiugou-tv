// Adapted from saber1008611/VeneraX 4.43.3 (GPL-3.0), lib/pages/reader/.
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';

import 'reader_drag_motion.dart';

/// VeneraX's ReaderVelocityTracker thins the estimator's 20-sample history,
/// never the pointer stream. Batched Android input can otherwise exhaust the
/// history before the finger has travelled the minimum fling distance.
class MediaScrollBehavior extends MaterialScrollBehavior {
  const MediaScrollBehavior();

  @override
  GestureVelocityTrackerBuilder velocityTrackerBuilder(BuildContext context) {
    final fallback = super.velocityTrackerBuilder(context);
    if (getPlatform(context) != TargetPlatform.android) return fallback;
    return (event) => event.kind == PointerDeviceKind.touch
        ? _TouchVelocityTracker(event.kind)
        : fallback(event);
  }
}

class _TouchVelocityTracker extends VelocityTracker {
  _TouchVelocityTracker(super.kind) : super.withKind();

  int? _last;
  @override
  void addPosition(Duration time, Offset position) {
    final now = time.inMicroseconds;
    final last = _last;
    if (last != null && now >= last && now - last < 2000) return;
    _last = now;
    super.addPosition(time, position);
  }
}

/// Shared runtime multiplier for vertical scroll speed across all platforms.
class MediaScrollConfig {
  static const double defaultSpeed = 1.5;
  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.5;

  static double _speedMultiplier = defaultSpeed;

  static double get speedMultiplier => _speedMultiplier;

  static set speedMultiplier(double value) {
    _speedMultiplier = value.isFinite
        ? value.clamp(minSpeed, maxSpeed)
        : defaultSpeed;
  }
}

/// Use this only on vertical media lists. All platforms share the same
/// high-refresh smoothing, pixel alignment, and continuous-tail fling engine.
ScrollController mediaScrollController() => MediaScrollController();

class MediaScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _MediaPosition(
      physics: _AndroidDragPhysics(parent: physics),
      context: context,
      oldPosition: oldPosition,
    );
  }
}

class _AndroidDragPhysics extends ScrollPhysics {
  const _AndroidDragPhysics({required super.parent});

  @override
  _AndroidDragPhysics applyTo(ScrollPhysics? ancestor) =>
      _AndroidDragPhysics(parent: buildParent(ancestor));

  @override
  double? get dragStartDistanceMotionThreshold => null;
}

class _MediaPosition extends ScrollPositionWithSingleContext {
  _MediaPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  bool _brakeHeldTouch = false;
  double _devicePixelRatio() => context.devicePixelRatio;
  static const _cutoff = 60.0;
  @override
  void beginActivity(ScrollActivity? newActivity) {
    if (activity is DragScrollActivity &&
        newActivity is! _OwnFlingScrollActivity) {
      _cancelStep();
      _motion.reset();
    }
    if (newActivity is! _OwnFlingScrollActivity) {
      _stopOwnFling();
    }
    super.beginActivity(newActivity);
  }

  @override
  double setPixels(double newPixels) {
    final dpr = _devicePixelRatio();
    if ((!_brakeHeldTouch && _flingTicker == null) ||
        newPixels <= minScrollExtent ||
        newPixels >= maxScrollExtent) {
      return super.setPixels(newPixels);
    }
    final step = (newPixels - (hasPixels ? pixels : newPixels)).abs() * dpr;
    if (_flingTicker != null || activity is DragScrollActivity) {
      // A steady 2.5 px drag otherwise alternates between 2 and 3 px,
      // then abruptly becomes smooth on release. Use the same gradual
      // alignment for both phases and keep the resting position on-grid.
      final amount = ((step - 4) / 5).clamp(0.0, 1.0);
      if (amount == 0) return super.setPixels(newPixels);
      final aligned = (newPixels * dpr).roundToDouble() / dpr;
      return super.setPixels(newPixels + (aligned - newPixels) * amount);
    }

    return super.setPixels(newPixels);
  }

  final _motion = ReaderDragMotion();
  int? _stepCallback;
  bool _disposed = false;
  double _hz = 60;
  double _roundingError = 0;
  Duration? _lastStep;

  void _cancelStep() {
    final id = _stepCallback;
    if (id != null) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _stepCallback = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelStep();
    _stopOwnFling();
    super.dispose();
  }

  @override
  void applyUserOffset(double delta) {
    if (!_brakeHeldTouch || outOfRange) {
      _cancelStep();
      _motion.reset();
      _roundingError = 0;
      super.applyUserOffset(
        outOfRange ? delta : delta * MediaScrollConfig.speedMultiplier,
      );
      return;
    }
    // Never queue travel into a clamped edge. Otherwise the finger must
    // undo all of the overscroll before the list can move back.
    if ((pixels == minScrollExtent && delta > 0) ||
        (pixels == maxScrollExtent && delta < 0)) {
      _cancelStep();
      _motion.reset();
      _roundingError = 0;
      _lastStep = null;
      _recentSteps.clear();
      _recentDts.clear();
      super.applyUserOffset(delta);
      return;
    }
    // Feed unscaled touch pixels into ReaderDragMotion so its 144 Hz cadence
    // and gap-allowance thresholds stay identical to the 1:1 baseline.
    _motion.add(delta);
    _pump();
  }

  void _pump() {
    _stepCallback ??= SchedulerBinding.instance.scheduleFrameCallback(_onStep);
  }

  // DragScrollActivity reports zero velocity even during a fast swipe.
  // Let Flutter's ScrollAwareImageProvider skip uncached tiles that scroll
  // past before the finger slows down. A held finger must resume loading.
  @override
  bool recommendDeferredLoading(BuildContext context) {
    if (_brakeHeldTouch &&
        activity is DragScrollActivity &&
        _motion.pending &&
        _lastAppliedStep != 0 &&
        physics.recommendDeferredLoading(_pictureVelocity(), this, context)) {
      return true;
    }
    return super.recommendDeferredLoading(context);
  }

  void _onStep(Duration stamp) {
    _stepCallback = null;
    if (_disposed || !hasPixels || activity is! DragScrollActivity) return;
    final last = _lastStep;
    _lastStep = stamp;
    final dt = last == null ? 1 / _hz : (stamp - last).inMicroseconds / 1e6;
    if (dt > 0.05) {
      _recentSteps.clear();
      _recentDts.clear();
    }
    _lastStepDt = dt > 0 && dt <= 0.05 ? dt : 1 / _hz;
    final input = _motion.input;
    // Velocity history expires after 50 ms, but the current pointer batch
    // still spans the real gap. Bound compensation for a suspended app.
    final frames = dt.clamp(0.0, 0.1) * _hz;
    final step = _brakeHeldTouch
        ? _motion.advanceHeld(_hz, elapsedFrames: frames)
        : _motion.advance(_hz, elapsedFrames: frames);
    final before = pixels;
    if (step != 0) {
      // Scale only after smoothing so speed multipliers never break drag thresholds.
      final requested =
          step * MediaScrollConfig.speedMultiplier + _roundingError;
      super.applyUserOffset(requested);
      // Only pixel alignment is recoverable. Never carry rejected distance.
      _roundingError = atEdge || outOfRange ? 0 : requested - (before - pixels);
    }
    _lastAppliedStep = pixels - before;
    if (_brakeHeldTouch && input == 0 && !_motion.pending) {
      // A held stop ends this stroke, even without a new pointer down.
      _recentSteps.clear();
      _recentDts.clear();
      _lastStep = null;
      _roundingError = 0;
    } else {
      _recordStep(_lastAppliedStep, _lastStepDt);
    }
    if (_motion.pending) _pump();
  }

  @override
  void goBallistic(double velocity) {
    if (activity is! DragScrollActivity) {
      super.goBallistic(velocity);
      return;
    }
    _cancelStep();
    if (_brakeHeldTouch && velocity == 0 && _motion.brakingOnHold) {
      _motion.reset();
    }
    final scaledVelocity = velocity * MediaScrollConfig.speedMultiplier;
    if (outOfRange || !_brakeHeldTouch) {
      super.goBallistic(scaledVelocity);
      return;
    }
    final picture = _pictureVelocity();
    final speed = _matchFlingToPicture(scaledVelocity, picture);
    // Never apply a second drag step during DragEndDetails. The new activity
    // consumes any last input together with the remaining filtered travel.
    if (_motion.pending || speed.abs() >= 1) {
      _startOwnFling(speed);
    } else {
      super.goBallistic(0);
    }
  }

  @override
  void pointerScroll(double delta) {
    if (delta == 0 || !hasPixels) return;
    final scaled = delta * MediaScrollConfig.speedMultiplier;
    if ((pixels <= minScrollExtent && scaled < 0) ||
        (pixels >= maxScrollExtent && scaled > 0)) {
      _stopOwnFling();
      goIdle();
      return;
    }
    // Keep tiny high-precision touchpad movements 1:1 with zero latency.
    if (scaled.abs() < 8.0 && _flingTicker == null) {
      super.pointerScroll(scaled);
      return;
    }
    final velocity = scaled.sign * (scaled.abs() * _wheelFriction + _cutoff);
    if (_flingTicker != null && _isWheelFling && _flingSpeed * scaled > 0) {
      if (_tailDeceleration != 0) {
        final rem = (_tailEnd - pixels).abs();
        _flingSpeed =
            scaled.sign * ((rem + scaled.abs()) * _wheelFriction + _cutoff);
        _tailDeceleration = 0;
      } else {
        _flingSpeed += scaled * _wheelFriction;
      }
      return;
    }
    _cancelStep();
    _motion.reset();
    _startOwnFling(velocity, isWheel: true);
  }

  // ----- Own fling -----
  Ticker? _flingTicker;
  _OwnFlingScrollActivity? _flingActivity;
  double _flingSpeed = 0;
  int? _flingLastMicros;
  double _releaseLead = 0;
  double _flingNominalDt = 0.008;
  double _flingDebt = 0;
  double _tailDeceleration = 0;
  double _tailEnd = 0;
  double _flingPeriod = 0;
  bool _isWheelFling = false;
  static const double _wheelFriction = 7.5;
  static const double _flingFriction = 3.4;
  double get _activeFriction =>
      _isWheelFling ? _wheelFriction : _flingFriction;

  void _updateRefreshRate() {
    final rate = View.of(context.storageContext).display.refreshRate;
    _hz = rate.isFinite && rate >= 30 ? rate : 60;
  }

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    _stopOwnFling();

    _brakeHeldTouch =
        details.kind == PointerDeviceKind.touch && axis == Axis.vertical;
    _cancelStep();
    _motion.reset();
    _updateRefreshRate();
    _lastStep = null;
    _lastStepDt = 1 / _hz;
    _roundingError = 0;
    _recentSteps.clear();
    _recentDts.clear();
    return super.drag(details, dragCancelCallback);
  }

  void _startOwnFling(double velocity, {bool isWheel = false}) {
    _stopOwnFling();
    if (!hasPixels) {
      goIdle();
      return;
    }
    _updateRefreshRate();
    _isWheelFling = isWheel;
    _flingNominalDt = 1 / _hz;
    _flingDebt = 0;
    _tailDeceleration = 0;
    _flingPeriod = _flingNominalDt;
    if (isWheel) _roundingError = 0;
    // Convert the remaining drag distance into time at the release speed.
    // The last pointer batch can be a fraction of a frame. Treating it as
    // one whole frame used to brake the strip for 2-3 frames after lift-off.
    _releaseLead = 0;
    final remaining = _motion.remaining * MediaScrollConfig.speedMultiplier;
    if (!isWheel &&
        velocity.abs() >= _cutoff &&
        remaining * velocity <= 0) {
      _releaseLead = -remaining / velocity;
      // At a lower presentation cadence a steady drag can cover more
      // distance per frame than velocity / refreshRate. Starting at the
      // nominal period would brake for one frame at lift. Seed the existing
      // period ramp from the smallest of three same-direction steps. This
      // changes only how fast we traverse the simulation, not its endpoint.
      if (_recentSteps.length == _recentWindow &&
          velocity.abs() > 2 * _cutoff) {
        var period = 2 * _flingNominalDt;
        for (final step in _recentSteps) {
          period = math.min(period, step / velocity);
        }
        _flingPeriod = math.max(_flingNominalDt, period);
      }
      _motion.reset();
    }
    _flingSpeed = velocity;
    _flingLastMicros = null;
    final activity = _OwnFlingScrollActivity(this, ignorePointer: !isWheel);
    _flingActivity = activity;
    beginActivity(activity);
    _flingTicker = context.vsync.createTicker(_onOwnFlingTick)..start();
  }

  void _onOwnFlingTick(Duration stamp) {
    if (!hasPixels) {
      _stopOwnFling();
      return;
    }
    final micros = stamp.inMicroseconds;
    final last = _flingLastMicros;
    _flingLastMicros = micros;
    var dt = last == null ? _flingNominalDt : (micros - last) / 1000000.0;
    if (dt <= 0 || dt > 0.05) dt = _flingNominalDt;
    // A single late tick must not double the visible step. Repay small
    // timing errors over subsequent ticks, ignoring time spent suspended.
    // A sustained cadence change (e.g. 144 -> 72 Hz) needs its own period.
    {
      final nominal = _flingNominalDt;
      // A third late tick used to jump straight from 1.08x to 2x.
      // Follow sustained cadence changes without a discontinuous switch.
      final elapsed = dt + _flingDebt;
      final desired = (dt + _flingDebt * 0.025).clamp(
        nominal * 0.94,
        nominal * 2.5,
      );
      dt = desired.clamp(_flingPeriod * 0.95, _flingPeriod * 1.02);
      _flingPeriod = dt;
      _flingDebt = (elapsed - dt).clamp(-nominal, nominal);
    }
    final speed = _flingSpeed;
    final before = pixels;
    // Only pointer input is batched. The analytic fling already has a
    // continuous velocity. Integrate a partial tick across the hand-off.
    final drainDrag = _motion.pending;
    var step = drainDrag
        ? _motion.advance(_hz) * MediaScrollConfig.speedMultiplier
        : 0.0;
    if (!drainDrag && speed != 0) {
      final lead = math.min(dt, _releaseLead);
      _releaseLead -= lead;
      final elapsed = dt - lead;
      const cutoff = _cutoff;
      if (speed.abs() > 2 * cutoff || elapsed <= 0) {
        final decay = math.exp(-_activeFriction * elapsed);
        step -= speed * (lead + (1 - decay) / _activeFriction);
        _flingSpeed = speed * decay;
      } else {
        // The previous exponential stopped dead at 60 logical px/s. At
        // twice that speed a constant deceleration matches the exponential's
        // derivative and remaining distance, yet reaches zero continuously.
        if (_tailDeceleration == 0) {
          final start = before - _roundingError + speed * lead;
          final remaining = math.max(
            (speed.abs() - cutoff) / _activeFriction,
            speed.abs() * 0.04,
          );
          final end = start + speed.sign * remaining;
          final ratio = _devicePixelRatio();
          _tailEnd = ratio.isFinite && ratio > 0
              ? (end * ratio).roundToDouble() / ratio
              : end;
          if ((_tailEnd - start) * speed <= 0) _tailEnd = end;
          _tailDeceleration = speed * speed / (2 * (_tailEnd - start));
        }
        final next = speed - _tailDeceleration * elapsed;
        if (speed * next <= 0) {
          step = before - _roundingError - _tailEnd;
          _flingSpeed = 0;
        } else {
          step -= speed * lead + (speed + next) * 0.5 * elapsed;
          _flingSpeed = next;
        }
      }
    }
    final target = before - (step + _roundingError);
    final bounded = target.clamp(minScrollExtent, maxScrollExtent);
    if (bounded != before) setPixels(bounded);
    _roundingError = pixels - bounded;
    if (target != bounded || (_flingSpeed == 0 && !_motion.pending)) {
      _stopOwnFling();
      goIdle();
    }
  }

  void _stopOwnFling() {
    final ticker = _flingTicker;
    _flingTicker = null;
    _flingActivity = null;
    _flingSpeed = 0;
    _flingLastMicros = null;
    _isWheelFling = false;
    _tailDeceleration = 0;
    if (ticker == null) return;
    _motion.reset();
    ticker.stop(canceled: false);
    ticker.dispose();
  }

  /// Frame interval of the last drag frame, in seconds. The fling is primed
  /// with `velocity * this`, so it matches the cadence the drag was running at.
  double _lastStepDt = 0;
  double _lastAppliedStep = 0;

  /// The last few drag frames: signed displacement and the interval that
  /// produced it. Their ratio is the speed the *picture* was moving at, which
  /// is what the eye tracks — the framework's fling velocity is derived from
  /// raw pointer samples and routinely disagrees by 50-80 % in either
  /// direction (measured), which is the "lurch" at release.
  final List<double> _recentSteps = <double>[];
  final List<double> _recentDts = <double>[];

  static const int _recentWindow = 3;
  void _recordStep(double step, double dt) {
    _recentSteps.add(step);
    _recentDts.add(dt);
    if (_recentSteps.length > _recentWindow) {
      _recentSteps.removeAt(0);
      _recentDts.removeAt(0);
    }
  }

  /// Signed speed of the picture over the last [_recentWindow] drag frames.
  ///
  /// A single frame is a bad estimator — Android delivers pointer samples in
  /// batches, so one frame takes 0 px and the next takes 3x — which is exactly
  /// why the window is more than one. Returns 0 when there is nothing to go on.
  double _pictureVelocity() {
    if (_recentSteps.isEmpty) return 0;
    double sum = 0;
    double time = 0;
    for (var i = 0; i < _recentSteps.length; i++) {
      sum += _recentSteps[i];
      // An isolated late drag tick has already had its distance spread
      // across frames. Do not slow the release a second time.
      time += _recentDts[i].clamp(0.85 / _hz, 1.12 / _hz);
    }
    if (time <= 0) return 0;
    return sum / time;
  }

  /// Caps the framework's fling velocity so the first fling frame does not move
  /// further than the frames before it.
  ///
  /// Releasing a drag hands the fling whatever `VelocityTracker` made of the
  /// raw pointer samples. Measured against the picture's own speed on this
  /// device, that number came out anywhere between 0.74x and 1.83x — and the
  /// high side is the "窜一下" at release: the eye is following a picture that
  /// moves a constant amount per frame, and then one frame moves 80 % further
  /// and the next *slows down again* as the fling decays from that inflated
  /// start. Capping near the measured speed keeps the take-off continuous while still letting a
  /// real flick carry (the filter means the picture trails the
  /// pointer slightly, so the tail of a *fast* flick reads a little low).
  ///
  /// Deliberately one-sided: a fling slower than the picture only decelerates,
  /// which reads as the fling doing its job, and lifting the speed would make
  /// short drags coast when the finger meant to stop.
  static double _matchFlingToPicture(double velocity, double picture) {
    if (velocity.abs() <= 1) return velocity;
    // Below this, the window is noise (a near-stopped finger), not a speed.
    if (picture.abs() < 80) return velocity;
    // Opposite signs mean the two disagree about direction, not about speed.
    if (velocity.sign != picture.sign) return velocity;
    final cap = picture.abs() * 1.07 + 12;
    if (velocity.abs() <= cap) return velocity;
    return velocity.sign * cap;
  }
}

class _OwnFlingScrollActivity extends ScrollActivity {
  _OwnFlingScrollActivity(super.delegate, {required this.ignorePointer});

  final bool ignorePointer;

  @override
  bool get isScrolling => true;

  @override
  bool get shouldIgnorePointer => ignorePointer;

  @override
  double get velocity {
    final d = delegate;
    return d is _MediaPosition ? d._flingSpeed : 0;
  }

  @override
  void applyNewDimensions() {}

  @override
  void dispose() {
    final d = delegate;
    if (d is _MediaPosition && identical(d._flingActivity, this)) {
      d._stopOwnFling();
    }
    super.dispose();
  }
}
