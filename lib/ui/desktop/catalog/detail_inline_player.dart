import '../../theme/xtv_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../player/buffering_speed_label.dart';
import '../player/flow_controls.dart';
import '../player/player_taps.dart';
import '../player/video_resolution_badge.dart';
import '../player/danmaku_layer.dart';
import '../../../core/danmaku/danmaku_controller.dart';
import '../../../core/danmaku/danmaku_settings.dart';

import '../../../core/player/models/player_state.dart';
import '../../../core/player/mpv_player_engine.dart';
import '../../../core/player/playback_intent.dart';
import '../../theme/app_palette.dart';
import '../../theme/app_tokens.dart';
import '../dialogs/history_sections.dart' show formatPlaybackTime;

/// Adaptive-ratio windowed player embedded inside the redesigned Detail Page.
///
/// Supports both **16:9 landscape videos** and **9:16 portrait short dramas**
/// smoothly, seamlessly shares the underlying [MpvPlayerEngine] with the
/// fullscreen player (`attachVideoSurface == false` detaches immediately so
/// only one `Video` widget is ever bound to a `VideoController`), and reports
/// [VideoDimensions] upstream so the adjacent episode panel stays height-synced.
class DetailInlinePlayer extends StatefulWidget {
  const DetailInlinePlayer({
    super.key,
    required this.engine,
    required this.activeSpec,
    required this.prepareIntent,
    required this.attachVideoSurface,
    required this.fallbackArtwork,
    this.episodeTitle,
    this.sourceName,
    this.canPrev = false,
    this.canNext = false,
    this.onPrev,
    this.onNext,
    this.onFullscreen,
    this.onBack,
    this.showResolution = false,
    this.danmaku,
    this.danmakuSettings = DanmakuSettings.defaults,
    this.onToggleDanmaku,
    this.onRetryPrepare,
    this.onPlayDefault,
    this.onDimensionsChanged,
    this.isDetailLoading = false,
    this.detailLoadError,
    this.onRetryDetailLoad,
    this.speedBadge,
  });

  final MpvPlayerEngine engine;
  final bool showResolution;
  final MediaPlaySpec? activeSpec;
  final PlaybackIntent? prepareIntent;
  final bool attachVideoSurface;
  final Widget fallbackArtwork;
  final String? episodeTitle;
  final String? sourceName;
  final bool canPrev;
  final bool canNext;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onFullscreen;
  final VoidCallback? onBack, onToggleDanmaku;
  final DanmakuController? danmaku;
  final DanmakuSettings danmakuSettings;
  final VoidCallback? onRetryPrepare;
  final VoidCallback? onPlayDefault;
  final ValueChanged<VideoDimensions>? onDimensionsChanged;
  final bool isDetailLoading;
  final String? detailLoadError;
  final VoidCallback? onRetryDetailLoad;
  final Widget? speedBadge;

  @override
  State<DetailInlinePlayer> createState() => _DetailInlinePlayerState();
}

class _DetailInlinePlayerState extends State<DetailInlinePlayer> {
  static const _speeds = [1.0, 1.25, 1.5, 2.0];

  StreamSubscription<PlaybackStatus>? _statusSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<double>? _volumeSub;
  StreamSubscription<double>? _rateSub;
  StreamSubscription<VideoDimensions>? _dimSub;

  Timer? _hideTimer;
  bool _showControls = true;
  bool _hovering = false;
  bool _dragging = false;
  double _dragValue = 0;

  PlaybackStatus _status = PlaybackStatus.idle;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 100;
  double _rate = 1.0;
  VideoDimensions _dimensions = const VideoDimensions();

  @override
  void initState() {
    super.initState();
    _bindEngine(widget.engine);
    _scheduleHide();
  }

