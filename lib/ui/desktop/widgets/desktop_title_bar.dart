import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/settings/models/appearance_preferences.dart';
import '../window/desktop_window_manager.dart';
import '../../theme/app_icon_assets.dart';
import '../../theme/app_appearance.dart';
import '../../theme/ios_glass.dart';
import '../../theme/liquid_glass.dart';
import '../../theme/app_palette.dart';
import 'focus_ring.dart';
import '../../theme/app_tokens.dart';
import 'artwork_title_bar_style.dart';
import 'home_search_bar_host.dart';
import 'home_title_suggestions.dart';

part 'glass_caption.dart';

/// 与窗口浮层和拖动热区共用的逻辑高度（全端统一 iOS 精简顶栏）。
const double kDesktopTitleBarHeight = 56;
const double kClassicDesktopTitleBarHeight = 56;

double desktopTitleBarHeightOf(BuildContext context) => kDesktopTitleBarHeight;

class DesktopTitleBar extends StatelessWidget {
  final DesktopWindowManager windowManager;
  final String? activeSiteName;
  final String? activeSiteIcon;
  final Map<String, String>? activeSiteHeaders;
  final Widget? configSourceMenu;
  final Widget? configIconTrigger;
  final Widget? overflowMenuTrigger;
  final bool isSettingsPage;
  final bool searchExpanded;
  final VoidCallback? onCloseSearch;
  final VoidCallback? onSettingsPressed;
  final AppThemeMode? themeMode;
  final ValueChanged<AppThemeMode>? onThemeChanged;
  final VoidCallback? onSiteSelectorPressed;
  final Widget? searchBar;
  final VoidCallback? onRefresh;
  final bool refreshBusy;
  final bool sidebarCollapsed;
  final VoidCallback? onSidebarToggle;
  final Widget? navigation;
  final VoidCallback? onPush, onSettingsBack, onDetailBack;
  final VoidCallback? onClassicCatalog;
  final bool welcome, overArtwork;
  final Color? artworkSample;
  final ArtworkTitleBarSample? artworkRegions;

