// Adapted from saber1008611/VeneraX 4.43.3 (GPL-3.0), cover_activity.dart.
import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// One signal for all list implementations, including wheel scrolling and
/// nested grids. Do not listen to isScrollingNotifier: a finger held still
/// can keep it true for an arbitrarily long time.
class CoverActivity extends StatefulWidget {
  const CoverActivity({super.key, required this.child});

  final Widget child;
  static final _active = <_CoverActivityState>{};
  static Completer<void>? _idle;
  static bool get moving => _active.isNotEmpty;

  static Future<void> get idle =>
      moving ? (_idle ??= Completer<void>()).future : Future<void>.value();

  @override
  State<CoverActivity> createState() => _CoverActivityState();
}

class _CoverActivityState extends State<CoverActivity> {
  static const _quiet = Duration(milliseconds: 80);
  Timer? _timer;
  bool _updated = false;

  bool _observe(ScrollNotification event) {
    if (event is ScrollUpdateNotification && event.scrollDelta != 0) {
      if (_timer == null) {
        CoverActivity._active.add(this);
        _timer = Timer(_quiet, _check);
      } else {
        _updated = true;
      }
    }
    return false;
  }

  void _check() {
    if (_updated) {
      _updated = false;
      _timer = Timer(_quiet, _check);
    } else {
      _stop();
    }
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (CoverActivity._active.remove(this) && !CoverActivity.moving) {
      CoverActivity._idle?.complete();
      CoverActivity._idle = null;
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _observe,
        child: widget.child,
      );
}

/// Limit starts, not cache lookups. One callback per burst for the entire
/// application. There is no ticker while idle and no per-request timer.
class CoverFrameBudget {
  static final decodes = CoverFrameBudget();
  final _waiting = Queue<Completer<void>>();
  int _used = 0;

  int get _limit => CoverActivity.moving ? 1 : 2;

  Future<void>? acquire() {
    if (!SchedulerBinding.instance.framesEnabled) return null;
    if (_used == 0) SchedulerBinding.instance.scheduleFrameCallback(_reset);
    if (_used < _limit) {
      _used++;
      return null;
    }
    final ready = Completer<void>();
    _waiting.addLast(ready);
    return ready.future;
  }

  void _reset(Duration _) {
    _used = 0;
    while (_used < _limit && _waiting.isNotEmpty) {
      _used++;
      _waiting.removeFirst().complete();
    }
    if (_used > 0) SchedulerBinding.instance.scheduleFrameCallback(_reset);
  }
}

/// Delay mounting cold posters, without delaying a decoded cache hit.
/// Adapted from VeneraX components/comic.dart. 修狗TV resize keys are tuples.
class ScheduledPoster extends StatefulWidget {
  const ScheduledPoster({
    super.key,
    required this.image,
    required this.placeholder,
  });
  final Image image;
  final Widget placeholder;

  @override
  State<ScheduledPoster> createState() => _ScheduledPosterState();
}

class _ScheduledPosterState extends State<ScheduledPoster> {
  static final _waiting = <_ScheduledPosterState>{};
  Object? _cacheKey;
  static int? _callback;
  static int _started = 0;
  bool _ready = false;

  // A cold first layout can build two entire viewports before the first
  // scroll notification. Share the same allowance with the queued cells.
  static bool get _hasRoom => _started < (CoverActivity.moving ? 1 : 4);

  static void _chargeStart() {
    if (_started++ == 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _started = 0);
    }
  }

  static void _schedule() {
    if (_waiting.isNotEmpty) {
      _callback ??= SchedulerBinding.instance.scheduleFrameCallback(_drain);
    }
  }

  static void _drain(Duration _) {
    _callback = null;
    final moving = CoverActivity.moving;
    final cache = PaintingBinding.instance.imageCache;
    var checks = math.min(_waiting.length, 4);
    while (checks-- > 0 && _hasRoom) {
      final cell = _waiting.first;
      final cached =
          cell._cacheKey != null && cache.containsKey(cell._cacheKey!);
      if (moving && !cached) {
        if (cache.pendingImageCount >= 8) break;
        if (Scrollable.recommendDeferredLoadingForContext(cell.context)) {
          // A fast fling in one viewport must not block a second grid.
          _waiting.remove(cell);
          _waiting.add(cell);
          continue;
        }
      }
      _waiting.remove(cell);
      if (!cached) _chargeStart();
      cell.setState(() => cell._ready = true);
    }
    _schedule();
  }

  void _resolve() {
    _waiting.remove(this);
    _ready = false;
    _cacheKey = null;
    final provider = widget.image.image;
    var synchronous = true;
    void accept(Object? key) {
      if (!mounted || widget.image.image != provider) return;
      _cacheKey = key;
      final cached =
          key != null && PaintingBinding.instance.imageCache.containsKey(key);
      if (cached || (!CoverActivity.moving && _waiting.isEmpty && _hasRoom)) {
        if (!cached) _chargeStart();
        _ready = true;
        if (!synchronous) setState(() {});
      } else {
        _waiting.add(this);
        _schedule();
      }
    }

    provider
        .obtainKey(createLocalImageConfiguration(context))
        .then<void>(
          accept,
          onError: (Object error, StackTrace stack) => accept(null),
        );
    synchronous = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ScheduledPoster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image.image != widget.image.image) _resolve();
  }

  @override
  void dispose() {
    _waiting.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? widget.image : widget.placeholder;
}

/// Keep the underlying provider's exact cache key and limit only cold decodes.
class GridPosterProvider extends ImageProvider<Object> {
  const GridPosterProvider(this.source);
  final ImageProvider source;
  @override
  Future<Object> obtainKey(ImageConfiguration configuration) =>
      source.obtainKey(configuration);

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) =>
      source.loadImage(key, (buffer, {getTargetSize}) async {
        final slot = CoverFrameBudget.decodes.acquire();
        if (slot != null) await slot;
        return decode(buffer, getTargetSize: getTargetSize);
      });

  @override
  bool operator ==(Object other) =>
      other is GridPosterProvider && other.source == source;
  @override
  int get hashCode => source.hashCode;
}