  @override
  void didUpdateWidget(covariant DetailInlinePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.engine, widget.engine)) {
      _unbindEngine();
      _bindEngine(widget.engine);
    }
    if (oldWidget.activeSpec != widget.activeSpec ||
        oldWidget.prepareIntent != widget.prepareIntent) {
      _showControls = true;
      _scheduleHide();
      final currentDim = widget.engine.dimensions;
      if (currentDim.width != _dimensions.width ||
          currentDim.height != _dimensions.height) {
        _dimensions = currentDim;
        if (currentDim.width > 0 && currentDim.height > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onDimensionsChanged?.call(currentDim);
          });
        }
      }
    }
  }

  void _bindEngine(MpvPlayerEngine engine) {
    _status = engine.status;
    _position = engine.position;
    _duration = engine.duration;
    _volume = engine.volume;
    _rate = engine.rate;
    _dimensions = engine.dimensions;
    if (_dimensions.width > 0 && _dimensions.height > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onDimensionsChanged?.call(_dimensions);
      });
    }

    _statusSub = engine.statusStream.listen((s) {
      if (!mounted) return;
      setState(() => _status = s);
      if (s == PlaybackStatus.playing) {
        _scheduleHide();
      } else {
        _hideTimer?.cancel();
        if (!_showControls) setState(() => _showControls = true);
      }
    });
    _positionSub = engine.positionStream.listen((pos) {
      if (!mounted || _dragging) return;
      if ((pos - _position).inMilliseconds.abs() >= 250 ||
          pos == Duration.zero) {
        if (_showControls || _status != PlaybackStatus.playing) {
          setState(() => _position = pos);
        } else {
          _position = pos;
        }
      }
    });
    _durationSub = engine.durationStream.listen((dur) {
      if (!mounted || dur == _duration) return;
      setState(() => _duration = dur);
    });
    _volumeSub = engine.volumeStream.listen((v) {
      if (!mounted || v == _volume) return;
      setState(() => _volume = v);
    });
    _rateSub = engine.rateStream.listen((r) {
      if (!mounted || r == _rate) return;
      setState(() => _rate = r);
    });
    _dimSub = engine.dimensionsStream.listen((dim) {
      if (!mounted) return;
      final changed =
          dim.width != _dimensions.width || dim.height != _dimensions.height;
      if (!changed) return;
      setState(() => _dimensions = dim);
      if (dim.width > 0 && dim.height > 0) {
        widget.onDimensionsChanged?.call(dim);
      }
    });
  }

  void _unbindEngine() {
    _statusSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _volumeSub?.cancel();
    _rateSub?.cancel();
    _dimSub?.cancel();
    _statusSub = null;
    _positionSub = null;
    _durationSub = null;
    _volumeSub = null;
    _rateSub = null;
    _dimSub = null;
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_status != PlaybackStatus.playing || _dragging || _hovering) return;
    _hideTimer = Timer(const Duration(milliseconds: 3200), () {
      if (!mounted || _status != PlaybackStatus.playing || _dragging) return;
      setState(() => _showControls = false);
    });
  }

  void _revealControls() {
    if (!_showControls) {
      setState(() => _showControls = true);
    }
    _scheduleHide();
  }

  final _taps = PlayerTaps();

  void _toggleControls() {
    if (widget.activeSpec == null || widget.prepareIntent != null) return;
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  void _togglePlayPause() {
    if (widget.activeSpec == null) {
      widget.onPlayDefault?.call();
      return;
    }
    if (_status == PlaybackStatus.playing) {
      unawaited(widget.engine.pause());
    } else {
      unawaited(widget.engine.resume());
    }
    _revealControls();
  }

  void _cycleSpeed() {
    final currentIdx = _speeds.indexWhere((s) => (s - _rate).abs() < 0.05);
    final next = _speeds[(currentIdx + 1) % _speeds.length];
    unawaited(widget.engine.setRate(next));
    _revealControls();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _unbindEngine();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasSpec = widget.activeSpec != null;
    final intent = widget.prepareIntent;
    final isPreparing = intent != null && !intent.isFailed;
    final isPrepareFailed = intent != null && intent.isFailed;
    final showVideo = widget.attachVideoSurface && hasSpec && intent == null;
    final isPortrait =
        _dimensions.width > 0 &&
        _dimensions.height > 0 &&
        _dimensions.height > _dimensions.width;
    final controlsVisible =
        showVideo &&
        intent == null &&
        (_showControls || _status != PlaybackStatus.playing);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: const BoxDecoration(color: Color(0xFF07090F)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1,
            ),
          ),
          child: MouseRegion(
            onEnter: (_) {
              _hovering = true;
              _revealControls();
            },
            onHover: (_) {
              _hovering = true;
              _revealControls();
            },
            onExit: (_) {
              _hovering = false;
              _scheduleHide();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Soft backdrop fill behind portrait videos or idle/prepare state.
                if (showVideo && isPortrait)
                  Opacity(opacity: 0.28, child: widget.fallbackArtwork)
                else if (!showVideo)
                  widget.fallbackArtwork,

                // Active video surface (ONLY mounted while inline mode owns it).
                if (showVideo) RepaintBoundary(child: _buildVideoSurface()),
                if (showVideo && widget.danmaku != null)
                  IgnorePointer(
                    child: ValueListenableBuilder(
                      valueListenable: widget.danmaku!,
                      builder: (_, state, _) {
                        final track = state.track;
                        if (track == null ||
                            state.phase != DanmakuLoadPhase.ready) {
                          return const SizedBox.shrink();
                        }
                        return DanmakuLayer(
                          key: ValueKey(state.requestKey),
                          track: track,
                          positionStream: widget.engine.positionStream,
                          initialPosition: widget.engine.position,
                          playing: _status == PlaybackStatus.playing,
                          rate: _rate,
                          settings: widget.danmakuSettings,
                        );
                      },
                    ),
                  ),

                // Darkening veil when preparing / failed / idle.
                if (!showVideo || isPreparing || isPrepareFailed)
                  const DecoratedBox(
                    decoration: BoxDecoration(color: Color(0x5205070D)),
                  ),

                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => _taps.release(details, _toggleControls,
                      hasSpec ? widget.onFullscreen : widget.onPlayDefault),
                  onTapCancel: _taps.cancel,
                ),

                // Status overlays (detail loading / preparing / buffering / error / idle play).
                if (widget.detailLoadError != null && !hasSpec && !isPreparing)
                  _buildErrorOverlay(
                    widget.detailLoadError!,
                    onRetry: widget.onRetryDetailLoad,
                  )
                else if (widget.isDetailLoading && !hasSpec && !isPreparing)
                  _buildStatusPill('正在获取剧集与播放链接…')
                else if (isPrepareFailed)
                  _buildErrorOverlay(
                    intent.error ?? '播放加载失败',
                    onRetry: widget.onRetryPrepare ?? widget.onPlayDefault,
                  )
                else if (isPreparing)
                  _buildStatusPill(
                    intent.subtitle?.trim().isNotEmpty == true
                        ? '正在准备播放 ${intent.subtitle}…'
                        : '正在准备播放…',
                  )
                else if (hasSpec && _status == PlaybackStatus.error)
                  _buildErrorOverlay(
                    widget.engine.currentError ?? '视频播放失败',
                    onRetry: widget.onRetryPrepare ?? widget.onPlayDefault,
                  )
                else if (hasSpec && _status == PlaybackStatus.buffering)
                  _buildStatusPill('缓冲中…')
                else if (!hasSpec && widget.onPlayDefault != null)
                  Center(
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.22),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.45),
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: widget.onPlayDefault,
                        child: const SizedBox(
                          width: 64,
                          height: 64,
                          child: Icon(
                            XtvIcons.play,
                            size: 38,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),

                // Frosted top & bottom interactive controls overlay.
                IgnorePointer(
                  ignoring: !controlsVisible,
                  child: AnimatedOpacity(
                    opacity: controlsVisible ? 1 : 0,
                    duration: AppMotion.durationOf(context, const Duration(milliseconds: 140)),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (showVideo &&
                            intent == null &&
                            _status != PlaybackStatus.error)
                          Positioned(
                            left: 12,
                            top: 54,
                            child: IgnorePointer(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PlayerSpeedBadge(
                                    engine: widget.engine,
                                    active: controlsVisible,
                                  ),
                                  if (widget.showResolution) ...[
                                    const SizedBox(height: 6),
                                    VideoResolutionBadge(_dimensions),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        Align(
                          alignment: Alignment.topCenter,
                          child: _buildTopBar(),
                        ),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: _buildBottomBar(),
                        ),
                        if (showVideo &&
                            _status != PlaybackStatus.error &&
                            widget.activeSpec?.isLive != true)
                          FlowShortcuts(
                            widget.engine,
                            toggle: _togglePlayPause,
                            back: widget.onBack,
                            onAction: _revealControls,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoSurface() => ValueListenableBuilder(
    valueListenable: widget.engine.embeddedSession,
    builder: (context, session, _) {
      if (session != null) {
        final ratio = _dimensions.aspectRatio;
        return Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: ratio,
                child: Texture(
                  key: ValueKey(
                    'detail-embedded-video-${session.backend.name}',
                  ),
                  textureId: session.textureId,
                ),
              ),
            ),
            Align(
              alignment: const Alignment(0, .78),
              child: ValueListenableBuilder<String>(
                valueListenable: widget.engine.embeddedSubtitleText,
                builder: (_, text, _) => Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    shadows: [Shadow(color: Colors.black, blurRadius: 5)],
                  ),
                ),
              ),
            ),
          ],
        );
      }
      return MpvPicture(widget.engine);
    },
  );

  Widget _buildStatusPill(String text) => Center(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xAA0C101A),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 0.85,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: AppType.label,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          widget.speedBadge ?? BufferingSpeedLabel(engine: widget.engine),
        ],
      ),
    ),
  );

  Widget _buildErrorOverlay(String message, {VoidCallback? onRetry}) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xCC0D111C),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.18),
            width: 0.9,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              XtvIcons.circleAlert,
              color: Color(0xFFFF8A80),
              size: 28,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: AppType.label,
                height: 1.45,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(XtvIcons.refreshCw, size: 18),
                label: const Text('重试'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.22),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _buildTopBar() {
    final title = [
      widget.activeSpec?.title,
      widget.episodeTitle,
      widget.sourceName,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).toSet().join(' · ');
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xAE000000), Colors.transparent],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 2, 10, 10),
        child: Row(
          children: [
            if (widget.onBack != null)
              IconButton(
                tooltip: '返回',
                onPressed: widget.onBack,
                icon: const Icon(
                  XtvIcons.arrowLeft,
                  size: 20,
                  color: Colors.white,
                ),
              ),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (widget.activeSpec?.isLive != true)
              SkipIntroArrow(widget.engine),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final totalMs = _duration.inMilliseconds;
    final posMs = _dragging
        ? _dragValue.round().clamp(0, totalMs > 0 ? totalMs : 0)
        : _position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 0);
    final sliderMax = totalMs > 0 ? totalMs.toDouble() : 1.0;
    final sliderVal = totalMs > 0
        ? posMs.toDouble().clamp(0.0, sliderMax)
        : 0.0;
    final muted = _volume <= 0;
    final speedLabel = _rate == _rate.roundToDouble()
        ? '${_rate.toInt()}.0x'
        : '${_rate}x';

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xD8000000), Color(0x66000000), Color(0x00000000)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: AppPalette.dark.accent,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.28),
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: sliderVal,
                min: 0,
                max: sliderMax,
                onChangeStart: totalMs > 0
                    ? (v) {
                        _dragging = true;
                        _dragValue = v;
                        _hideTimer?.cancel();
                      }
                    : null,
                onChanged: totalMs > 0
                    ? (v) => setState(() => _dragValue = v)
                    : null,
                onChangeEnd: totalMs > 0
                    ? (v) {
                        _dragging = false;
                        unawaited(
                          widget.engine.seek(Duration(milliseconds: v.round())),
                        );
                        _scheduleHide();
                      }
                    : null,
              ),
            ),
            LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  IconButton(
                    tooltip: _status == PlaybackStatus.playing ? '暂停' : '播放',
                    icon: Icon(
                      _status == PlaybackStatus.playing
                          ? XtvIcons.pause
                          : XtvIcons.play,
                      color: Colors.white,
                    ),
                    iconSize: 22,
                    visualDensity: VisualDensity.compact,
                    onPressed: _togglePlayPause,
                  ),
                  if (box.maxWidth > 520 &&
                      (widget.canPrev || widget.canNext)) ...[
                    IconButton(
                      tooltip: '上一集',
                      icon: Icon(
                        XtvIcons.skipBack,
                        color: widget.canPrev
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.35),
                      ),
                      iconSize: 20,
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.canPrev ? widget.onPrev : null,
                    ),
                    IconButton(
                      tooltip: '下一集',
                      icon: Icon(
                        XtvIcons.skipForward,
                        color: widget.canNext
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.35),
                      ),
                      iconSize: 20,
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.canNext ? widget.onNext : null,
                    ),
                  ],
                  const SizedBox(width: 4),
                  Expanded(
                    child: box.maxWidth <= 330
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${formatPlaybackTime(posMs)} / ${formatPlaybackTime(totalMs)}',
                                style: const TextStyle(
                                  color: Color(0xE6FFFFFF),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: AppType.numbers,
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (box.maxWidth >= 240 && widget.onToggleDanmaku != null)
                    IconButton(
                      tooltip: widget.danmaku == null ? '开启弹幕' : '关闭弹幕',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        XtvIcons.messageSquareText,
                        size: 19,
                        color: widget.danmaku == null
                            ? Colors.white
                            : const Color(0xFF66CFFF),
                      ),
                      onPressed: widget.onToggleDanmaku,
                    ),
                  if (box.maxWidth >= 205 && widget.attachVideoSurface)
                    FlowMediaActions(widget.engine),
                  if (box.maxWidth >= 270)
                    TextButton(
                      onPressed: _cycleSpeed,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: const Size(42, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppType.numbers,
                        ),
                      ),
                      child: Text(speedLabel),
                    ),
                  if (box.maxWidth > 430)
                    IconButton(
                      tooltip: muted ? '取消静音' : '静音',
                      icon: Icon(
                        muted ? XtvIcons.volumeX : XtvIcons.volume2,
                        color: Colors.white,
                      ),
                      iconSize: 20,
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        unawaited(widget.engine.setVolume(muted ? 100 : 0));
                        _revealControls();
                      },
                    ),
                  if (widget.onFullscreen != null)
                    IconButton(
                      key: const ValueKey('detail-inline-fullscreen'),
                      tooltip: '全屏播放',
                      icon: const Icon(XtvIcons.maximize, color: Colors.white),
                      iconSize: 24,
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onFullscreen,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
