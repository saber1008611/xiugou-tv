import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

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
    this.onRetryPrepare,
    this.onPlayDefault,
    this.onDimensionsChanged,
  });

  final MpvPlayerEngine engine;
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
  final VoidCallback? onRetryPrepare;
  final VoidCallback? onPlayDefault;
  final ValueChanged<VideoDimensions>? onDimensionsChanged;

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
        setState(() => _position = pos);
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
    final isPortrait = _dimensions.width > 0 &&
        _dimensions.height > 0 &&
        _dimensions.height > _dimensions.width;
    final controlsVisible = hasSpec &&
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
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
              onDoubleTap: hasSpec ? widget.onFullscreen : widget.onPlayDefault,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Soft backdrop fill behind portrait videos or idle/prepare state.
                  if (showVideo && isPortrait)
                    Opacity(opacity: 0.28, child: widget.fallbackArtwork)
                  else if (!showVideo)
                    widget.fallbackArtwork,

                  // Active video surface (ONLY mounted while inline mode owns it).
                  if (showVideo)
                    RepaintBoundary(child: _buildVideoSurface()),

                  // Darkening veil when preparing / failed / idle.
                  if (!showVideo || isPreparing || isPrepareFailed)
                    const DecoratedBox(
                      decoration: BoxDecoration(color: Color(0x5205070D)),
                    ),

                  // Status overlays (preparing / buffering / error / idle play).
                  if (isPrepareFailed)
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
                              Icons.play_arrow_rounded,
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
                      duration: const Duration(milliseconds: 180),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _buildTopBar(),
                          _buildBottomBar(),
                        ],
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

  Widget _buildVideoSurface() => ValueListenableBuilder(
        valueListenable: widget.engine.embeddedSession,
        builder: (context, session, _) {
          if (session != null) {
            final ratio = _dimensions.aspectRatio;
            return Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: ratio * 100,
                  height: 100,
                  child: Texture(
                    key: ValueKey('detail-embedded-video-${session.backend.name}'),
                    textureId: session.textureId,
                  ),
                ),
              ),
            );
          }
          return ValueListenableBuilder<int>(
            valueListenable: widget.engine.videoRevision,
            builder: (context, _, _) {
              final controller = widget.engine.videoController;
              return Video(
                key: ObjectKey(controller),
                controller: controller,
                controls: NoVideoControls,
                fit: BoxFit.contain,
              );
            },
          );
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
                  Icons.error_outline_rounded,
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
                    icon: const Icon(Icons.refresh_rounded, size: 18),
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
    final epTitle = (widget.episodeTitle ?? '').trim();
    final source = (widget.sourceName ?? '').trim();
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB8000000), Color(0x00000000)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        child: Row(
          children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.36),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                    width: 0.75,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _status == PlaybackStatus.playing
                          ? Icons.equalizer_rounded
                          : Icons.pause_circle_outline_rounded,
                      size: 14,
                      color: const Color(0xFF64D2FF),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        epTitle.isNotEmpty ? '正在播放 · $epTitle' : '正在播放',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (source.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  source,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xE6FFFFFF),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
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
    final sliderVal = totalMs > 0 ? posMs.toDouble().clamp(0.0, sliderMax) : 0.0;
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
            Row(
              children: [
                IconButton(
                  tooltip: _status == PlaybackStatus.playing ? '暂停' : '播放',
                  icon: Icon(
                    _status == PlaybackStatus.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: Colors.white,
                  ),
                  iconSize: 22,
                  visualDensity: VisualDensity.compact,
                  onPressed: _togglePlayPause,
                ),
                if (widget.canPrev || widget.canNext) ...[
                  IconButton(
                    tooltip: '上一集',
                    icon: Icon(
                      Icons.skip_previous_rounded,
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
                      Icons.skip_next_rounded,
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
                Text(
                  '${formatPlaybackTime(posMs)} / ${formatPlaybackTime(totalMs)}',
                  style: const TextStyle(
                    color: Color(0xE6FFFFFF),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    fontFeatures: AppType.numbers,
                  ),
                ),
                const Spacer(),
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
                IconButton(
                  tooltip: muted ? '取消静音' : '静音',
                  icon: Icon(
                    muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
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
                    icon: const Icon(
                      Icons.fullscreen_rounded,
                      color: Colors.white,
                    ),
                    iconSize: 24,
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onFullscreen,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
