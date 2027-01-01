part of 'netflix_home_view.dart';

const _gallerySmallRadius = BorderRadius.all(Radius.circular(14));

ImageProvider? _galleryPoster(
  NetflixHomeView home,
  VodItem item,
  _HomeDecode size,
) => _homePoster(item, size, home.imageProviderFor, highRes: false);

Widget _galleryImage(
  ImageProvider? image,
  AppPalette palette, {
  Widget? placeholder,
}) {
  final fallback =
      placeholder ??
      ColoredBox(
        color: palette.raised,
        child: Center(
          child: Icon(XtvIcons.clapperboard, size: 36, color: palette.textDim),
        ),
      );
  return image == null
      ? fallback
      : Image(
          image: image,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => fallback,
        );
}

class _GalleryArrow extends StatelessWidget {
  const _GalleryArrow({
    required this.back,
    required this.tooltip,
    required this.onPressed,
  });
  final bool back;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return FocusOutline(
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(back ? XtvIcons.chevronLeft : XtvIcons.chevronRight),
        style: IconButton.styleFrom(
          backgroundColor: palette.card.withValues(alpha: .94),
          hoverColor: palette.hover,
          foregroundColor: palette.textMain,
          side: BorderSide(color: palette.borderStrong, width: .8),
        ),
      ),
    );
  }
}

