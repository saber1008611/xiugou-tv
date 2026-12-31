import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/settings/models/appearance_preferences.dart';
import 'app_palette.dart';
import 'app_tokens.dart';

/// VeneraX-inspired 3-tier frosted glass preset.
///
/// Only floating surfaces sample the backdrop in [clear] mode, and [IosGlassMotion]
/// suspends live blur back to [semi] while scrolling so lists stay at full FPS.
enum IosGlassStyle {
  clear('高透', 10),
  semi('半透', 0),
  off('关闭', 0);

  const IosGlassStyle(this.label, this.sigma);

  final String label;
  final double sigma;

  static IosGlassStyle fromMode(GlassEffectMode mode) => switch (mode) {
    GlassEffectMode.clear => IosGlassStyle.clear,
    GlassEffectMode.semi => IosGlassStyle.semi,
    GlassEffectMode.off => IosGlassStyle.off,
  };

  static IosGlassStyle of(BuildContext context) =>
      MediaQuery.maybeHighContrastOf(context) == true
      ? off
      : Theme.of(context).extension<IosGlassTheme>()?.style ?? semi;

  Color tint(
    ColorScheme colors, {
    bool card = false,
    bool pop = false,
    bool overArtwork = false,
  }) {
    if (overArtwork) {
      return switch (this) {
        IosGlassStyle.semi => const Color(0x9E111319),
        IosGlassStyle.clear => const Color(0x78111319),
        IosGlassStyle.off => const Color(0xCC111319),
      };
    }
    if (this == off) return colors.surface;
    final dark = colors.brightness == Brightness.dark;
    final base = dark ? const Color(0xFF14161D) : Colors.white;
    if (pop) {
      return Color.lerp(base, colors.surface, .18)!.withValues(
        alpha: this == semi ? (dark ? .95 : .96) : (dark ? .82 : .80),
      );
    }
    final alpha = (card ? .42 : .57) + (dark ? .08 : 0);
    return Color.lerp(
      base,
      colors.surface,
      .24,
    )!.withValues(alpha: this == semi ? .73 + .24 * alpha : alpha);
  }
}

class IosGlassTheme extends ThemeExtension<IosGlassTheme> {
  const IosGlassTheme(this.style);

  final IosGlassStyle style;

  @override
  IosGlassTheme copyWith({IosGlassStyle? style}) =>
      IosGlassTheme(style ?? this.style);

  @override
  IosGlassTheme lerp(IosGlassTheme? other, double t) =>
      other == null || t < .5 ? this : other;
}

/// Observes scroll and drag gestures so [IosGlassStyle.clear] temporarily
/// degrades to [IosGlassStyle.semi] while content moves underneath.
class IosGlassMotion extends StatefulWidget {
  const IosGlassMotion({required this.child, super.key});

  final Widget child;

  static bool moving(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_IosGlassActivity>()
          ?.notifier
          ?.value ??
      false;

  @override
  State<IosGlassMotion> createState() => _IosGlassMotionState();
}

class _IosGlassActivity extends InheritedNotifier<ValueNotifier<bool>> {
  const _IosGlassActivity({required super.notifier, required super.child});
}

class _IosGlassMotionState extends State<IosGlassMotion> {
  final _moving = ValueNotifier(false);
  Timer? _timer;
  bool _updated = false;
  static const _interval = Duration(milliseconds: 110);

  void _checkIdle() {
    if (_updated) {
      _updated = false;
      _timer = Timer(_interval, _checkIdle);
    } else {
      _timer = null;
      _moving.value = false;
    }
  }

  bool _observe(ScrollNotification notification) {
    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      _markMoving();
    }
    return false;
  }

  void _markMoving() {
    if (_timer != null) {
      _updated = true;
      return;
    }
    _timer = Timer(_interval, _checkIdle);
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _timer != null) _moving.value = true;
      });
    } else {
      _moving.value = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _moving.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = IosGlassStyle.of(context) == IosGlassStyle.clear;
    return NotificationListener<ScrollNotification>(
      onNotification: track ? _observe : (_) => false,
      child: Listener(
        onPointerMove: !track
            ? null
            : (event) {
                if (_timer == null && event.delta.distanceSquared > 1) {
                  _markMoving();
                }
              },
        child: _IosGlassActivity(notifier: _moving, child: widget.child),
      ),
    );
  }
}

