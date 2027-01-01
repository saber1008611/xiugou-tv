import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'app_palette.dart';
import 'app_tokens.dart';

/// Only the translucent background uses a small, softened copy. The hero and
/// detail artwork keep their original image handles and resolution.
class AmbientPosterBackdropController extends ChangeNotifier {
  AmbientPosterBackdropController._();

  static final AmbientPosterBackdropController instance =
      AmbientPosterBackdropController._();

  ui.Image? _baseImage;
  Object? _baseIdentity;

  bool _overrideActive = false;
  ui.Image? _overrideImage;
  Object? _overrideIdentity;

  ui.Image? _previous;

  ui.Image? get currentImage =>
      _overrideActive ? (_overrideImage ?? _baseImage) : _baseImage;
  ui.Image? get previousImage => _previous;

  bool _notifyScheduled = false;

  void _notifySafe() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  /// Updates the base Home/Catalog full-window soft poster backdrop.
  // Record once per poster, never run a full-window blur during scrolling.
  static ui.Image _softCopy(ui.Image source) {
    final ratio = 96 / (source.width > source.height ? source.width : source.height);
    final width = (source.width * ratio).round().clamp(1,96);
    final height = (source.height * ratio).round().clamp(1,96);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(source,
        Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..filterQuality = FilterQuality.low
          ..imageFilter = ui.ImageFilter.blur(sigmaX: 1.25, sigmaY: 1.25, tileMode: TileMode.clamp));
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(width, height);
    } finally {
      picture.dispose();
    }
  }

  void publishFromImage(ui.Image source, {Object? identity}) {
    if (identity != null && identity == _baseIdentity && _baseImage != null) {
      return;
    }
    ui.Image? clone;
    try {
      clone = _softCopy(source);
    } catch (_) {
      return;
    }
    _baseIdentity = identity;
    final outgoing = _baseImage;
    _baseImage = clone;
    if (!_overrideActive) {
      _setPrevious(outgoing);
      _notifySafe();
    } else {
      _safeDispose(outgoing);
    }
  }

  /// Temporarily overrides the full-window soft poster backdrop for the Detail
  /// Page so the movie's own artwork fills the entire window smoothly.
  void publishOverrideFromImage(ui.Image source, {Object? identity}) {
    if (_overrideActive &&
        identity != null &&
        identity == _overrideIdentity &&
        _overrideImage != null) {
      return;
    }
    ui.Image? clone;
    try {
      clone = _softCopy(source);
    } catch (_) {
      return;
    }
    final outgoing = _overrideActive ? (_overrideImage ?? _baseImage) : _baseImage;
    final oldOverride = _overrideImage;
    _overrideActive = true;
    _overrideIdentity = identity;
    _overrideImage = clone;
    _setPrevious(outgoing);
    if (!identical(oldOverride, outgoing)) {
      _safeDispose(oldOverride);
    }
    _notifySafe();
  }

  /// Restores the base Home/Catalog poster backdrop when leaving Detail.
  void clearOverride() {
    if (!_overrideActive) return;
    _overrideActive = false;
    _overrideIdentity = null;
    final outgoing = _overrideImage;
    _overrideImage = null;
    if (outgoing != null) {
      _setPrevious(outgoing);
    }
    _notifySafe();
  }

  void _setPrevious(ui.Image? candidate) {
    if (identical(_previous, candidate)) return;
    final old = _previous;
    _previous = candidate;
    _safeDispose(old);
  }

  void _safeDispose(ui.Image? image) {
    if (image == null) return;
    if (identical(image, _baseImage) ||
        identical(image, _overrideImage) ||
        identical(image, _previous)) {
      return;
    }
    try {
      image.dispose();
    } catch (_) {}
  }

  void releasePrevious() {
    final old = _previous;
    _previous = null;
    _safeDispose(old);
  }
}

/// Root-level persistent full-window soft poster backdrop matching VeneraX:
/// thumbnail `BoxFit.cover` artwork inside a static `RepaintBoundary`
/// beneath a clean `0.52 -> 0.72` surface wash gradient + subtle diagonal sheen.
class GlobalAmbientBackdrop extends StatefulWidget {
  const GlobalAmbientBackdrop({super.key});

  @override
  State<GlobalAmbientBackdrop> createState() => _GlobalAmbientBackdropState();
}

class _GlobalAmbientBackdropState extends State<GlobalAmbientBackdrop>
    with SingleTickerProviderStateMixin {
  final _ctrl = AmbientPosterBackdropController.instance;
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 360),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _ctrl.releasePrevious();
      }
    });

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onBackdropChanged);
  }

  void _onBackdropChanged() {
    if (!mounted) return;
    if (_ctrl.previousImage != null && !AppMotion.reduced(context)) {
      _fade.forward(from: 0);
    } else {
      _fade.value = 1;
      _ctrl.releasePrevious();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onBackdropChanged);
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final light = palette.brightness == Brightness.light;
    final highContrast = MediaQuery.highContrastOf(context);
    if (highContrast) {
      return ColoredBox(color: palette.bg);
    }
    return RepaintBoundary(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _GlobalAmbientPainter(
            controller: _ctrl,
            fade: _fade,
            light: light,
            baseBg: palette.bg,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _GlobalAmbientPainter extends CustomPainter {
  _GlobalAmbientPainter({
    required this.controller,
    required this.fade,
    required this.light,
    required this.baseBg,
  }) : super(repaint: fade);

  final AmbientPosterBackdropController controller;
  final Animation<double> fade;
  final bool light;
  final Color baseBg;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = baseBg);

    final current = controller.currentImage;
    if (current != null) {
      final quality =
          Platform.isWindows ? FilterQuality.low : FilterQuality.medium;
      final previous = controller.previousImage;
      final t =
          previous == null ? 1.0 : Curves.easeOutCubic.transform(fade.value);
      if (previous != null && t < 1.0) {
        paintImage(
          canvas: canvas,
          rect: rect,
          image: previous,
          alignment: Alignment.topCenter,
          fit: BoxFit.cover,
          filterQuality: quality,
        );
      }
      paintImage(
        canvas: canvas,
        rect: rect,
        image: current,
        alignment: Alignment.topCenter,
        fit: BoxFit.cover,
        filterQuality: quality,
        opacity: t,
      );
    }

    // Exact VeneraX dual wash: soft full-window poster under 0.52 -> 0.72
    // surface gradient + soft diagonal specular sheen.
    final wash = light
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              baseBg.withValues(alpha: 0.52),
              baseBg.withValues(alpha: 0.72),
            ],
          )
        : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF0B0E16).withValues(alpha: 0.58),
              const Color(0xFF090C13).withValues(alpha: 0.78),
            ],
          );
    canvas.drawRect(rect, Paint()..shader = wash.createShader(rect));

    final sheen = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Colors.white.withValues(alpha: 0.06),
        Colors.transparent,
      ],
    );
    canvas.drawRect(rect, Paint()..shader = sheen.createShader(rect));
  }

  @override
  bool shouldRepaint(_GlobalAmbientPainter oldDelegate) =>
      controller.currentImage != oldDelegate.controller.currentImage ||
      light != oldDelegate.light ||
      baseBg != oldDelegate.baseBg;
}
