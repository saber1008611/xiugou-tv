part of 'vod_detail_dialog.dart';

class _CinematicVodPage extends StatefulWidget {
  const _CinematicVodPage({
    super.key,
    required this.detail,
    this.posterImage,
    this.backdropImage,
    this.nativeDetail,
    this.sourceLabel,
    this.extraActions,
    required this.load,
    this.cachedMetadata,
    this.reload,
    this.loadSeason,
    this.loadSeries,
    this.episodeStill,
    this.cinematicPreferences,
    this.tmdbScope,
    required this.onPlay,
    required this.episodeHistory,
    required this.failedLines,
    this.loadDoubanMetadata,
    this.loadHotComments,
    this.loadMdblistRatings,
    this.onSearchRecommendation,
    this.onBrowseCatalog,
    this.current,
    this.lastWatched,
    this.history,
    this.onResumeHistory,
    this.favorite,
    this.crossSite,
    this.share,
    this.openConfig,
    this.error,
    this.inlinePlayerBuilder,
    this.onPlayInline,
    this.onEnterFullscreen,
    this.isInlinePlaying = false,
  });

  final VodDetail detail;
  final ImageProvider? posterImage, backdropImage;
  final VodNativeDetail? nativeDetail;
  bool get allowBackdrop => nativeDetail == null || backdropImage == null;
  final String? sourceLabel;
  final Widget? extraActions;
  final Future<TmdbMovie?> Function(CancelToken)? load;
  // A ready snapshot for this item; only explicit refresh bypasses it.
  final TmdbMovie? cachedMetadata;
  final Future<TmdbMovie?> Function(CancelToken)? reload;
  final DetailSeasonLoader? loadSeason;
  final DetailSeriesLoader? loadSeries;
  final ImageProvider Function(String)? episodeStill;
  final TmdbPreferences? cinematicPreferences;
  final TmdbRouteScope? tmdbScope;
  final Future<DoubanDetailMetadata?> Function(CancelToken)? loadDoubanMetadata;
  final Future<List<DoubanComment>> Function(CancelToken)? loadHotComments;
  final MdblistRatingsLoader? loadMdblistRatings;
  final PlayEpisodeCallback onPlay;
  final ValueChanged<String>? onSearchRecommendation;
  final VoidCallback? onBrowseCatalog;
  final CurrentEpisode? current;
  final HistoryRecord? lastWatched;
  final EpisodeSelection? history;
  final List<HistoryRecord> episodeHistory;
  final Set<String> failedLines;
  final ValueChanged<HistoryRecord>? onResumeHistory;
  final Widget? favorite, share;
  final _DetailSitesBuilder? crossSite;
  final VoidCallback? openConfig;
  final String? error;
  final DetailInlinePlayerBuilder? inlinePlayerBuilder;
  final PlayEpisodeCallback? onPlayInline;
  final VoidCallback? onEnterFullscreen;
  final bool isInlinePlaying;

  @override
  State<_CinematicVodPage> createState() => _CinematicVodPageState();
}

class _CinematicVodPageState extends State<_CinematicVodPage> {
  late _DetailEnrichment _metadata;
  late _DetailPlayback _playback;
  late int _source;
  bool _selectedLineByUser = false;
  bool _autoPlayTriggered = false;
  bool _descending = false;
  VideoDimensions _videoDimensions = const VideoDimensions();
  Object? _lastBackdropIdentity;
  ArtworkTitleBarSample? _titleBarSample;
  double? _titleBarScrollOffset = 0;
  late final _titleBarSampler = ArtworkTitleBarSampler((sample) {
    if (!mounted) return;
    _titleBarSample = sample;
    _updateTitleBar(_titleBarScrollOffset);
  });

  void _updateTitleBar(double? offset) {
    _titleBarScrollOffset = offset;
    if (offset == null) return;
    DetailArtworkPaletteChanged(
      null,
      regions: _titleBarSample?.scrolled(offset),
    ).dispatch(context);
  }

  int _siteCount = 0;

  VodItem get _item => widget.detail.item;
  List<PlayFrom> get _sources => widget.detail.sources;
  VodDetailViewState? get _viewState => widget.nativeDetail?.state;

  void _restoreSource() {
    final manual = _viewState?._selectedSource(_sources);
    _selectedLineByUser = manual != null;
    _source = manual ?? _playback.initialSource;
    _descending = _viewState?._descending ?? false;
  }

  void _publishFullWindowBackdrop(ui.Image? image, Object identity) {
    if (image == null || identity == _lastBackdropIdentity) return;
    _lastBackdropIdentity = identity;
    AmbientPosterBackdropController.instance.publishOverrideFromImage(
      image,
      identity: identity,
    );
  }

  void _maybeAutoPlay() {
    if (_autoPlayTriggered ||
        !mounted ||
        widget.onPlayInline == null ||
        widget.openConfig != null ||
        widget.isInlinePlaying) {
      return;
    }
    final action = _playback.mainAction(_source, followSelectedSource: false);
    if (action == null) return;
    _autoPlayTriggered = true;
    if (action.index case final index?) {
      _play(index, sourceIndex: action.source, resume: action.record, inline: true);
    } else if (action.record case final record?) {
      widget.onResumeHistory?.call(record);
    }
  }