class _GalleryHeading extends StatelessWidget {
  const _GalleryHeading(this.title, this.onOpen);
  final String title;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final color = context.palette.textTitle;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(XtvIcons.chevronRight, size: 18, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryPosterRail extends StatefulWidget {
  const _GalleryPosterRail({
    super.key,
    required this.title,
    required this.onOpen,
    required this.count,
    required this.cardBuilder,
    this.gutter = 36,
    required this.size,
    this.hasMore = false,
    this.loadingMore = false,
    this.onLoadMore,
  });
  final String title;
  final VoidCallback onOpen;
  final int count;
  final IndexedWidgetBuilder cardBuilder;
  final double gutter;
  final Size size;
  final bool hasMore, loadingMore;
  final VoidCallback? onLoadMore;

  @override
  State<_GalleryPosterRail> createState() => _GalleryPosterRailState();
}

class _GalleryPosterRailState extends State<_GalleryPosterRail> {
  final _scroll = ScrollController();
  bool _hovered = false;
  bool _pendingLoad = false;
  double? _pendingAdvance;

  @override
  void didUpdateWidget(_GalleryPosterRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count != oldWidget.count ||
        widget.loadingMore != oldWidget.loadingMore ||
        widget.hasMore != oldWidget.hasMore) {
      _pendingLoad = false;
    }
    if (widget.count > oldWidget.count && _pendingAdvance != null) {
      final delta = _pendingAdvance!;
      _pendingAdvance = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _page(delta);
      });
    } else if (!widget.hasMore ||
        (oldWidget.loadingMore && !widget.loadingMore)) {
      _pendingAdvance = null;
    }
  }

  void _requestMore({double? advanceStep}) {
    if (!widget.hasMore ||
        widget.loadingMore ||
        _pendingLoad ||
        widget.onLoadMore == null) {
      return;
    }
    _pendingLoad = true;
    if (advanceStep != null) _pendingAdvance = advanceStep;
    widget.onLoadMore!();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _page(double delta) {
    if (!_scroll.hasClients) return;
    final target = (_scroll.offset + delta).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (AppMotion.reduced(context)) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: AppMotion.rowScroll,
          curve: AppMotion.ease,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.gutter),
            child: _GalleryHeading(widget.title, widget.onOpen),
          ),
          SizedBox(
            height: widget.size.height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final showArrows =
                    _hovered &&
                    (widget.hasMore ||
                        widget.count * (widget.size.width + 14) +
                                2 * widget.gutter >
                            constraints.maxWidth);
                return Stack(
                  children: [
                    NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification.metrics.axis == Axis.horizontal &&
                            (notification is ScrollUpdateNotification ||
                                notification is ScrollEndNotification) &&
                            notification.metrics.extentAfter <=
                                (widget.size.width + 14) * 2) {
                          _requestMore();
                        }
                        return false;
                      },
                      child: ListView.builder(
                        key: PageStorageKey(widget.key),
                        primary: false,
                        itemExtent: widget.size.width + 14,
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.gutter,
                        ),
                        itemCount: widget.count + (widget.loadingMore ? 1 : 0),
                        itemBuilder: (context, index) => Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: index == widget.count
                              ? SizedBox(
                                  width: widget.size.width,
                                  height: widget.size.height,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: context.palette.raised,
                                      borderRadius: _gallerySmallRadius,
                                    ),
                                    child: Center(
                                      child: SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: context.palette.textDim,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : _PosterAnchor(
                                  child: widget.cardBuilder(context, index),
                                ),
                        ),
                      ),
                    ),
                    if (showArrows) ...[
                      Positioned(
                        left: 12,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: _GalleryArrow(
                            back: true,
                            tooltip: '向左滚动',
                            onPressed: () => _page(-460),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 12,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: _GalleryArrow(
                            back: false,
                            tooltip: '向右滚动',
                            onPressed: () {
                              if (!_scroll.hasClients) return;
                              final pos = _scroll.position;
                              if (pos.pixels < pos.maxScrollExtent - .5) {
                                _page(460);
                                if (pos.pixels + 460 >=
                                    pos.maxScrollExtent -
                                        (widget.size.width + 14) * 2) {
                                  _requestMore();
                                }
                              } else if (widget.hasMore &&
                                  !widget.loadingMore) {
                                _requestMore(advanceStep: 460);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _GalleryPosterCard extends StatelessWidget {
  const _GalleryPosterCard({
    required this.title,
    required this.subtitle,
    required this.artwork,
    required this.onTap,
    required this.size,
    this.score,
    this.isEmby = false,
    this.tags,
  });
  final String title, subtitle;
  final String? score;
  final Widget artwork;
  final Size size;
  final VoidCallback onTap;
  final bool isEmby;
  final EmbyPosterTags? tags;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final compact = size.width < 160;
    final inset = math.min(9.0, size.width * .055);
    final fontSize = (size.width * .1).clamp(10.0, AppType.label);
    final scaled = MediaQuery.textScalerOf(context).scale(fontSize);
    final showSubtitle = size.height > scaled * 3.6 + inset;
    return FocusRing(
      onTap: onTap,
      semanticLabel: isEmby
          ? [
              title,
              _taggedSubtitle(tags, subtitle),
            ].where((s) => s.isNotEmpty).join('，')
          : title,
      borderRadius: _gallerySmallRadius,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          key: const ValueKey('gallery-poster-card'),
          width: size.width,
          height: size.height,
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: palette.raised,
            borderRadius: _gallerySmallRadius,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              artwork,
              DecoratedBox(
                key: const ValueKey('gallery-poster-scrim'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, .62, .82, 1],
                    colors: dark
                        ? const [
                            Colors.transparent,
                            Colors.transparent,
                            Color(0x47000000),
                            Color(0xB8000000),
                          ]
                        : const [
                            Color(0x00FFFFFF),
                            Color(0x00FFFFFF),
                            Color(0xA3FFFFFF),
                            Color(0xF5FFFFFF),
                          ],
                  ),
                ),
              ),
              Positioned(
                left: inset,
                right: inset,
                bottom: inset,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: fontSize,
                              fontWeight: FontWeight.bold,
                              color: palette.textTitle,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (showSubtitle && subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: fontSize,
                          color: dark
                              ? const Color(0xE6FFFFFF)
                              : palette.textBody,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (tags case final badges? when !compact)
                Positioned(top: 7, left: 7, child: badges),
              if (score case final value? when !compact && value.isNotEmpty)
                Positioned(
                  top: 7,
                  left: isEmby ? null : 7,
                  right: isEmby ? 7 : null,
                  child: _GalleryScore(score: value),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryScore extends StatelessWidget {
  const _GalleryScore({required this.score});
  final String score;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0x66000000) : const Color(0xE6FFFFFF),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: dark ? const Color(0x66777777) : const Color(0x29000000),
          width: .5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              XtvIcons.star,
              size: 13,
              color: dark ? const Color(0xFFFFD27D) : const Color(0xFF704000),
            ),
            const SizedBox(width: 2),
            Text(
              score,
              style: TextStyle(
                color: dark ? const Color(0xFFFFD27D) : const Color(0xFF704000),
                fontWeight: FontWeight.bold,
                fontSize: AppType.label,
                fontFeatures: AppType.numbers,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
