import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// The title bar and the scroll view live in separate branches. Publish only
/// threshold crossings and updated category data, never individual scroll ticks.
class CategoryDock extends StatefulWidget {
  const CategoryDock({
    super.key,
    required this.builder,
    required this.headerHeight,
  });

  final Widget Function(bool compact, ScrollController controller) builder;
  final double headerHeight;

  static final _current =
      ValueNotifier<
        ({CategoryDock data, bool pinned, _CategoryDockState owner})?
      >(null);

  static Widget bar() => ValueListenableBuilder(
    valueListenable: _current,
    builder: (_, dock, _) => dock == null || !dock.pinned
        ? const SizedBox.shrink()
        : dock.data.builder(true, dock.owner.controller),
  );

  @override
  State<CategoryDock> createState() => _CategoryDockState();
}

class _CategoryDockState extends State<CategoryDock> {
  final controller = ScrollController();
  bool? _pinned;
  bool _queued = false;
  bool _active = true;

  void _publish() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted || !_active) {
        if (CategoryDock._current.value?.owner == this) {
          CategoryDock._current.value = null;
        }
      } else if (_pinned != null) {
        CategoryDock._current.value = (
          data: widget,
          pinned: _pinned!,
          owner: this,
        );
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    _publish();
  }

  @override
  void didUpdateWidget(CategoryDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _publish();
  }

  @override
  void dispose() {
    _publish();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget? pills;
    const spacer = SliverToBoxAdapter(child: SizedBox(height: 68));
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final pinned =
            constraints.scrollOffset > 0 ||
            constraints.remainingPaintExtent >=
                constraints.viewportMainAxisExtent - widget.headerHeight + 16;
        if (_pinned != pinned) {
          _pinned = pinned;
          _publish();
        }
        if (pinned) return spacer;
        return pills ??= SliverToBoxAdapter(
          child: widget.builder(false, controller),
        );
      },
    );
  }
}

/// Share the gesture arena with the vertical grid and horizontal filter lists.
/// A category change is committed once, on release, never on every drag tick.
class CoverCategorySwipe extends StatefulWidget {
  const CoverCategorySwipe({
    super.key,
    required this.selected,
    required this.onStep,
    required this.child,
  });
  final String? selected;
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  State<CoverCategorySwipe> createState() => _CoverCategorySwipeState();
}

class _CoverCategorySwipeState extends State<CoverCategorySwipe> {
  Offset? _start;
  Offset _delta = Offset.zero;
  String? _origin;
  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final insets = MediaQuery.systemGestureInsetsOf(context);
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _CategoryDrag: GestureRecognizerFactoryWithHandlers<_CategoryDrag>(
          () => _CategoryDrag(),
          (r) => r
            ..left = insets.left
            ..right = width - insets.right
            ..gestureSettings = MediaQuery.gestureSettingsOf(context)
            ..dragStartBehavior = DragStartBehavior.down
            ..onDown = (d) {
              r.startY = d.globalPosition.dy;
            }
            ..onStart = (d) {
              _origin = widget.selected;
              _start = d.globalPosition;
              _delta = Offset.zero;
            }
            ..onUpdate = (d) {
              if (_start != null) _delta = d.globalPosition - _start!;
            }
            ..onCancel = () {
              _start = null;
            }
            ..onEnd = (d) {
              if (_start == null || _origin != widget.selected) return;
              _start = null;
              final dx = _delta.dx, speed = d.primaryVelocity ?? 0;
              if (dx.abs() < _CategoryDrag.dominance * _delta.dy.abs()) return;
              if (dx.abs() >= (width * .14).clamp(56, 112) ||
                  (dx.abs() >= 26 &&
                      speed.abs() >= 500 &&
                      speed.sign == dx.sign)) {
                widget.onStep(dx < 0 ? 1 : -1);
              }
            },
        ),
      },
      child: widget.child,
    );
  }
}

// Apply the direction test before winning the arena. Rejecting only at
// release used to leave the vertical grid with no events after a diagonal start.
class _CategoryDrag extends HorizontalDragGestureRecognizer {
  _CategoryDrag() : super(supportedDevices: const {PointerDeviceKind.touch});

  static const dominance = 1.35;
  late double left, right, startY;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.position.dx > left &&
      event.position.dx < right &&
      super.isPointerAllowed(event);

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind kind,
    double? slop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(kind, slop) &&
      globalDistanceMoved.abs() >=
          dominance * (lastPosition.global.dy - startY).abs();
}

/// Reveal only the active pill on its horizontal axis. Calling the static
/// Scrollable.ensureVisible here would also move the enclosing poster grid.
class ActiveCategoryPill extends StatefulWidget {
  const ActiveCategoryPill({
    super.key,
    required this.selected,
    required this.child,
  });
  final bool selected;
  final Widget child;
  @override
  State<ActiveCategoryPill> createState() => _ActiveCategoryPillState();
}

class _ActiveCategoryPillState extends State<ActiveCategoryPill> {
  @override
  void initState() {
    super.initState();
    if (widget.selected) _reveal();
  }

  @override
  void didUpdateWidget(ActiveCategoryPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.selected) return;
      final position = Scrollable.of(context, axis: Axis.horizontal).position;
      final box = context.findRenderObject()! as RenderBox;
      if (position.isScrollingNotifier.value) return;
      final scrollBox = position.context.storageContext.findRenderObject();
      if (scrollBox is! RenderBox) return;
      final left = box.localToGlobal(Offset.zero, ancestor: scrollBox).dx;
      if (left >= 0 && left + box.size.width <= position.viewportDimension) {
        return;
      }
      position.ensureVisible(
        box,
        alignment: .5,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