  @override
  void initState() {
    super.initState();
    _playback = _DetailPlayback(widget);
    _restoreSource();
    _titleBarScrollOffset = _viewState?._scroll ?? 0;
    _startMetadata();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoPlay());
  }

  void _startMetadata() {
    _metadata = _DetailEnrichment(
      widget.loadDoubanMetadata,
      widget.tmdbScope,
      allowLogo: widget.nativeDetail == null,
      allowBackdrop: widget.allowBackdrop,
    );
    unawaited(
      _metadata.start(widget.load, cachedMetadata: widget.cachedMetadata),
    );
  }

  @override
  void didUpdateWidget(covariant _CinematicVodPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail.item.id != widget.detail.item.id ||
        oldWidget.detail.item.siteKey != widget.detail.item.siteKey) {
      _videoDimensions = const VideoDimensions();
    }
    if (widget.crossSite == null) _siteCount = 0;
    if (oldWidget.cinematicPreferences != widget.cinematicPreferences ||
        oldWidget.tmdbScope != widget.tmdbScope ||
        oldWidget.allowBackdrop != widget.allowBackdrop ||
        (oldWidget.nativeDetail == null) != (widget.nativeDetail == null) ||
        (oldWidget.load == null) != (widget.load == null) ||
        (oldWidget.loadDoubanMetadata == null) !=
            (widget.loadDoubanMetadata == null)) {
      _metadata.dispose();
      _startMetadata();
    } else if (widget.cachedMetadata case final cached?
        when !identical(oldWidget.cachedMetadata, cached) &&
            !identical(_metadata.primary, cached)) {
      unawaited(_metadata.start(null, cachedMetadata: cached));
    }
    _playback = _DetailPlayback(widget);
    final previous = oldWidget.current;
    final current = widget.current;
    final sameEpisode = current == null
        ? previous == null
        : previous?.matches(
                sourceName: current.sourceName,
                index: current.index,
                episodeName: current.episodeName,
              ) ==
              true;
    if (!identical(oldWidget.detail.sources, _sources) || !sameEpisode) {
      _restoreSource();
    }
  }

  @override
  void dispose() {
    _titleBarSampler.dispose();
    _metadata.dispose();
    AmbientPosterBackdropController.instance.clearOverride();
    super.dispose();
  }

  void _play(
    int index, {
    int? sourceIndex,
    HistoryRecord? resume,
    bool inline = true,
  }) {
    final line = sourceIndex ?? _source;
    if (line < 0 || line >= _sources.length) return;
    final source = _sources[line];
    if (index < 0 || index >= source.episodes.length) return;
    final selection = EpisodeSelection(
      episode: source.episodes[index],
      sourceName: source.name,
      episodes: source.episodes,
      index: index,
      sources: _sources,
      sourceIndex: line,
      resumeRecord: resume,
    );
    if (inline && widget.onPlayInline != null) {
      if (_source != line) {
        setState(() {
          _source = line;
          _viewState?._select(_sources[line].name);
        });
      }
      widget.onPlayInline!(selection);
      return;
    }
    _closeForPlayback();
    widget.onPlay(selection);
  }

  void _triggerMainAction() {
    final action = _playback.mainAction(
      _source,
      followSelectedSource: _selectedLineByUser,
    );
    if (action == null) return;
    if (action.index case final index?) {
      _play(index, sourceIndex: action.source, resume: action.record, inline: true);
    } else if (action.record case final record?) {
      if (widget.onPlayInline == null) _closeForPlayback();
      widget.onResumeHistory?.call(record);
    }
  }

  void _onVideoDimensionsChanged(VideoDimensions dim) {
    if (!mounted) return;
    if (dim.width == _videoDimensions.width &&
        dim.height == _videoDimensions.height) {
      return;
    }
    setState(() => _videoDimensions = dim);
  }

  void _closeForPlayback() {
    _DetailLogo.retainForPlayback(_metadata.logo);
    final original = _artworkUrl(_metadata.primary?.backdrop);
    _DetailBackdropPin.retainForPlayback(
      original != null && _metadata.artworkUrl == original ? original : null,
      widget.tmdbScope,
      _metadata.artwork,
    );
    Navigator.of(context).pop();
  }

  BoxDecoration _frostedCardDecoration(
    BuildContext context, {
    double radius = 20,
    double lightAlpha = 0.56,
    double darkAlpha = 0.52,
  }) {
    final light = Theme.of(context).brightness == Brightness.light;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      color: light
          ? Colors.white.withValues(alpha: lightAlpha)
          : const Color(0xFF111624).withValues(alpha: darkAlpha),
      border: Border.all(
        color: Colors.white.withValues(alpha: light ? 0.80 : 0.16),
        width: 1,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: light ? 0.08 : 0.28),
          blurRadius: 22,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  double _adaptiveStageHeight({
    required double stageWidth,
    required double viewportHeight,
    required bool wideStage,
  }) {
    final isPortrait = _videoDimensions.width > 0 &&
        _videoDimensions.height > 0 &&
        _videoDimensions.height > _videoDimensions.width;
    if (wideStage) {
      if (isPortrait) {
        return (viewportHeight * 0.66).clamp(420.0, 660.0);
      }
      final ratio = (_videoDimensions.width > 0 && _videoDimensions.height > 0)
          ? (_videoDimensions.width / _videoDimensions.height).clamp(1.33, 2.15)
          : (16 / 9);
      return (stageWidth / ratio).clamp(
        320.0,
        (viewportHeight * 0.62).clamp(340.0, 580.0),
      );
    }
    if (isPortrait) {
      return (viewportHeight * 0.44).clamp(240.0, 420.0);
    }
    final ratio = (_videoDimensions.width > 0 && _videoDimensions.height > 0)
        ? (_videoDimensions.width / _videoDimensions.height).clamp(1.33, 2.15)
        : (16 / 9);
    return (stageWidth / ratio).clamp(
      180.0,
      (viewportHeight * 0.36).clamp(200.0, 340.0),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
        key: const ValueKey('cinematic-detail'),
        color: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, size) {
            final width = size.maxWidth;
            final height = size.maxHeight;
            final wideStage = width >= 880;
            final compact = width < 640;
            final hPad = wideStage
                ? (context.isGlass ? GlassTokens.gutter(width) : 28.0)
                : 14.0;
            final contentWidth = math.max(1.0, width - hPad * 2);
            final topChrome = _detailChromeHeight(context);

            return ListenableBuilder(
              listenable: _metadata,
              builder: (context, _) {
                final movie = _metadata.primary;
                final native = widget.nativeDetail;
                final scene = _metadata.artwork;
                if (scene?.image != null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      _publishFullWindowBackdrop(scene!.image, scene.image);
                    }
                  });
                }
                final posters = [
                  ?widget.posterImage,
                  for (final pic in {
                    _item.pic.trim(),
                    ?widget.detail.siteCardPic?.trim(),
                  })
                    ?_sitePosterProvider(pic),
                ];
                final cast = _castEntries(
                  native,
                  _firstText([_item.actor]),
                  _metadata.cast,
                );
                final suggestions =
                    movie?.recommendations ?? const <TmdbRecommendation>[];

                final fallbackArtwork = _buildPlayerFallback(scene, posters);
                final playerColWidth = wideStage && _sources.isNotEmpty
                    ? (contentWidth - 18) * 0.64
                    : wideStage
                    ? (contentWidth - 18) * 0.56
                    : contentWidth;
                final stageHeight = _adaptiveStageHeight(
                  stageWidth: playerColWidth,
                  viewportHeight: height,
                  wideStage: wideStage,
                );
                final playerWidget = widget.inlinePlayerBuilder != null &&
                        _sources.isNotEmpty &&
                        widget.openConfig == null
                    ? widget.inlinePlayerBuilder!(
                        context,
                        fallbackArtwork: fallbackArtwork,
                        stageHeight: stageHeight,
                        onDimensionsChanged: _onVideoDimensionsChanged,
                        onPlayDefault: _triggerMainAction,
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: fallbackArtwork,
                      );

                final lowerSections = <Widget>[
                  if (widget.crossSite case final crossSite?)
                    _frostedSectionCard(
                      crossSite((count) {
                        if (mounted && count != _siteCount) {
                          setState(() => _siteCount = count);
                        }
                      }),
                    ),
                  if (widget.sourceLabel == null ||
                      cast.isNotEmpty ||
                      _firstText([_item.director, _item.actor]) != null)
                    _frostedSectionCard(_cast(cast)),
                  if (widget.loadHotComments case final load?)
                    _frostedSectionCard(_DetailComments(load: load)),
                  if (native != null && native.similar.isNotEmpty)
                    _frostedSectionCard(_similarRail(native))
                  else if (suggestions.isNotEmpty)
                    _frostedSectionCard(
                      _DetailRail(
                        heading: '相似推荐',
                        pictureSize: const Size(156, 234),
                        tmdbScope: widget.tmdbScope,
                        placeholder: Icons.movie_outlined,
                        onBrowse: widget.onBrowseCatalog == null
                            ? null
                            : () {
                                Navigator.of(context).pop();
                                widget.onBrowseCatalog!();
                              },
                        entries: [
                          for (final r in suggestions)
                            (
                              title: r.title,
                              subtitle: r.year,
                              image: r.poster,
                              provider: null,
                            ),
                        ],
                        onPick: widget.onSearchRecommendation == null
                            ? null
                            : (title) {
                                Navigator.of(context).pop();
                                widget.onSearchRecommendation!(title);
                              },
                      ),
                    ),
                ];

                final isPortraitVideo = _videoDimensions.width > 0 &&
                    _videoDimensions.height > 0 &&
                    _videoDimensions.height > _videoDimensions.width;
                final portraitRatio = isPortraitVideo
                    ? (_videoDimensions.width / _videoDimensions.height)
                          .clamp(0.45, 0.85)
                    : (9 / 16);
                final portraitHeight = wideStage
                    ? (height * 0.74).clamp(460.0, 740.0)
                    : (height * 0.48).clamp(280.0, 460.0);
                final portraitWidth = wideStage
                    ? (portraitHeight * portraitRatio)
                          .clamp(260.0, contentWidth * 0.44)
                    : math.min(contentWidth, portraitHeight * portraitRatio);

                final infoCard = _buildInfoCard(
                  movie,
                  posters,
                  compact: compact,
                );

                if (wideStage) {
                  return ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: SingleChildScrollView(
                      key: const ValueKey('curtain-detail-scroll'),
                      padding: EdgeInsets.fromLTRB(
                        hPad,
                        topChrome + 12,
                        hPad,
                        36 + DesktopWindowFrame.bottomDockInsetOf(context),
                      ),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1480),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (isPortraitVideo)
                                // Portrait 9:16 drama stage: sleek vertical
                                // player box on the left + info & episode grid
                                // stacked cleanly beside it.
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                  height: portraitHeight,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 260,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        width: portraitWidth,
                                        child: playerWidget,
                                      ),
                                      const SizedBox(width: 20),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxHeight:
                                                    _sources.isNotEmpty
                                                        ? portraitHeight * 0.48
                                                        : portraitHeight,
                                              ),
                                              child: SingleChildScrollView(
                                                primary: false,
                                                child: infoCard,
                                              ),
                                            ),
                                            if (_sources.isNotEmpty) ...[
                                              const SizedBox(height: 12),
                                              Expanded(
                                                child: _buildEpisodePanel(
                                                  scrollable: true,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else ...[
                                // Landscape 16:9 Bilibili-style top stage:
                                // adaptive player left + matching-height
                                // episode panel right.
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                  height: stageHeight,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        flex: _sources.isNotEmpty ? 64 : 56,
                                        child: playerWidget,
                                      ),
                                      const SizedBox(width: 18),
                                      Expanded(
                                        flex: _sources.isNotEmpty ? 36 : 44,
                                        child: _sources.isNotEmpty
                                            ? _buildEpisodePanel(
                                                scrollable: true,
                                              )
                                            : infoCard,
                                      ),
                                    ],
                                  ),
                                ),
                                if (_sources.isNotEmpty) ...[
                                  const SizedBox(height: 18),
                                  infoCard,
                                ],
                              ],
                              for (final section in lowerSections) ...[
                                const SizedBox(height: 16),
                                section,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }

                // Compact (< 880dp — mobile / portrait tablet): pinned top
                // adaptive-ratio player (morphs cleanly to centered 9:16 for
                // portrait short dramas!) with independently scrollable body.
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: topChrome + 6),
                    Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
                      child: isPortraitVideo
                          ? Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOutCubic,
                                width: portraitWidth,
                                height: portraitHeight,
                                child: playerWidget,
                              ),
                            )
                          : AnimatedContainer(
                              duration: const Duration(milliseconds: 260),
                              curve: Curves.easeOutCubic,
                              height: stageHeight,
                              child: playerWidget,
                            ),
                    ),
                    Expanded(
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(
                          context,
                        ).copyWith(scrollbars: false),
                        child: SingleChildScrollView(
                          key: const ValueKey('curtain-detail-scroll'),
                          padding: EdgeInsets.fromLTRB(
                            hPad,
                            2,
                            hPad,
                            28 + DesktopWindowFrame.bottomDockInsetOf(context),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              infoCard,
                              if (_sources.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                _buildEpisodePanel(scrollable: false),
                              ],
                              for (final section in lowerSections) ...[
                                const SizedBox(height: 14),
                                section,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      );

  Widget _buildPlayerFallback(ImageInfo? scene, List<ImageProvider> posters) {
    final p = context.palette;
    final placeholder = ColoredBox(
      color: const Color(0xFF0E1320),
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          size: 48,
          color: p.t3.withValues(alpha: 0.5),
        ),
      ),
    );
    if (scene != null) {
      return RawImage(
        image: scene.image,
        fit: BoxFit.cover,
        alignment: const Alignment(0, -0.35),
        filterQuality: FilterQuality.medium,
      );
    }
    final providers = [
      ?widget.backdropImage,
      ...posters,
    ];
    if (providers.isEmpty) return placeholder;
    return _TitleBarBackdropFrame(
      key: const ValueKey('detail-source-backdrop'),
      providers: providers,
      previewProviders: posters,
      animate: !MediaQuery.disableAnimationsOf(context),
      onFrame: (image, _) {
        if (image != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _publishFullWindowBackdrop(image, image);
          });
        }
      },
    );
  }

  Widget _frostedSectionCard(Widget child) => Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: context.palette.line.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
        ),
        padding: const EdgeInsets.only(top: 18),
        child: child,
      );

  Widget _buildEpisodePanel({required bool scrollable}) {
    final p = context.palette;
    final light = p.brightness == Brightness.light;
    final currentLine = _sources[_source];
    final episodes = currentLine.episodes;
    final count = episodes.length;
    final watchedUrls = {
      for (final r in _playback._history)
        if (r.episodeUrl.isNotEmpty) r.episodeUrl,
    };
    final watchedNames = {
      for (final r in _playback._history)
        if (r.episodeName.isNotEmpty) r.episodeName,
    };

    Widget buildEpisodeTile(int displayIdx) {
      final realIdx = _descending ? count - 1 - displayIdx : displayIdx;
      final ep = episodes[realIdx];
      final isCurrent = _playback.current?.source == _source &&
          _playback.current?.index == realIdx;
      final isWatched = !isCurrent &&
          (watchedUrls.contains(ep.url) || watchedNames.contains(ep.name));
      return Semantics(
        button: true,
        selected: isCurrent,
        child: Material(
          color: isCurrent
              ? p.accent
              : Colors.white.withValues(alpha: light ? 0.82 : 0.14),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _play(realIdx, sourceIndex: _source, inline: true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isCurrent
                      ? Colors.transparent
                      : Colors.white.withValues(alpha: light ? 0.92 : 0.18),
                  width: 0.8,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (isCurrent) ...[
                    const Icon(
                      Icons.equalizer_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 4),
                  ] else if (isWatched) ...[
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.only(right: 5),
                      decoration: BoxDecoration(
                        color: p.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                  Flexible(
                    child: Text(
                      ep.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                        color: isCurrent ? Colors.white : p.t1,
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

    final header = Row(
      children: [
        Text(
          '选集',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: p.t1,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: light ? 0.55 : 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '共 $count 集',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: p.t2,
              fontFeatures: AppType.numbers,
            ),
          ),
        ),
        const Spacer(),
        if (count > 1)
          TextButton.icon(
            onPressed: () {
              setState(() {
                _descending = !_descending;
                _viewState?._select(currentLine.name, descending: _descending);
              });
            },
            icon: Icon(
              _descending
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              size: 14,
            ),
            label: Text(_descending ? '倒序' : '正序'),
            style: TextButton.styleFrom(
              foregroundColor: p.t2,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );

    final sourceChips = _sources.length > 1
        ? SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _sources.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final selected = idx == _source;
                final failed = _playback.failed(idx);
                return Material(
                  color: selected
                      ? p.accent
                      : Colors.white.withValues(alpha: light ? 0.58 : 0.10),
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: selected
                          ? Colors.transparent
                          : failed
                          ? p.danger.withValues(alpha: 0.6)
                          : Colors.white.withValues(alpha: light ? 0.80 : 0.14),
                      width: 0.8,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      if (_source == idx) return;
                      setState(() {
                        _selectedLineByUser = true;
                        _source = idx;
                        _viewState?._select(_sources[idx].name);
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(
                        child: Text(
                          _sources[idx].name,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected
                                ? Colors.white
                                : failed
                                ? p.danger
                                : p.t1,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          )
        : null;

    final grid = GridView.builder(
      shrinkWrap: !scrollable,
      physics: scrollable
          ? const BouncingScrollPhysics()
          : const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 2),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 128,
        mainAxisExtent: 38,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: count,
      itemBuilder: (context, idx) => buildEpisodeTile(idx),
    );

    return Container(
      decoration: scrollable
          ? _frostedCardDecoration(
              context,
              lightAlpha: 0.24,
              darkAlpha: 0.22,
            )
          : null,
      padding: scrollable ? const EdgeInsets.all(14) : EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
        children: [
          header,
          if (sourceChips != null) ...[
            const SizedBox(height: 10),
            sourceChips,
          ],
          const SizedBox(height: 12),
          if (scrollable) Expanded(child: grid) else grid,
        ],
      ),
    );
  }

  Widget _buildInfoCard(
    TmdbMovie? movie,
    List<ImageProvider> posters, {
    required bool compact,
  }) {
    final p = context.palette;
    final siteContent = _item.content;
    final synopsis = _firstText([
      if (widget.nativeDetail != null) siteContent,
      if (widget.sourceLabel == null &&
          localConfigCenterUrlOf(siteContent) != null)
        siteContent,
      movie?.overview,
      _metadata.supplement?.overview,
      siteContent,
    ]);
    final posterW = compact ? 60.0 : 72.0;
    final posterH = posterW * 1.48;
    final mainAction = _playback.mainAction(
      _source,
      followSelectedSource: _selectedLineByUser,
    );
    final promotingFullscreen =
        widget.isInlinePlaying && widget.onEnterFullscreen != null;

    // Airy VeneraX layout: transparent container so the crisp full-window
    // movie poster shines cleanly behind the poster, title, tags, and buttons.
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 4 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (posters.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: posterW,
                    height: posterH,
                    child: _sitePosterImage(
                      posters,
                      fallback: ColoredBox(
                        color: p.s2,
                        child: Icon(Icons.image_outlined, color: p.t3),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: compact ? 12 : 16),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _item.name,
                      key: const ValueKey('detail-title'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.t1,
                        fontSize: compact ? 20 : 24,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _facts(movie),
                    if (_playback.lastWatched case final last?) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history_rounded, size: 13, color: p.accent),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              lastWatchedLabel(last),
                              key: const ValueKey('detail-last-watched'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.t2,
                                fontSize: AppType.caption,
                                fontFeatures: AppType.numbers,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (widget.error case final error?) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                key: const ValueKey('detail-favorite-error'),
                style: TextStyle(color: p.danger, fontSize: AppType.caption),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (promotingFullscreen)
                FilledButton.icon(
                  key: const ValueKey('cinematic-resume'),
                  onPressed: widget.onEnterFullscreen,
                  icon: const Icon(Icons.fullscreen_rounded, size: 20),
                  label: const Text('全屏观看'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else if (mainAction != null || widget.openConfig == null)
                FilledButton.icon(
                  key: const ValueKey('cinematic-resume'),
                  onPressed: mainAction == null ? null : _triggerMainAction,
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(
                    mainAction == null
                        ? '暂无选集'
                        : mainAction.record == null
                        ? '立即播放'
                        : '继续播放 ${mainAction.episodeName}',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (widget.favorite case final favorite?) favorite,
              ?widget.extraActions,
              if (widget.share case final share?) share,
              if (widget.reload case final reload?)
                FocusOutline(
                  radius: AppRadii.pill,
                  child: IconButton(
                    key: const ValueKey('detail-refresh-tmdb'),
                    tooltip: '刷新 TMDB 资料',
                    icon: const Icon(Icons.refresh_rounded),
                    style: _detailOverlayButtonStyle(context),
                    onPressed: _metadata.waitingForPrimary
                        ? null
                        : () => unawaited(_metadata.start(reload, refresh: true)),
                  ),
                ),
              if (widget.openConfig case final open?)
                CurtainButton(
                  key: const ValueKey('vod-open-config-center'),
                  label: '在本机打开配置页',
                  icon: Icons.open_in_browser_rounded,
                  onPressed: open,
                  size: CurtainButtonSize.large,
                  variant: mainAction == null
                      ? CurtainButtonVariant.primary
                      : CurtainButtonVariant.secondary,
                ),
            ],
          ),
          if (widget.sourceLabel == null || synopsis != null) ...[
            const SizedBox(height: 14),
            _DetailOverview(synopsis ?? '暂无详细简介。'),
          ],
        ],
      ),
    );
  }

  static const _heroTextShadows = [
    Shadow(color: Color(0xFF0B0C0F), blurRadius: 4, offset: Offset(0, 1)),
    Shadow(color: Color(0xE60B0C0F), blurRadius: 12, offset: Offset(0, 2)),
  ];

  Widget _filmTitle(_DetailLogo? logo, {required bool compact}) {
    final glass = context.isGlass;
    final width = MediaQuery.sizeOf(context).width;
    final long = _item.name.characters.length > 6;
    final fontSize = glass
        ? width <= 979
              ? (long ? 28.0 : 36.0)
              : width <= 1180
              ? (long ? 32.0 : 44.0)
              : width < 1600
              ? (long ? 42.0 : 64.0)
              : (long ? 56.0 : 82.0)
        : compact
        ? AppType.h1
        : AppType.display;
    final logoHeight = compact ? 82.0 : 124.0;
    final textHeight = MediaQuery.textScalerOf(context).scale(fontSize) * 2.3;
    final title = Text(
      _item.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: AppOverlay.foreground,
        fontSize: fontSize,
        height: 1.15,
        fontWeight: FontWeight.w700,
        shadows: _heroTextShadows,
      ),
    );
    return Semantics(
      container: true,
      header: true,
      label: _item.name,
      excludeSemantics: true,
      child: SizedBox(
        height: glass && logo == null ? null : math.max(logoHeight, textHeight),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: logo == null
              ? title
              : Image(
                  key: ObjectKey(logo),
                  image: logo.provider,
                  width: glass
                      ? width <= 575
                            ? 230
                            : width <= 1180
                            ? 360
                            : width < 1600
                            ? 440
                            : 520
                      : compact
                      ? 340
                      : 540,
                  height: logoHeight,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomLeft,
                  frameBuilder: (_, child, frame, _) {
                    if (frame == null) return title;
                    logo.releaseAfterReattach();
                    return KeyedSubtree(
                      key: const ValueKey('detail-tmdb-logo'),
                      child: child,
                    );
                  },
                  errorBuilder: (_, _, _) => title,
                ),
        ),
      ),
    );
  }

  Widget _facts(TmdbMovie? movie) {
    final db = _metadata.supplement;
    final native = widget.nativeDetail;
    final year = _firstText([
      if (native != null) _item.year,
      movie?.year,
      db?.year,
      _item.year,
    ]);
    final type = _firstText([
      if (native != null) _item.typeName,
      movie?.kind,
      if (db != null) db.kind == 'tv' ? '剧集' : '电影',
      _item.typeName,
    ]);
    final genres =
        native != null && native.genres.any((g) => g.trim().isNotEmpty)
        ? native.genres.map((g) => g.trim()).where((g) => g.isNotEmpty)
        : movie?.genres.isNotEmpty == true
        ? movie!.genres
        : db?.genres ?? const <String>[];
    final genre = genres.where((g) => g != type).join(' · ');
    final countries = movie?.countries.isNotEmpty == true
        ? movie!.countries
        : db?.countries ?? const <String>[];
    final country = _firstText([
      if (native != null) _item.area,
      countries.join(' / '),
      _item.area,
    ]);
    final score =
        (native == null ? null : _firstText([_item.score])) ??
        movie?.rating?.toStringAsFixed(1) ??
        (db?.rating == null
            ? _item.score?.trim()
            : '豆瓣 ${db!.rating!.toStringAsFixed(1)}');
    final remarks = _firstText([_item.remarks]);
    final facts = {
      if (year != null) year,
      if (country != null && country.isNotEmpty) country,
      if (genre.isNotEmpty) genre,
      if (type != null) type,
    };
    final p = context.palette;
    final light = p.brightness == Brightness.light;
    return DefaultTextStyle.merge(
      style: TextStyle(
        color: p.t2,
        fontSize: AppType.label,
        height: 1.4,
        fontWeight: FontWeight.w500,
        fontFeatures: AppType.numbers,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            key: const ValueKey('detail-meta'),
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.sourceLabel case final label?
                  when _item.sourceType != VodSourceType.emby)
                _sourceBadge(label, p),
              for (final (index, value) in facts.indexed)
                _fact(value, dot: index > 0),
              if (remarks != null)
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: light
                        ? Colors.black.withValues(alpha: 0.08)
                        : AppOverlay.chip,
                    shape: const StadiumBorder(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 2,
                    ),
                    child: Text(
                      remarks,
                      key: const ValueKey('detail-remarks'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.t1, fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
          if (widget.loadMdblistRatings case final load?)
            if (movie?.tmdbId case final id?)
              MdblistRatingLine(
                key: ValueKey((id, movie!.kind)),
                tmdbId: id,
                mediaType: movie.kind == '剧集' ? 'show' : 'movie',
                load: load,
                primaryScore: score,
              )
            else
              DetailRatingStrip(primaryScore: score)
          else
            DetailRatingStrip(primaryScore: score),
        ],
      ),
    );
  }

  Widget _fact(String label, {required bool dot}) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      if (dot)
        SizedBox.square(
          dimension: 3,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppPalette.dark.t3,
            ),
          ),
        ),
      Flexible(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );

  void _requestTitleBarArtworkSample(
    ui.Image? image,
    Size viewport, {
    bool fallback = false,
    double? blurSigma,
  }) {
    _titleBarSampler.update(
      image,
      viewport: viewport,
      alignment: const Alignment(0, -.4),
      blurSigma: blurSigma ?? (fallback && widget.backdropImage == null ? 22 : 0),
      masks: const [],
    );
  }

  Widget _hero(TmdbMovie? movie, Size viewport, EdgeInsets insets) {
    final width = viewport.width;
    final wide = width >= 960;
    final compact = width < 640;
    final theme = Theme.of(context);
    final scene = _metadata.artwork;
    final showPoster =
        (widget.nativeDetail != null && widget.posterImage != null) ||
        (scene == null &&
            (widget.posterImage != null || widget.backdropImage == null));
    final posters = showPoster
        ? [
            ?widget.posterImage,
            for (final pic in {
              _item.pic.trim(),
              ?widget.detail.siteCardPic?.trim(),
            })
              ?_sitePosterProvider(pic),
          ]
        : const <ImageProvider>[];
    final posterWidth = math.min(
      wide ? 168.0 : (compact ? 88.0 : 136.0),
      (width - insets.horizontal) * (compact ? .24 : .3),
    );
    final textScale =
        MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body;
    // The stage and right slot depend on the viewport, never on decoded art.
    final glass = context.isGlass;
    final stageHeight = glass
        ? switch (width) {
            <= 575 => 490.0,
            <= 720 => 475.0,
            <= 979 => 465.0,
            _ => (viewport.height * .63).clamp(450.0, 790.0),
          }
        : math.max(
            wide ? 374.0 : (compact ? 350.0 : 360.0),
            math.min(width * .53, math.min(viewport.height * .72, 680.0)),
          );
    final height = stageHeight + math.max(0.0, textScale - 1) * 180;
    if (scene != null || (widget.backdropImage == null && posters.isEmpty)) {
      _requestTitleBarArtworkSample(
        scene?.image,
        Size(width, height),
        blurSigma: _metadata.artworkBlurred ? 16 : 0,
      );
    }
    const p = AppPalette.dark;
    return SizedBox(
      key: const ValueKey('curtain-detail-hero'),
      width: double.infinity,
      height: height,
      child: ColoredBox(
        color: p.s2,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: _backdrop(scene, posters, Size(width, height))),
            Padding(
              padding: insets.copyWith(
                top: _detailChromeHeight(context) + AppSpacing.md,
                bottom: glass
                    ? (theme.brightness == Brightness.light ? 44 : 26)
                    : AppSpacing.xl,
              ),
              child: _DetailContent(
                child: Theme(
                  data: theme.copyWith(
                    extensions: [
                      ...theme.extensions.values.where(
                        (value) => value is! AppPalette,
                      ),
                      p,
                    ],
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: _heroDetails(
                      movie,
                      posters,
                      showPoster: showPoster,
                      posterWidth: posterWidth,
                      wide: wide,
                      compact: compact,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _backdrop(
    ImageInfo? scene,
    List<ImageProvider> posters,
    Size viewport,
  ) {
    if (widget.backdropImage case final image? when scene == null) {
      return _TitleBarBackdropFrame(
        key: const ValueKey('detail-source-backdrop'),
        providers: [image, ...posters],
        previewProviders: posters,
        animate: !MediaQuery.disableAnimationsOf(context),
        onFrame: (frame, blurred) => _requestTitleBarArtworkSample(
          frame,
          viewport,
          fallback: true,
          blurSigma: blurred ? 16 : 0,
        ),
      );
    }
    if (scene != null) {
      return _DetailScene(
        key: ValueKey((_metadata, _metadata.primary?.tmdbId)),
        frame: scene,
        blurred: _metadata.artworkBlurred,
        animate: !MediaQuery.disableAnimationsOf(context),
      );
    }
    if (posters.isEmpty) return const SizedBox.shrink();
    return ClipRect(
      child: ImageFiltered(
        key: const ValueKey('detail-blurred-backdrop'),
        imageFilter: ui.ImageFilter.blur(
          sigmaX: 22,
          sigmaY: 22,
          tileMode: TileMode.clamp,
        ),
        child: _TitleBarBackdropFrame(
          providers: posters,
          onFrame: (image, _) =>
              _requestTitleBarArtworkSample(image, viewport, fallback: true),
        ),
      ),
    );
  }

  Widget _heroDetails(
    TmdbMovie? movie,
    List<ImageProvider> posters, {
    required bool showPoster,
    required double posterWidth,
    required bool wide,
    required bool compact,
  }) {
    final siteContent = _item.content;
    final synopsis = _firstText([
      if (widget.nativeDetail != null) siteContent,
      // A source-specific configuration page must keep its instructions intact.
      if (widget.sourceLabel == null &&
          localConfigCenterUrlOf(siteContent) != null)
        siteContent,
      movie?.overview,
      _metadata.supplement?.overview,
      siteContent,
    ]);
    final width = MediaQuery.sizeOf(context).width;
    final introWidth = context.isGlass && width > 575
        ? math.min(
            580.0,
            width *
                switch (width) {
                  <= 720 => .71,
                  <= 979 => .58,
                  <= 1180 => .49,
                  _ => .44,
                },
          )
        : double.infinity;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: wide ? AppSpacing.xxl : AppSpacing.md,
      children: [
        Flexible(
          fit: context.isGlass ? FlexFit.loose : FlexFit.tight,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: introWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: context.isGlass ? 14 : AppSpacing.sm,
              children: [
                Flexible(
                  // Keep the controls available if scaling or narrow widths
                  // require the heading and facts to scroll within their space.
                  child: SingleChildScrollView(
                    key: _viewState == null
                        ? null
                        : const PageStorageKey('hero'),
                    primary: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.xs,
                      children: [
                        _filmTitle(_metadata.logo, compact: compact),
                        _facts(movie),
                        if (_playback.lastWatched case final last?)
                          Row(
                            spacing: 6,
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 12,
                                color: AppPalette.dark.ink,
                                shadows: _heroTextShadows,
                              ),
                              Flexible(
                                child: Text(
                                  lastWatchedLabel(last),
                                  key: const ValueKey('detail-last-watched'),
                                  style: TextStyle(
                                    color: AppPalette.dark.t1,
                                    fontSize: AppType.caption,
                                    height: 1.5,
                                    fontFeatures: AppType.numbers,
                                    shadows: _heroTextShadows,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        if (widget.error case final error?)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              error,
                              key: const ValueKey('detail-favorite-error'),
                              style: TextStyle(
                                color: AppPalette.dark.danger,
                                shadows: _heroTextShadows,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (widget.sourceLabel == null || synopsis != null)
                  _DetailOverview(synopsis ?? '暂无详细简介。'),
                IconTheme.merge(
                  data: const IconThemeData(shadows: _heroTextShadows),
                  child: _actions(),
                ),
              ],
            ),
          ),
        ),
        if (!context.isGlass || (showPoster && width > 575))
          SizedBox(
            width: posterWidth,
            height: posterWidth * 1.5,
            child: showPoster ? _poster(posters) : null,
          ),
      ],
    );
  }

  Widget _poster(List<ImageProvider> providers) {
    final radius = BorderRadius.circular(
      context.isGlass
          ? GlassTokens.coverRadius(MediaQuery.sizeOf(context).width)
          : AppRadii.sm,
    );
    final fallback = ColoredBox(
      color: AppPalette.dark.s2,
      child: Center(
        child: Icon(Icons.image_outlined, size: 36, color: AppPalette.dark.t3),
      ),
    );
    return ExcludeSemantics(
      // The adjacent heading already reads the title.
      child: Container(
        key: const ValueKey('curtain-detail-poster'),
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: AppShadows.level3(Brightness.dark),
        ),
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: AppOverlay.foreground.withValues(alpha: .70),
            width: 2,
          ),
        ),
        child: posterWithTags(
          _sitePosterImage(providers, fallback: fallback),
          _detailPosterTag(_item, widget.nativeDetail),
        ),
      ),
    );
  }

  Widget _actions() {
    final action = _playback.mainAction(
      _source,
      followSelectedSource: _selectedLineByUser,
    );
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (action != null || widget.openConfig == null)
          _DetailMainButton(
            key: const ValueKey('cinematic-resume'),
            label: action == null
                ? '暂无选集'
                : action.record == null
                ? '播放'
                : '继续播放 ${action.episodeName}',
            icon: Icons.play_arrow_rounded,
            onPressed: action == null
                ? null
                : () {
                    if (action.index case final index?) {
                      _play(
                        index,
                        sourceIndex: action.source,
                        resume: action.record,
                      );
                    } else if (action.record case final record?) {
                      _closeForPlayback();
                      widget.onResumeHistory?.call(record);
                    }
                  },
          ),
        if (widget.favorite case final favorite?) favorite,
        ?widget.extraActions,
        if (widget.share case final share?) share,
        if (widget.reload case final reload?)
          FocusOutline(
            radius: AppRadii.pill,
            child: IconButton(
              key: const ValueKey('detail-refresh-tmdb'),
              tooltip: '刷新 TMDB 资料',
              icon: const Icon(Icons.refresh_rounded),
              style: _detailOverlayButtonStyle(context),
              onPressed: _metadata.waitingForPrimary
                  ? null
                  : () => unawaited(_metadata.start(reload, refresh: true)),
            ),
          ),
        if (widget.openConfig case final open?)
          CurtainButton(
            key: const ValueKey('vod-open-config-center'),
            label: '在本机打开配置页',
            icon: Icons.open_in_browser_rounded,
            onPressed: open,
            size: CurtainButtonSize.large,
            variant: action == null
                ? CurtainButtonVariant.primary
                : CurtainButtonVariant.secondary,
          ),
      ],
    );
  }

  Widget _cast(List<_DetailRailEntry> cast) {
    final directors = _firstText([_item.director]);
    final actors = widget.nativeDetail == null && _metadata.cast.isNotEmpty
        ? _firstText([_item.actor])
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DetailSectionHeading(title: _DetailSection.cast.label),
        if (directors != null || (actors != null && cast.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: context.palette.t2,
                fontSize: AppType.label,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (directors != null) Text('导演：$directors'),
                  if (actors != null && cast.isNotEmpty) Text('主演：$actors'),
                ],
              ),
            ),
          ),
        if (widget.sourceLabel == null || cast.isNotEmpty || actors != null)
          _DetailRail(
            heading: _DetailSection.cast.label,
            showHeading: false,
            circularPictures: true,
            pictureSize: const Size(64, 64),
            placeholder: Icons.person_outline_rounded,
            tmdbScope: widget.tmdbScope,
            emptyText: '暂无演员资料',
            onImageUnavailable: (entry) =>
                _metadata.actorPortraitUnavailable(entry.title, entry.image!),
            entries: cast,
          ),
      ],
    );
  }
}

class _DetailOverview extends StatefulWidget {
  const _DetailOverview(this.text);

  final String text;

  @override
  State<_DetailOverview> createState() => _DetailOverviewState();
}

class _DetailOverviewState extends State<_DetailOverview> {
  final _portal = OverlayPortalController();
  final _tapGroup = Object();
  final _triggerFocus = FocusNode();
  final _panelFocus = FocusNode();
  Timer? _pointerExit;
  bool _overAnchor = false;
  bool _overPanel = false;

  @override
  void dispose() {
    _pointerExit?.cancel();
    _triggerFocus.dispose();
    _panelFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_portal.isShowing) {
      _dismiss();
      return;
    }
    setState(_portal.show);
    _triggerFocus.requestFocus();
    _panelFocus.requestFocus();
  }

  void _dismiss({bool restoreFocus = true}) {
    _pointerExit?.cancel();
    if (!_portal.isShowing) return;
    if (restoreFocus && _panelFocus.hasFocus) _triggerFocus.requestFocus();
    _overPanel = false;
    setState(_portal.hide);
  }

  void _onPointerRegion(bool inside, {required bool panel}) {
    if (panel) {
      _overPanel = inside;
    } else {
      _overAnchor = inside;
    }
    _pointerExit?.cancel();
    // Exit can arrive before enter when the pointer crosses into the panel.
    if (_portal.isShowing && !_overAnchor && !_overPanel) {
      _pointerExit = Timer(const Duration(milliseconds: 140), _dismiss);
    }
  }

  void _onFocusChange(bool focused) {
    if (focused || !_portal.isShowing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_triggerFocus.hasFocus && !_panelFocus.hasFocus) {
        _dismiss(restoreFocus: false);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final p = context.palette;
      final style = DefaultTextStyle.of(context).style.copyWith(
        color: p.t2,
        fontSize: context.isGlass ? 14.5 : AppType.body,
        fontWeight: FontWeight.w400,
        height: context.isGlass ? 1.65 : 1.55,
      );
      final width = constraints.maxWidth;
      final measure = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        maxLines: 3,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: width);
      final more = measure.didExceedMaxLines;
      measure.dispose();
      return Focus(
        canRequestFocus: false,
        onFocusChange: _onFocusChange,
        child: CallbackShortcuts(
          bindings: {
            if (_portal.isShowing)
              const SingleActivator(LogicalKeyboardKey.escape): _dismiss,
          },
          child: OverlayPortal.overlayChildLayoutBuilder(
            controller: _portal,
            overlayChildBuilder: (context, info) =>
                _panel(context, info, canExpand: more),
            child: TapRegion(
              groupId: _tapGroup,
              onTapOutside: _portal.isShowing
                  ? (_) => _dismiss(restoreFocus: false)
                  : null,
              child: MouseRegion(
                onEnter: (_) => _onPointerRegion(true, panel: false),
                onExit: (_) => _onPointerRegion(false, panel: false),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: AppSpacing.sm,
                  children: [
                    Expanded(
                      child: Text(
                        widget.text,
                        key: const ValueKey('curtain-detail-synopsis'),
                        style: style,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (more)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: width / 2),
                        child: _toggleButton(),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _toggleButton() {
    final p = context.palette;
    final light = p.brightness == Brightness.light;
    return Semantics(
      expanded: _portal.isShowing,
      child: FocusOutline(
        radius: AppRadii.xs,
        color: p.focus,
        child: TextButton(
          key: const ValueKey('curtain-detail-expand'),
          focusNode: _triggerFocus,
          onPressed: _toggle,
          style: TextButton.styleFrom(
            animationDuration: Duration.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                context.isGlass ? AppRadii.pill : AppRadii.xs,
              ),
            ),
            backgroundColor: light
                ? Colors.black.withValues(alpha: 0.08)
                : AppOverlay.chip,
            foregroundColor: p.t1,
            overlayColor: p.ink.withValues(alpha: 0.08),
            minimumSize: const Size(32, 30),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            textStyle: context.isGlass
                ? Theme.of(context).textTheme.labelMedium
                : const TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w500,
                  ),
          ),
          child: Text(
            _portal.isShowing ? '收起' : '展开',
            semanticsLabel: _portal.isShowing ? '收起简介' : '展开简介',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget _panel(
    BuildContext context,
    OverlayChildLayoutInfo info, {
    required bool canExpand,
  }) {
    const margin = AppSpacing.sm;
    const gap = AppSpacing.xs;
    final anchor = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final width = math.min(528.0, info.overlaySize.width - 2 * margin);
    final height = math.min(
      340.0,
      info.overlaySize.height - anchor.bottom - gap - margin,
    );
    // Keep the panel below the synopsis, including when scrolling/resizing.
    if (!canExpand ||
        !anchor.isFinite ||
        anchor.top < _detailChromeHeight(context) ||
        anchor.right <= 0 ||
        anchor.left >= info.overlaySize.width ||
        width < 96 ||
        height < 40) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _dismiss(restoreFocus: false);
      });
      return const SizedBox.shrink();
    }
    final left = anchor.left.clamp(
      margin,
      info.overlaySize.width - width - margin,
    );
    final palette = context.palette;
    return Stack(
      children: [
        Positioned(
          left: left,
          top: anchor.bottom,
          width: width,
          child: TapRegion(
            groupId: _tapGroup,
            child: MouseRegion(
              onEnter: (_) => _onPointerRegion(true, panel: true),
              onExit: (_) => _onPointerRegion(false, panel: true),
              child: Padding(
                // The small visual gap belongs to the panel's hover region.
                padding: const EdgeInsets.only(top: gap),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: height),
                  child: Material(
                    key: const ValueKey('curtain-detail-synopsis-popover'),
                    color: palette.pop,
                    elevation: 6,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.sm),
                      side: BorderSide(color: palette.lineStrong),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Focus(
                        focusNode: _panelFocus,
                        skipTraversal: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppSpacing.sm,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                '影片简介',
                                style: TextStyle(
                                  color: palette.t1,
                                  fontWeight: FontWeight.w600,
                                  fontSize: AppType.title,
                                ),
                              ),
                            ),
                            SelectionArea(
                              child: Text(
                                widget.text,
                                style: TextStyle(
                                  color: palette.t1,
                                  fontSize: AppType.body,
                                  height: 1.65,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DetailMainButton extends StatelessWidget {
  const _DetailMainButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    const p = AppPalette.dark;
    final glass = context.isGlass;
    final width = MediaQuery.sizeOf(context).width;
    final button = FocusOutline(
      radius: AppRadii.pill,
      color: p.focus,
      child: TextButton(
        onPressed: onPressed,
        style:
            TextButton.styleFrom(
              animationDuration: Duration.zero,
              visualDensity: VisualDensity.standard,
              minimumSize: Size(44, _detailActionHeight(context)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.symmetric(
                horizontal: glass && width <= 850 ? 16 : 24,
                vertical: 6,
              ),
              shape: const StadiumBorder(),
              textStyle: TextStyle(
                fontFamily: glass ? AppType.family : null,
                fontFamilyFallback: glass ? AppType.fallback : null,
                fontSize: glass
                    ? width <= 850
                          ? 15
                          : width <= 1180
                          ? 16
                          : width < 1600
                          ? 18
                          : 21
                    : AppType.title,
                fontWeight: FontWeight.w600,
              ),
              foregroundColor: glass ? GlassTokens.leadInk : p.onAccent,
              disabledForegroundColor: p.t3,
            ).copyWith(
              backgroundColor: glass && onPressed != null
                  ? const WidgetStatePropertyAll(Colors.transparent)
                  : WidgetStateProperty.fromMap({
                      WidgetState.disabled: p.s3,
                      WidgetState.hovered: p.accentHover,
                      WidgetState.any: p.accent,
                    }),
            ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(icon, size: 20),
            Flexible(
              child: glass
                  ? Tooltip(
                      message: label,
                      excludeFromSemantics: true,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  : Text(label, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
    return glass && onPressed != null
        ? LiquidGlass(primary: true, interactive: true, child: button)
        : button;
  }
}

String? _firstText(List<String?> candidates) => candidates
    .whereType<String>()
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .firstOrNull;

/// Paints and reports the same successfully decoded fallback frame.
class _TitleBarBackdropFrame extends StatefulWidget {
  const _TitleBarBackdropFrame({
    super.key,
    required this.providers,
    this.previewProviders = const [],
    this.animate = true,
    required this.onFrame,
  });
  final List<ImageProvider> providers;
  final List<ImageProvider> previewProviders;
  final bool animate;
  final void Function(ui.Image? image, bool blurred) onFrame;
  @override
  State<_TitleBarBackdropFrame> createState() => _TitleBarBackdropFrameState();
}

class _TitleBarBackdropFrameState extends State<_TitleBarBackdropFrame>
    with SingleTickerProviderStateMixin {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageStream? _previewStream;
  ImageStreamListener? _previewListener;
  ImageInfo? _frame;
  ImageInfo? _outgoingBlur;
  bool _blurred = false;
  bool _settled = false;
  bool _resolving = false;
  int _epoch = 0;
  late final _reveal = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 220),
  )..addStatusListener((status) {
    if (status == AnimationStatus.completed && _outgoingBlur != null) {
      setState(_releaseOutgoingBlur);
    }
  });

  void _detach() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _listener = null;
    _stream = null;
  }

  void _detachPreview() {
    final listener = _previewListener;
    if (listener != null) _previewStream?.removeListener(listener);
    _previewListener = null;
    _previewStream = null;
  }

  void _releaseOutgoingBlur() {
    _outgoingBlur?.dispose();
    _outgoingBlur = null;
  }

  void _replace(ImageInfo? frame, {required bool blurred}) {
    final previous = _frame;
    final wasBlurred = _blurred;
    _frame = frame;
    _blurred = blurred;
    if (wasBlurred &&
        !blurred &&
        previous != null &&
        frame != null &&
        widget.animate) {
      final outgoing = _tryCloneImageInfo(previous);
      if (outgoing != null) {
        _releaseOutgoingBlur();
        _outgoingBlur = outgoing;
        _reveal.forward(from: 0);
      } else {
        _releaseOutgoingBlur();
        _reveal.value = 1;
      }
    } else if (blurred || frame == null || !widget.animate) {
      _releaseOutgoingBlur();
      _reveal.value = 1;
    }
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  void _applyFrame(ImageInfo? frame, {required bool blurred}) {
    if (_resolving || !mounted) {
      _replace(frame, blurred: blurred);
    } else {
      setState(() => _replace(frame, blurred: blurred));
    }
  }

  void _resolvePreview(int index, int epoch) {
    _detachPreview();
    if (_settled || index >= widget.previewProviders.length) return;
    final stream = widget.previewProviders[index].resolve(
      createLocalImageConfiguration(context),
    );
    _previewStream = stream;
    _previewListener = ImageStreamListener(
      (frame, _) {
        if (!mounted || epoch != _epoch || _settled) {
          frame.dispose();
          return;
        }
        _detachPreview();
        _applyFrame(frame, blurred: true);
      },
      onError: (_, _) {
        if (mounted && epoch == _epoch && !_settled) {
          _resolvePreview(index + 1, epoch);
        }
      },
    );
    stream.addListener(_previewListener!);
  }

  void _resolve(int index) {
    _detach();
    if (index == 0) _detachPreview();
    final epoch = ++_epoch;
    _settled = false;
    if (index >= widget.providers.length) {
      _settled = true;
      _detachPreview();
      _applyFrame(null, blurred: false);
      return;
    }
    final stream = widget.providers[index].resolve(
      createLocalImageConfiguration(context),
    );
    _stream = stream;
    _listener = ImageStreamListener(
      (frame, _) {
        if (!mounted || epoch != _epoch) {
          frame.dispose();
          return;
        }
        _settled = true;
        _detachPreview();
        _applyFrame(frame, blurred: false);
      },
      onError: (_, _) {
        if (mounted && epoch == _epoch) _resolve(index + 1);
      },
    );
    _resolving = true;
    try {
      stream.addListener(_listener!);
      if (index == 0 && !_settled && widget.previewProviders.isNotEmpty) {
        _resolvePreview(0, epoch);
      }
    } finally {
      _resolving = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve(0);
  }

  @override
  void didUpdateWidget(_TitleBarBackdropFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    final providersChanged =
        oldWidget.providers.length != widget.providers.length ||
        widget.providers.asMap().entries.any(
          (entry) => oldWidget.providers[entry.key] != entry.value,
        );
    final previewChanged =
        oldWidget.previewProviders.length != widget.previewProviders.length ||
        widget.previewProviders.asMap().entries.any(
          (entry) => oldWidget.previewProviders[entry.key] != entry.value,
        );
    if (providersChanged || previewChanged) {
      _replace(null, blurred: false);
      _resolve(0);
    }
  }

  @override
  void dispose() {
    _epoch++;
    _detach();
    _detachPreview();
    _reveal.dispose();
    _releaseOutgoingBlur();
    _frame?.dispose();
    super.dispose();
  }

  Widget _buildFrame(
    BuildContext context,
    ui.Image? image, {
    required bool blurred,
    bool wrapGlass = true,
  }) {
    const alignment = Alignment(0, -.4);
    Widget child = RawImage(
      image: image,
      fit: BoxFit.cover,
      alignment: alignment,
      filterQuality: blurred ? FilterQuality.low : FilterQuality.medium,
    );
    if (blurred && image != null) {
      child = ClipRect(
        child: ImageFiltered(
          key: wrapGlass ? const ValueKey('detail-blurred-preview') : null,
          imageFilter: ui.ImageFilter.blur(
            sigmaX: 16,
            sigmaY: 16,
            tileMode: TileMode.clamp,
          ),
          child: child,
        ),
      );
    }
    return wrapGlass && context.isGlass && image != null
        ? GlassArtwork(image: image, alignment: alignment, child: child)
        : child;
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    widget.onFrame(frame?.image, _blurred);
    final current = _buildFrame(context, frame?.image, blurred: _blurred);
    final outgoing = _outgoingBlur;
    if (outgoing == null) return current;
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildFrame(context, outgoing.image, blurred: true, wrapGlass: false),
        FadeTransition(opacity: _reveal, child: current),
      ],
    );
  }
}
