import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/api/models/vod_models.dart';
import '../../../core/config/models/builtin_sites.dart' show builtinDoubanSite;
import '../../../core/config/models/history_record.dart';
import '../../../core/net/http_client_factory.dart';
import '../../../core/net/tmdb_image_router.dart';
import '../../../core/settings/models/tmdb_preferences.dart';
import '../../theme/ambient_poster_backdrop.dart';
import '../../theme/app_appearance.dart';
import '../../theme/app_palette.dart';
import '../../theme/app_tokens.dart';
import '../../theme/liquid_glass.dart';
import '../catalog/catalog_poster_tags.dart';
import '../catalog/poster_image.dart';
import '../catalog/vod_grid_view.dart';
import '../components/curtain_panels.dart';
import '../dialogs/history_sections.dart' show formatPlaybackTime;
import '../library/emby_tag.dart';
import '../library/watch_artwork.dart';
import '../widgets/desktop_title_bar.dart' show desktopTitleBarHeightOf;
import '../widgets/desktop_window_frame.dart';
import '../widgets/focus_ring.dart';
import '../widgets/playing_marker.dart';

part 'curtain_home_artwork.dart';
part 'home_artwork_backdrop.dart';
part 'home_hero_image.dart';
part 'curtain_home_hero.dart';
part 'curtain_home_rails.dart';
part 'glass_home_hero.dart';
part 'glass_home_cards.dart';
part 'tmdb_home_backdrop.dart';
part 'classic_home_view.dart';

/// 焦点图可请求已知图床的大图或横版剧照。宽度为物理像素解码预算。
class PosterSpec {
  const PosterSpec({
    required this.targetWidth,
    this.highRes = false,
    this.urlOverride,
  });

  final int targetWidth;
  final bool highRes;
  final String? urlOverride;
}

/// 当前站源已经取得的推荐、分类与用户自己的续播记录。点片仍由调用方导航。
class NetflixHomeView extends StatelessWidget {
  const NetflixHomeView({
    super.key,
    required this.categoryItemsMap,
    required this.categories,
    this.billboardItems,
    this.categoryHasMore = const {},
    this.categoryLoadingMore = const {},
    this.onLoadMoreCategory,
    required this.onItemTap,
    required this.onCategoryTap,
    this.imageProviderFor,
    this.stillUrlFor,
    this.stillUrlsFor,
    this.stillScope,
    this.synopsisFor,
    this.isLoading = false,
    this.scrollController,
    this.onScrollNotification,
    this.history = const [],
    this.configIdentity,
    this.historyImageFor,
    this.watchArtwork,
    this.loadResumePoster,
    this.onResume,
    this.siteName,
    this.onBrowse,
    this.onViewHistory,
    this.error,
    this.onRetry,
    this.onHeroArtworkFrame,
    this.onTitleBarArtwork,
    this.showHistoryRail = true,
    this.quickCategories,
    this.activeCategoryId,
    this.onSelectInPageCategory,
    this.activeCategorySlivers,
    this.categoryLoading = false,
    this.onItemSearch,
    this.gridImageProviderFor,
  });

  final Map<String, List<VodItem>> categoryItemsMap;
  final List<VodCategory> categories;
  final bool showHistoryRail;
  final List<VodCategory>? quickCategories;

  /// Null = `全部推荐` (Hero + unified vertical poster grid). Non-null = selected
  /// category grid rendered inline inside the SAME `CustomScrollView` (zero
  /// page rebuild; Hero stays permanently mounted above and only scrolls away
  /// on vertical user scrolling).
  final String? activeCategoryId;
  final ValueChanged<VodCategory?>? onSelectInPageCategory;
  final List<Widget>? activeCategorySlivers;
  final bool categoryLoading;
  final ValueChanged<VodItem>? onItemSearch;
  final ImageProvider? Function(VodItem item)? gridImageProviderFor;

  /// null 表示没有独立推荐接口，可取首个非空分类；空榜不伪装成有榜单数据。
  final List<VodItem>? billboardItems;
  final Map<String, bool> categoryHasMore;
  final Set<String> categoryLoadingMore;
  final ValueChanged<VodCategory>? onLoadMoreCategory;
  final ValueChanged<VodItem> onItemTap;
  final ValueChanged<VodCategory> onCategoryTap;
  final ImageProvider? Function(VodItem item, PosterSpec spec)?
  imageProviderFor;
  final Future<String?> Function(VodItem item)? stillUrlFor, synopsisFor;
  final Future<List<String>> Function(VodItem item)? stillUrlsFor;