  const DesktopTitleBar({
    super.key,
    required this.windowManager,
    this.activeSiteName,
    this.activeSiteIcon,
    this.activeSiteHeaders,
    this.configSourceMenu,
    this.configIconTrigger,
    this.overflowMenuTrigger,
    this.isSettingsPage = false,
    this.searchExpanded = false,
    this.onCloseSearch,
    this.onSettingsPressed,
    this.themeMode,
    this.onThemeChanged,
    this.onSiteSelectorPressed,
    this.searchBar,
    this.onRefresh,
    this.refreshBusy = false,
    this.sidebarCollapsed = false,
    this.onSidebarToggle,
    this.navigation,
    this.onPush,
    this.onClassicCatalog,
    this.onSettingsBack,
    this.onDetailBack,
    this.welcome = false,
    this.overArtwork = false,
    this.artworkSample,
    this.artworkRegions,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final artwork = overArtwork && !isSettingsPage && !searchExpanded;
    final height = desktopTitleBarHeightOf(context);
    final controls = !welcome && onSettingsBack == null && !isSettingsPage;
    final mac = Theme.of(context).platform == TargetPlatform.macOS;
    final android = Theme.of(context).platform == TargetPlatform.android;
    final foreground = artwork ? Colors.white : palette.t1;
    final back = onSettingsBack ?? onDetailBack;
    final drag = GestureDetector(
      key: ValueKey(
        onDetailBack == null ? 'title-drag-region' : 'detail-drag-region',
      ),
      behavior: HitTestBehavior.opaque,
      onDoubleTap: windowManager.toggleMaximize,
      onPanStart: (_) => windowManager.startDragging(),
      child: const SizedBox.expand(),
    );

    final barContent = Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!mac && !android) drag,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: searchExpanded
                ? Row(
                    children: [
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: SizedBox(
                              key: const ValueKey('title-search-slot'),
                              height: 36,
                              child: TitleBarControlScope(
                                enabled: TitleBarControlScope.enabledOf(context),
                                child: searchBar ?? const InactiveTitleSearch(),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        key: const ValueKey('ios-search-cancel-btn'),
                        onPressed: onCloseSearch,
                        style: TextButton.styleFrom(
                          foregroundColor: palette.ink,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          '取消',
                          style: TextStyle(
                            fontSize: AppType.body,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!android) ...[
                        const SizedBox(width: 6),
                        Row(
                          key: const ValueKey('title-window-actions'),
                          mainAxisSize: MainAxisSize.min,
                          children: _windowActions(context),
                        ),
                      ],
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            if (back != null) ...[
                              SizedBox.square(
                                dimension: 38,
                                child: IosGlassSurface(
                                  radius: BorderRadius.circular(AppRadii.pill),
                                  blur: true,
                                  elevated: true,
                                  floating: true,
                                  overArtwork: artwork,
                                  child: InkWell(
                                    canRequestFocus: false,
                                    customBorder: const CircleBorder(),
                                    onTap: back,
                                    child: Center(
                                      child: Icon(
                                        CupertinoIcons.back,
                                        size: 19,
                                        color: foreground,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            if (isSettingsPage || onSettingsBack != null)
                              Flexible(
                                child: Text(
                                  '设置',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: foreground,
                                  ),
                                ),
                              )
                            else if (welcome) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: Image.asset(
                                  appIconAsset,
                                  width: 26,
                                  height: 26,
                                  filterQuality: FilterQuality.medium,
                                  excludeFromSemantics: true,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  '修狗TV',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: foreground,
                                  ),
                                ),
                              ),
                            ] else if (controls && onDetailBack == null) ...[
                              if (configIconTrigger != null) ...[
                                configIconTrigger!,
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 236,
                                  ),
                                  child: SizedBox(
                                    key: const ValueKey('title-source-slot'),
                                    height: 38,
                                    child: _SiteSourcePill(
                                      siteName: activeSiteName ?? '选择站源',
                                      iconUrl: activeSiteIcon,
                                      headers: activeSiteHeaders,
                                      maxNameWidth: 164,
                                      overArtwork: artwork,
                                      onTap: onSiteSelectorPressed,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (overflowMenuTrigger != null && onDetailBack == null)
                        overflowMenuTrigger!,
                      if (!android) ...[
                        const SizedBox(width: 6),
                        Row(
                          key: const ValueKey('title-window-actions'),
                          mainAxisSize: MainAxisSize.min,
                          children: _windowActions(context),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );

    return ArtworkTitleBarScope(
      active: artwork,
      sample: artworkSample,
      regions: artworkRegions,
      plainForeground: foreground,
      height: height,
      child: SizedBox(
        height: height,
        child: artwork
            ? DecoratedBox(
                key: const ValueKey('title-bar-background'),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x8A080A0F), Colors.transparent],
                  ),
                ),
                child: barContent,
              )
            : IosGlassSurface(
                key: const ValueKey('title-bar-background'),
                radius: BorderRadius.zero,
                blur: true,
                floating: true,
                edge: false,
                borderSide: Border(
                  bottom: BorderSide(width: 0.5, color: palette.line),
                ),
                child: barContent,
              ),
      ),
    );
  }
}

/// 标题栏内的侧栏开关：收起时提供展开入口，展开时可收起。
class SidebarTitleBarToggle extends StatefulWidget {
  const SidebarTitleBarToggle({
    super.key,
    required this.collapsed,
    required this.onPressed,
  });

  final bool collapsed;
  final VoidCallback onPressed;

  @override
  State<SidebarTitleBarToggle> createState() => _SidebarTitleBarToggleState();
}

class _SidebarTitleBarToggleState extends State<SidebarTitleBarToggle> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'sidebar-toggle');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    // 指针操作不保留键盘焦点环；Tab / Enter / Space 仍由 FocusRing 处理。
    onPointerDown: (_) => _focusNode.unfocus(),
    child: _WindowButton(
      icon: widget.collapsed ? Icons.menu_rounded : Icons.menu_open_rounded,
      tooltip: widget.collapsed ? '展开侧栏' : '收起侧栏',
      focusNode: _focusNode,
      onPressed: widget.onPressed,
    ),
  );
}

/// 首页站源胶囊按钮（直接显示站源名称）
bool _startsWithEmoji(String text) {
  final trimmed = text.trimLeft();
  if (trimmed.isEmpty) return false;
  final rune = trimmed.runes.first;
  return (rune >= 0x2600 && rune <= 0x27BF) ||
      (rune >= 0x1F000 && rune <= 0x1FAFF);
}

class _SiteSourcePill extends StatelessWidget {
  final String siteName;
  final String? iconUrl;
  final Map<String, String>? headers;
  final double maxNameWidth;
  final bool overArtwork;
  final VoidCallback? onTap;

  const _SiteSourcePill({
    required this.siteName,
    this.iconUrl,
    this.headers,
    required this.maxNameWidth,
    this.overArtwork = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final foreground = overArtwork ? Colors.white : palette.t1;
    final hasUrl = iconUrl != null && iconUrl!.trim().isNotEmpty;
    final pill = SizedBox(
      height: 38,
      child: IosGlassSurface(
        radius: BorderRadius.circular(AppRadii.pill),
        blur: true,
        elevated: true,
        floating: true,
        overArtwork: overArtwork,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          customBorder: const StadiumBorder(),
          hoverColor: foreground.withValues(alpha: .08),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasUrl) ...[
                  TitleBarSourceIcon(
                    iconUrl: iconUrl,
                    headers: headers,
                    color: onTap == null
                        ? foreground.withValues(alpha: .38)
                        : foreground,
                  ),
                  const SizedBox(width: 7),
                ] else if (!_startsWithEmoji(siteName)) ...[
                  Icon(
                    CupertinoIcons.tv,
                    size: 15,
                    color: onTap == null
                        ? foreground.withValues(alpha: .38)
                        : foreground.withValues(alpha: .88),
                  ),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    siteName,
                    style: TextStyle(
                      fontSize: AppType.label,
                      fontWeight: FontWeight.w600,
                      color: onTap == null
                          ? foreground.withValues(alpha: .38)
                          : foreground,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 5),
                Icon(
                  CupertinoIcons.chevron_down,
                  size: 13,
                  color: onTap == null
                      ? foreground.withValues(alpha: .38)
                      : foreground.withValues(alpha: .72),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Semantics(
      enabled: onTap != null,
      child: FocusRing(
        onTap: onTap,
        color: foreground,
        semanticLabel: '选择站源：$siteName',
        borderRadius: BorderRadius.circular(AppRadii.pill),
        child: pill,
      ),
    );
  }
}

/// 统一 Windows 按钮悬浮样式组件
class _WindowButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isCloseButton;
  final bool action, selected;
  final Color? iconColor;
  final FocusNode? focusNode;

  const _WindowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isCloseButton = false,
    this.action = false,
    this.selected = false,
    this.iconColor,
    this.focusNode,
  });

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) =>
      ArtworkForeground(builder: (context, ink) => _button(context, ink));

  Widget _button(BuildContext context, ArtworkTitleBarStyle? ink) {
    final palette = AppPalette.of(context);
    final classic = AppAppearance.of(context).isClassic;
    final action = widget.action && !classic;
    final glass = context.isGlass;
    final buttonSize = glass
        ? GlassTokens.captionButtonSize(MediaQuery.sizeOf(context).width)
        : 36.0;
    final enabled = widget.onPressed != null;
    final artwork = ink?.isArtwork == true;
    final semanticInk = widget.iconColor == null || !artwork
        ? widget.iconColor
        : MediaQuery.highContrastOf(context)
        ? ink!.foreground
        : Color.lerp(ink!.foreground, widget.iconColor, .2);
    Color backgroundColor = Colors.transparent;
    Color iconColor = semanticInk ?? ink?.foreground ?? palette.t2;
    if (_isHovered && enabled) {
      if (widget.isCloseButton) {
        backgroundColor = AppPalette.windowCloseHover;
        iconColor = Colors.white;
      } else {
        backgroundColor = artwork
            ? ink!.foreground.withValues(alpha: .10)
            : palette.hover;
        iconColor = semanticInk ?? ink?.foreground ?? palette.t1;
      }
    }
    if (!enabled) iconColor = iconColor.withValues(alpha: .38);

    return Semantics(
      enabled: enabled,
      selected: widget.selected,
      child: FocusRing(
        color: ink?.foreground,
        onTap: widget.onPressed,
        focusNode: widget.focusNode,
        semanticLabel: widget.tooltip,
        borderRadius: BorderRadius.circular(
          action || glass
              ? AppRadii.pill
              : classic
              ? ClassicTokens.xsRadius
              : AppRadii.xs,
        ),
        child: Tooltip(
          message: widget.tooltip,
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 600),
          child: MouseRegion(
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: GestureDetector(
              onTap: widget.onPressed,
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: Duration.zero,
                width: glass || action
                    ? buttonSize
                    : classic
                    ? 44
                    : 46,
                height: glass || action
                    ? buttonSize
                    : desktopTitleBarHeightOf(context),
                decoration: BoxDecoration(
                  color: backgroundColor,
                  shape: action || glass
                      ? BoxShape.circle
                      : BoxShape.rectangle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  widget.icon,
                  size: glass && action ? 18 : 16,
                  color: iconColor,
                  shadows: _isHovered && widget.isCloseButton
                      ? null
                      : ink?.shadows,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compatibility entry point; both appearances share one input and popup.
class ClassicHomeSearchBarHost extends StatelessWidget {
  const ClassicHomeSearchBarHost({
    super.key,
    this.loadHotTitles,
    this.loadHotTitlePage,
    this.enabled = true,
  });

  final bool enabled;
  final Future<List<String>> Function()? loadHotTitles;
  final HotTitlePageLoader? loadHotTitlePage;

  @override
  Widget build(BuildContext context) => HomeSearchBarHost(
    loadHotTitles: loadHotTitles,
    loadHotTitlePage: loadHotTitlePage,
    enabled: enabled,
  );
}