/// Low-overhead frosted surface modeled directly on VeneraX's `GlassSurface`.
///
/// - [IosGlassStyle.clear]: live `BackdropFilter(sigma: 10)` that pauses during scrolling.
/// - [IosGlassStyle.semi]: zero blur GPU pass; translucent 3-stop gradient + specular edge.
/// - [IosGlassStyle.off]: crisp opaque surface with hairline border.
class IosGlassSurface extends StatelessWidget {
  const IosGlassSurface({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(22)),
    this.blur = true,
    this.elevated = false,
    this.style,
    this.fallback,
    this.edge = true,
    this.floating = false,
    this.suspendBlur = false,
    this.pop = false,
    this.overArtwork = false,
    this.borderSide,
  });

  final Widget child;
  final BorderRadius radius;
  final bool blur;
  final bool elevated;
  final bool edge;
  final bool floating;
  final bool suspendBlur;
  final bool pop;
  final bool overArtwork;
  final IosGlassStyle? style;
  final Color? fallback;
  final Border? borderSide;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final effect = style ?? IosGlassStyle.of(context);
    final dark = overArtwork || colors.brightness == Brightness.dark;
    final active = overArtwork || effect != IosGlassStyle.off;
    final moving =
        effect == IosGlassStyle.clear &&
        (suspendBlur || (floating && IosGlassMotion.moving(context)));
    final surface = moving ? IosGlassStyle.semi : effect;
    final tint = surface.tint(
      colors,
      card: !blur,
      pop: pop,
      overArtwork: overArtwork,
    );
    final edgeColor = overArtwork
        ? Colors.white.withValues(alpha: .22)
        : Colors.white.withValues(alpha: dark ? .16 : .78);
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        color: active ? null : fallback ?? colors.surfaceContainerHigh,
        gradient: overArtwork
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(alpha: .06),
                    tint,
                  ),
                  tint,
                ],
              )
            : active
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(alpha: dark ? .07 : .20),
                    tint,
                  ),
                  tint,
                  Color.alphaBlend(
                    colors.primary.withValues(alpha: dark ? .05 : .04),
                    tint,
                  ),
                ],
              )
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: child,
      ),
    );
    if (blur && effect == IosGlassStyle.clear && !moving) {
      body = BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: effect.sigma,
          sigmaY: effect.sigma,
          tileMode: TileMode.clamp,
        ),
        child: body,
      );
    }
    final panel = Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: elevated && surface != IosGlassStyle.off
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .36 : .11),
                  blurRadius: surface == IosGlassStyle.semi ? 18 : 22,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .18 : .04),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ]
            : elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .28 : .08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      foregroundDecoration: borderSide != null
          ? BoxDecoration(borderRadius: radius, border: borderSide)
          : !edge
          ? null
          : BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                width: .85,
                color: active ? edgeColor : colors.outlineVariant,
              ),
            ),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
    return effect == IosGlassStyle.semi && floating && elevated
        ? RepaintBoundary(child: panel)
        : panel;
  }
}

/// Compact Apple iOS segmented control with smooth pill indicator.
class IosSegmentedControl<T> extends StatelessWidget {
  const IosSegmentedControl({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<({T value, String label})> options;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dark = p.brightness == Brightness.dark;
    final thumbColor = dark ? const Color(0xFF3A3A3C) : Colors.white;
    final trackColor = dark
        ? const Color(0xFF767680).withValues(alpha: .28)
        : const Color(0xFF767680).withValues(alpha: .14);
    final selectedIndex = options.indexWhere((o) => o.value == value);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: IntrinsicWidth(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < options.length; i++)
                _IosSegmentButton(
                  label: options[i].label,
                  selected: i == selectedIndex,
                  thumbColor: thumbColor,
                  dark: dark,
                  enabled: onChanged != null,
                  onTap: onChanged == null
                      ? null
                      : () => onChanged!(options[i].value),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosSegmentButton extends StatelessWidget {
  const _IosSegmentButton({
    required this.label,
    required this.selected,
    required this.thumbColor,
    required this.dark,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color thumbColor;
  final bool dark;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: AppMotion.durationOf(context, AppMotion.fast),
          curve: AppMotion.ease,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? thumbColor : Colors.transparent,
            borderRadius: BorderRadius.circular(8.5),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? .30 : .12),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: !enabled
                  ? p.t3
                  : selected
                  ? p.t1
                  : p.t2,
            ),
          ),
        ),
      ),
    );
  }
}