  /// 剧照查询与图片源的签名；换配置后不复用上一条目的缓存。
  final Object? stillScope;
  final bool isLoading;
  final ScrollController? scrollController;
  final NotificationListenerCallback<ScrollNotification>? onScrollNotification;
  final List<HistoryRecord> history;
  final String? configIdentity;

  /// 与「我的」共用快照与横图回退，Emby 不走站源详情。
  final WatchArtwork? watchArtwork;
  final ImageProvider? Function(HistoryRecord record)? historyImageFor;
  final Future<String?> Function(String siteKey, String vodId)?
  loadResumePoster;
  final ValueChanged<HistoryRecord>? onResume;
  final String? siteName;
  final VoidCallback? onBrowse, onRetry, onViewHistory;
  final void Function(ImageInfo? frame, Size viewport)? onHeroArtworkFrame;
  final void Function(ImageInfo?, Size, Alignment, List<Gradient>)?
  onTitleBarArtwork;
  final String? error;

  static const double topBarExtent = 52;

  /// 顶部高清不透明海报区高度（+50% 高度，底部柔滑融入下方 VeneraX 半透底图）。
  static double heroExtentOf(
    BuildContext context, {
    double? width,
    double? viewportHeight,
  }) {
    final w = width ?? MediaQuery.sizeOf(context).width;
    final topChrome =
        (context.isGlass ? desktopTitleBarHeightOf(context) : topBarExtent) +
        12;
    return topChrome + (w < 640 ? 236.0 : 324.0) + 20.0;
  }

  List<VodItem> _gridItemsForActiveCategory() {
    final effectiveId = activeCategoryId ??
        (quickCategories?.firstOrNull?.id ?? categories.firstOrNull?.id);
    if (effectiveId != null) {
      return categoryItemsMap[effectiveId] ?? const <VodItem>[];
    }
    final seen = <(String?, String)>{};
    final merged = <VodItem>[];
    void addAll(Iterable<VodItem>? items) {
      if (items == null) return;
      for (final item in items) {
        if (item.isFolder || item.action != null) continue;
        if (seen.add((item.siteKey, item.id))) {
          merged.add(item);
        }
      }
    }

    addAll(billboardItems);
    for (final c in categories) {
      addAll(categoryItemsMap[c.id]);
    }
    if (merged.isEmpty) {
      for (final items in categoryItemsMap.values) {
        addAll(items);
      }
    }
    return merged;
  }

  List<VodItem> _focusItems() {
    final ranked = billboardItems;
    final rows = categories
        .map((c) => categoryItemsMap[c.id])
        .whereType<List<VodItem>>();
    final source =
        ranked ??
        rows.where((items) => items.isNotEmpty).firstOrNull ??
        const <VodItem>[];
    final seen = <(String?, String)>{};
    return source
        .where(
          (item) =>
              !item.isFolder &&
              item.action == null &&
              seen.add((item.siteKey, item.id)),
        )
        .take(ranked == null ? 6 : 10)
        .toList();
  }

  bool _inCurrentConfig(HistoryRecord record) =>
      record.configIdentity == null || record.configIdentity == configIdentity;

