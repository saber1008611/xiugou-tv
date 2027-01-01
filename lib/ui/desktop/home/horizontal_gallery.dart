part of 'netflix_home_view.dart';

/// Each visible category owns an independent horizontal rail. Wait until the
/// initial feed has settled so later publications cannot overwrite lazy rows.
class _GalleryRow extends StatefulWidget {
  const _GalleryRow({
    super.key,
    required this.home,
    required this.category,
    required this.width,
    required this.gutter,
  });

  final NetflixHomeView home;
  final VodCategory category;
  final double width, gutter;

  @override
  State<_GalleryRow> createState() => _GalleryRowState();
}

class _GalleryRowState extends State<_GalleryRow> {
  bool _requested = false;

  @override
  void didUpdateWidget(_GalleryRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.home.isLoading && !oldWidget.home.isLoading) _requested = false;
  }

  void _requestFirstPage() {
    if (_requested) return;
    _requested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final home = widget.home;
      final id = widget.category.id;
      if (!home.isLoading &&
          !home.categoryLoadingMore.contains(id) &&
          (home.categoryItemsMap[id]?.isEmpty ?? true)) {
        home.onLoadMoreCategory?.call(widget.category);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final home = widget.home;
    final category = widget.category;
    void open() => home.onCategoryTap(category);
    final items = home.categoryItemsMap[category.id] ?? const <VodItem>[];
    final loading =
        home.isLoading || home.categoryLoadingMore.contains(category.id);
    final canLoad = category.id.isNotEmpty && home.onLoadMoreCategory != null;
    final available = widget.width - 2 * widget.gutter;
    final columns = math.max(1, (available / 248).round());
    final width = ((available + 14) / columns - 14).clamp(172.0, 320.0);
    final size = Size(width, width * 9 / 16);
    if (items.isEmpty) {
      final autoLoad =
          !loading &&
          canLoad &&
          !_requested &&
          !home.categoryHasMore.containsKey(category.id);
      if (autoLoad) _requestFirstPage();
      return Container(
        height: size.height + 66,
        padding: EdgeInsets.symmetric(horizontal: widget.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _GalleryHeading(category.name, open),
            Expanded(
              child: Center(
                child: loading || autoLoad
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : canLoad
                    ? TextButton.icon(
                        icon: const Icon(XtvIcons.refreshCw, size: 16),
                        label: const Text('暂无内容，重新加载'),
                        onPressed: () => home.onLoadMoreCategory!(category),
                      )
                    : const Text('暂无内容'),
              ),
            ),
          ],
        ),
      );
    }

    final tagsFor = posterTagsFor(items);
    final decode = _homeDecodeFor(context, size, cover: true);
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        dragDevices: {
          ...ScrollConfiguration.of(context).dragDevices,
          PointerDeviceKind.mouse,
        },
      ),
      child: _GalleryPosterRail(
        key: ValueKey(category.id),
        title: category.name,
        onOpen: open,
        gutter: widget.gutter,
        size: size,
        count: items.length,
        hasMore: home.categoryHasMore[category.id] ?? false,
        loadingMore: home.categoryLoadingMore.contains(category.id),
        onLoadMore: canLoad && !home.isLoading
            ? () => home.onLoadMoreCategory!(category)
            : null,
        cardBuilder: (context, index) => _galleryCard(
          context,
          home,
          items[index],
          size,
          decode,
          tagsFor(items[index]),
        ),
      ),
    );
  }
}

Widget _galleryCard(
  BuildContext context,
  NetflixHomeView home,
  VodItem item,
  Size size,
  _HomeDecode decode,
  EmbyPosterTags? tags,
) {
  return MediaHold(
    key: ValueKey((item.siteKey, item.id)),
    onHold:
        home.onItemSearch != null &&
            !item.isFolder &&
            (item.action?.trim().isEmpty ?? true) &&
            item.name.trim().isNotEmpty
        ? () => home.onItemSearch!(item)
        : null,
    child: _GalleryPosterCard(
      size: size,
      title: item.name,
      subtitle: item.remarks ?? '',
      score: item.score,
      tags: tags,
      isEmby: item.sourceType == VodSourceType.emby,
      artwork: _galleryImage(
        _galleryPoster(home, item, decode),
        context.palette,
      ),
      onTap: () => home.onItemTap(item),
    ),
  );
}

class _GalleryCategoryGrid extends StatelessWidget {
  const _GalleryCategoryGrid(this.home, this.items);
  final NetflixHomeView home;
  final List<VodItem> items;

  @override
  Widget build(BuildContext context) {
    final tagsFor = posterTagsFor(items);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final layout = CoverGridScope.layout(
          context,
          constraints.crossAxisExtent,
        );
        final size = Size(layout.tileWidth, layout.tileWidth * 9 / 16);
        final decode = _homeDecodeFor(context, size, cover: true);
        return SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: layout.inset),
          sliver: SliverGrid.builder(
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: layout.columns,
              crossAxisSpacing: layout.gap,
              mainAxisSpacing: layout.gap * 1.5,
              mainAxisExtent: size.height,
            ),
            itemBuilder: (context, i) => _galleryCard(
              context,
              home,
              items[i],
              size,
              decode,
              tagsFor(items[i]),
            ),
          ),
        );
      },
    );
  }
}