  List<HistoryRecord> _continueWatching() {
    if (onResume == null || history.isEmpty) return const [];
    final latest = <(bool, String?, String?, String), HistoryRecord>{};
    for (final r in history) {
      // Emby 的下一集、续看和最近播放按记录 ID 区分，不能按 TVBox 影片折叠。
      final key = r.isEmby
          ? (true, null, null, r.id)
          : (false, r.configIdentity, r.siteKey, r.vodId.isEmpty ? r.id : r.vodId);
      if (latest[key] == null || r.timestamp > latest[key]!.timestamp) {
        latest[key] = r;
      }
    }
    // 已看完最新一集时，不把同片更早的半集捞回「继续观看」。
    return latest.values.where((r) {
      if (r.vodName.trim().isEmpty) return false;
      if (r.isEmby) return r.vodId.trim().isNotEmpty && !r.embyPlayed;
      return !r.isFinished &&
          r.positionMs >= 0 &&
          (r.playUrl.trim().isNotEmpty ||
              r.episodeUrl.trim().isNotEmpty ||
              ((r.siteKey ?? '').trim().isNotEmpty &&
                  r.vodId.trim().isNotEmpty));
    }).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  Map<(String, String), VodItem> _resumeFeedCovers(
    List<HistoryRecord> resumes,
    List<VodItem> focusItems,
    List<VodCategory> rows,
  ) {
    final covers = <(String, String), VodItem>{};
    if (resumes.isEmpty) return covers;
    for (final item in (billboardItems ?? focusItems).followedBy(
      rows.expand((row) => categoryItemsMap[row.id]!),
    )) {
      final siteKey = item.siteKey;
      if (siteKey == null ||
          siteKey.isEmpty ||
          item.id.isEmpty ||
          item.isFolder ||
          item.action != null) {
        continue;
      }
      final identity = (siteKey, item.id);
      final current = covers[identity];
      if (current == null ||
          (current.pic.trim().isEmpty && item.pic.trim().isNotEmpty)) {
        covers[identity] = item;
      }
    }
    return covers;
  }

  ImageProvider? _rowCover(VodItem item, _HomeDecode decode) =>
      _homePoster(item, decode, imageProviderFor, highRes: decode.width > 540);

  Widget _resumeArtwork(
    HistoryRecord record,
    VodItem? fromFeed,
    _HomeDecode decode,
  ) {
    final fallback = _resumePoster(record, fromFeed, decode);
    return watchArtwork?.history(record, fallback) ?? fallback;
  }

  Widget _resumePoster(
    HistoryRecord record,
    VodItem? fromFeed,
    _HomeDecode decode,
  ) {
    if (record.isEmby) {
      return _Artwork(
        title: record.vodName,
        image: historyImageFor?.call(record),
      );
    }
    final siteKey = record.siteKey;
    final saved = record.vodPic.trim();
    final local = _inCurrentConfig(record);
    final feed = local ? fromFeed?.pic.trim() : null;
    final load = local ? loadResumePoster : null;
    return _Artwork(
      key: ValueKey((record.configIdentity, siteKey, record.vodId)),
      title: record.vodName,
      resumeCovers: (
        snapshot: historyImageFor?.call(record),
        saved: saved,
        feed: feed == saved ? null : feed,
        decode: decode,
        load:
            load == null ||
                siteKey == null ||
                siteKey.trim().isEmpty ||
                record.vodId.trim().isEmpty
            ? null
            : () => load(siteKey, record.vodId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final focusItems = _focusItems();
    final owner = watchArtwork?.activity.ownerKey;
    final scope = ValueKey((
      configIdentity, stillScope, owner, siteName,
      focusItems.firstOrNull?.siteKey ?? categories
          .map((c) => categoryItemsMap[c.id]?.firstOrNull?.siteKey)
          .whereType<String>().firstOrNull,
    ));
    final classic = AppAppearance.of(context).isClassic;
    return _HomeBackdrop(
      key: scope,
      home: this,
      child: classic ? _ClassicHomeView(home: this) : _curtain(context, focusItems, scope),
    );
  }

  Widget _curtain(BuildContext context, List<VodItem> focusItems, Key scope) {
    final resumes = _continueWatching();
    final pillCategories = quickCategories ?? categories;
    final gridItems = _gridItemsForActiveCategory();
    return LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final glass = context.isGlass;
          final railGutter = glass
              ? GlassTokens.gutter(width)
              : _railGutter(width);
          final height = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : MediaQuery.sizeOf(context).height;
          final extent = heroExtentOf(
            context,
            width: width,
            viewportHeight: height,
          );
          final hero = focusItems.isEmpty
              ? null
              : _HeroBillboard(
                  key: ValueKey(siteName),
                  homeScope: ValueKey((key, scope)),
                  stillScope: stillScope,
                  items: focusItems,
                  extent: extent,
                  gutter: railGutter,
                  footerInset: glass ? 36 : 32,
                  siteName: siteName,
                  resumes: resumes
                      .where((r) => !r.isEmby && r.hasResumePosition && _inCurrentConfig(r))
                      .toList(growable: false),
                  onResume: onResume,
                  onItemTap: onItemTap,
                  stillUrlFor: stillUrlFor,
                  stillUrlsFor: stillUrlsFor,
                  synopsisFor: synopsisFor,
                  imageProviderFor: imageProviderFor,
                );
          final light = Theme.of(context).brightness == Brightness.light;
          final palette = context.palette;
          final topSafePad =
              (glass ? desktopTitleBarHeightOf(context) : topBarExtent) + 12;

          Widget buildResumeCapsule(HistoryRecord latest) {
            final subtitle = _resumeSubtitle(latest);
            return Padding(
              padding: EdgeInsets.fromLTRB(railGutter, 16, railGutter, 0),
              child: Material(
                color: light
                    ? Colors.white.withValues(alpha: 0.62)
                    : Colors.white.withValues(alpha: 0.10),
                shape: StadiumBorder(
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: light ? 0.85 : 0.18),
                    width: 0.85,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onResume?.call(latest),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: palette.accent,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '继续观看 · ',
                                  style: TextStyle(
                                    color: palette.t2,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                TextSpan(
                                  text: latest.vodName,
                                  style: TextStyle(
                                    color: palette.t1,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (subtitle.isNotEmpty)
                                  TextSpan(
                                    text: ' · $subtitle',
                                    style: TextStyle(
                                      color: palette.t2,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: AppType.label),
                          ),
                        ),
                        if (onViewHistory != null) ...[
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: onViewHistory,
                            borderRadius: BorderRadius.circular(16),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '查看全部',
                                    style: TextStyle(
                                      fontSize: AppType.caption,
                                      fontWeight: FontWeight.w600,
                                      color: palette.accent,
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 16,
                                    color: palette.accent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          Widget buildCategoryPillBar() {
            final cats = pillCategories;
            final effectiveActiveId =
                activeCategoryId ?? (cats.isNotEmpty ? cats.first.id : null);
            return Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 14),
              child: SizedBox(
                height: 38,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView.separated(
                        padding: EdgeInsets.symmetric(horizontal: railGutter),
                        scrollDirection: Axis.horizontal,
                        itemCount: cats.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final cat = cats[index];
                          final selected = effectiveActiveId == cat.id;
                          return Semantics(
                            button: true,
                            selected: selected,
                            child: Material(
                              color: selected
                                  ? palette.accent
                                  : Colors.white.withValues(
                                      alpha: light ? 0.78 : 0.14,
                                    ),
                              shape: StadiumBorder(
                                side: BorderSide(
                                  color: selected
                                      ? Colors.transparent
                                      : Colors.white.withValues(
                                          alpha: light ? 0.92 : 0.18,
                                        ),
                                  width: 0.85,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () {
                                  if (onSelectInPageCategory != null) {
                                    onSelectInPageCategory!(cat);
                                  } else {
                                    onCategoryTap(cat);
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Center(
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          cat.name,
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: AppType.label,
                                            fontWeight: selected
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            color: selected
                                                ? Colors.white
                                                : palette.t1,
                                          ),
                                        ),
                                        if (selected && categoryLoading) ...[
                                          const SizedBox(width: 6),
                                          const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.8,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                Colors.white,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final defaultGrid = VodGridView(
            items: gridItems,
            onItemTap: onItemTap,
            onItemSearch: onItemSearch,
            imageProviderFor: gridImageProviderFor,
            asSliver: true,
          );

          final view = CustomScrollView(
            controller: scrollController,
            primary: false,
            slivers: [
              // Sliver #1: Full-bleed cover poster Hero permanently mounted;
              // melts softly via ShaderMask into the full-window frosted poster
              // backdrop below. NEVER hidden on category switch.
              SliverToBoxAdapter(
                child: hero ?? SizedBox(height: topSafePad),
              ),
              // Sliver #2+: Resume capsule, category pills, and vertical poster
              // grid float DIRECTLY over the vivid full-window frosted poster
              // (no opaque white/dark sheet cutting the window in half!).
              if (showHistoryRail && resumes.isNotEmpty)
                SliverToBoxAdapter(
                  child: buildResumeCapsule(resumes.first),
                ),
              if (pillCategories.isNotEmpty)
                SliverToBoxAdapter(child: buildCategoryPillBar()),
              if (activeCategorySlivers != null)
                ...activeCategorySlivers!
              else if (hero == null && gridItems.isEmpty)
                SliverToBoxAdapter(
                  child: CurtainStatusPanel(
                    title: error != null
                        ? '暂时无法加载'
                        : isLoading
                        ? '正在加载推荐…'
                        : '当前站源暂无推荐',
                    message: error,
                    loading: isLoading,
                    icon: error != null
                        ? Icons.error_outline_rounded
                        : Icons.movie_outlined,
                    actionLabel: error != null
                        ? '重试'
                        : isLoading
                        ? null
                        : '浏览片库',
                    onAction: error != null ? onRetry : onBrowse,
                  ),
                )
              else if (gridItems.isEmpty && isLoading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else
                categoryLoading
                    ? SliverOpacity(opacity: 0.55, sliver: defaultGrid)
                    : defaultGrid,
              if (activeCategorySlivers == null &&
                  activeCategoryId != null &&
                  categoryLoadingMore.contains(activeCategoryId))
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height:
                      (glass ? 52 : 40) +
                      DesktopWindowFrame.bottomDockInsetOf(context),
                ),
              ),
            ],
          );
          return ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: view,
          );
        },
    );
  }
}

Widget? _resumeMarker(HistoryRecord record) => record.isEmby
    ? null
    : PlayingMarker(
        configIdentity: record.configIdentity,
        siteKey: record.siteKey,
        vodId: record.vodId,
      );

String _taggedSubtitle(EmbyPosterTags? tags, String subtitle) => [
  if (tags?.showSource == true) 'Emby',
  if (tags?.played == true) '已看',
  if (subtitle.isNotEmpty) subtitle,
].join(' · ');

EmbyPosterTags? Function(HistoryRecord) _resumeTagsFor(
  List<HistoryRecord> resumes,
) {
  final hasLocal = resumes.any((record) => !record.isEmby);
  return (record) {
    if (!record.isEmby || (!hasLocal && !record.embyPlayed)) return null;
    return EmbyPosterTags(showSource: hasLocal, played: record.embyPlayed);
  };
}

String _resumeCaption(HistoryRecord record) => [
  if (record.isEmby &&
      record.sourceName.trim().isNotEmpty &&
      record.sourceName.trim() != 'Emby')
    record.sourceName,
  if (record.episodeName.isNotEmpty) record.episodeName,
].join(' · ');

String? _resumeNote(HistoryRecord record) {
  if (!record.isEmby && record.isFinished) return '已看完';
  if (record.resumePosition == null) return record.isEmby ? null : '未开始';
  return record.durationMs > 0
      ? '剩 ${((record.durationMs - record.positionMs) / 60000).ceil()} 分钟'
      : '已看 ${formatPlaybackTime(record.positionMs)}';
}

String _resumeSubtitle(HistoryRecord record, {bool classic = false}) {
  if (classic && !record.isEmby) return record.episodeName;
  final caption = _resumeCaption(record);
  return [if (caption.isNotEmpty) caption, ?_resumeNote(record)].join(' · ');
}

double _wideFraction(double width) => ((width - 960) / 320).clamp(0.0, 1.0);
double _railGutter(double width) =>
    AppSpacing.xl + AppSpacing.xl * _wideFraction(width);

(String, IconData) _itemAction(VodItem item, String? siteName) {
  final key = item.siteKey ?? '';
  final name = siteName ?? item.siteName;
  if (key == builtinDoubanSite.key ||
      (key.isEmpty && name == builtinDoubanSite.name) ||
      item.id.startsWith('msearch:')) {
    return ('搜索片源', Icons.search_rounded);
  }
  if (item.action != null) return ('打开项目', Icons.open_in_new_rounded);
  if (item.isFolder) return ('打开目录', Icons.folder_open_rounded);
  // 缺少来源时不推断点片会播放或一定会进详情。
  if (key.isEmpty && (name ?? '').isEmpty) {
    return ('查找片源', Icons.search_rounded);
  }
  return ('查看影片', Icons.info_outline_rounded);
}

String _itemMeta(VodItem item) {
  final remarks = item.remarks?.trim() ?? '';
  final inRemarks = remarks.split(RegExp(r'\s*[/·|]\s*')).toSet();
  return {
    for (final v in [item.year, item.typeName, item.area])
      if (v != null && v.trim().isNotEmpty && !inRemarks.contains(v.trim()))
        v.trim(),
    if (remarks.isNotEmpty) remarks,
  }.join(' · ');
}
