part of 'desktop_config_source_menu.dart';

class _SourceCapsule extends StatelessWidget {
  const _SourceCapsule({
    required this.host,
    required this.configName,
    required this.expanded,
    required this.onOpen,
  });

  final DesktopConfigSourceMenu host;
  final String configName;
  final bool expanded;
  final ValueChanged<BuildContext> onOpen;

  @override
  Widget build(BuildContext context) {
    if (host.displayMode == SourceMenuDisplayMode.configIconOnly) {
      return ArtworkForeground(builder: _buildConfigIcon);
    }
    if (host.displayMode == SourceMenuDisplayMode.overflowMoreButton) {
      return ArtworkForeground(builder: _buildOverflowButton);
    }
    return ArtworkForeground(builder: _build);
  }

  Widget _buildConfigIcon(BuildContext context, ArtworkTitleBarStyle? ink) {
    final palette = AppPalette.of(context);
    final enabled = !host.busy && TitleBarControlScope.enabledOf(context);
    final overArt = host.overArtwork;
    final foreground = overArt ? Colors.white : palette.ink;
    final description = '主配置：$configName';
    final iconUrl = resolveSiteIconUrl(
      host.summary.iconResolved ? host.summary.icon : host.summary.icon,
    );
    return Semantics(
      button: true,
      enabled: enabled,
      expanded: expanded,
      label: description,
      child: Tooltip(
        message: description,
        excludeFromSemantics: true,
        child: Builder(
          builder: (trigger) => SizedBox.square(
            dimension: 38,
            child: IosGlassSurface(
              key: const ValueKey('top-config-icon-btn'),
              radius: BorderRadius.circular(AppRadii.pill),
              blur: true,
              elevated: true,
              floating: true,
              overArtwork: overArt,
              child: InkWell(
                canRequestFocus: false,
                customBorder: const CircleBorder(),
                onTap: enabled ? () => onOpen(trigger) : null,
                child: Center(
                  child: iconUrl != null
                      ? SiteSourceIcon(
                          iconUrl: iconUrl,
                          headers: host.siteHeaders,
                          size: 18,
                        )
                      : Icon(
                          CupertinoIcons.square_stack_3d_up_fill,
                          size: 18,
                          color: enabled
                              ? foreground
                              : foreground.withValues(alpha: .38),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverflowButton(BuildContext context, ArtworkTitleBarStyle? ink) {
    final palette = AppPalette.of(context);
    final enabled = !host.busy && TitleBarControlScope.enabledOf(context);
    final overArt = host.overArtwork;
    final foreground = overArt ? Colors.white : palette.t1;
    return Semantics(
      button: true,
      enabled: enabled,
      expanded: expanded,
      label: '更多菜单',
      child: Tooltip(
        message: '更多',
        excludeFromSemantics: true,
        child: Builder(
          builder: (trigger) => SizedBox.square(
            dimension: 38,
            child: IosGlassSurface(
              key: const ValueKey('top-overflow-menu-btn'),
              radius: BorderRadius.circular(AppRadii.pill),
              blur: true,
              elevated: true,
              floating: true,
              overArtwork: overArt,
              child: InkWell(
                canRequestFocus: false,
                customBorder: const CircleBorder(),
                onTap: enabled ? () => onOpen(trigger) : null,
                child: Center(
                  child: Icon(
                    CupertinoIcons.ellipsis,
                    size: 19,
                    color: enabled
                        ? foreground
                        : foreground.withValues(alpha: .38),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _build(BuildContext context, ArtworkTitleBarStyle? ink) {
    final emby = host.embySourceNav;
    final embyActive = emby?.active == true;
    final site = host._siteLabel;
    final narrowWindow = MediaQuery.sizeOf(context).width <= 960;
    final description = [
      if (embyActive) '当前片库：Emby · ${emby!.label}',
      '主配置：$configName',
      if (!embyActive && site != null) '点播站源：$site',
      if (host.busy) '正在切换' else if (host.playbackActive) '播放中不可切换',
    ].join('，');
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow =
            narrowWindow ||
            (context.isGlass &&
                constraints.maxWidth <
                    GlassTokens.sourceWidthFor(
                      MediaQuery.textScalerOf(context),
                      9,
                    )) ||
            constraints.maxWidth <= DesktopConfigSourceMenu.narrowCapsuleWidth;
        final preferredWidth = !host._unified
            ? DesktopConfigSourceMenu.labelWidth
            : narrow
            ? DesktopConfigSourceMenu.narrowCapsuleWidth
            : DesktopConfigSourceMenu.capsuleWidth;
        final width = constraints.hasTightWidth
            ? constraints.maxWidth
            : math.min(constraints.maxWidth, preferredWidth);
        final content = _contents(
          AppPalette.of(context),
          ink: ink,
          site: site,
          narrow: narrow,
          iconOnly: width <= DesktopConfigSourceMenu.compactWidth,
          enabled: !host.busy && TitleBarControlScope.enabledOf(context),
        );
        return Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: SizedBox(
            width: width,
            height: context.isGlass
                ? GlassTokens.capsuleHeight(MediaQuery.sizeOf(context).width)
                : DesktopConfigSourceMenu.capsuleHeight,
            child: Builder(
              builder: (trigger) => _button(trigger, description, content, ink),
            ),
          ),
        );
      },
    );
  }

  Widget _button(
    BuildContext context,
    String description,
    Widget content,
    ArtworkTitleBarStyle? ink,
  ) {
    final palette = AppPalette.of(context);
    final enabled = !host.busy && TitleBarControlScope.enabledOf(context);
    final open = enabled ? () => onOpen(context) : null;
    const radius = BorderRadius.all(Radius.circular(AppRadii.pill));
    final surface = Material(
      color: expanded
          ? palette.wash
          : host.overArtwork
          ? (context.isGlass ? Colors.transparent : AppOverlay.fill)
          : Colors.transparent,
      animationDuration: Duration.zero,
      shape: StadiumBorder(
        side: BorderSide(
          color: context.isGlass && !expanded ? Colors.transparent : expanded
              ? palette.ink
              : host.overArtwork
              ? AppOverlay.line
              : palette.lineStrong,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        canRequestFocus: false,
        onTap: open,
        hoverDuration: Duration.zero,
        hoverColor: host.overArtwork ? AppOverlay.fillHover : palette.hover,
        customBorder: const StadiumBorder(),
        child: content,
      ),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      expanded: expanded,
      label: description,
      child: Tooltip(
        message: description,
        excludeFromSemantics: true,
        child: FocusRing(
          color: ink?.foreground,
          onTap: open,
          borderRadius: radius,
          child: SizedBox.expand(
            child: context.isGlass
                ? LiquidGlass(artwork: host.overArtwork, interactive: enabled, child: surface)
                : surface,
          ),
        ),
      ),
    );
  }

  Widget _contents(
    AppPalette palette, {
    ArtworkTitleBarStyle? ink,
    required String? site,
    required bool narrow,
    required bool iconOnly,
    required bool enabled,
  }) {
    final foreground = enabled
        ? ink?.foreground ?? palette.t1
        : (ink?.foreground ?? palette.t1).withValues(alpha: .38);
    Widget label(String name) => Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AppType.label,
        fontWeight: FontWeight.w500,
        color: foreground,
        shadows: ink?.shadows,
      ),
    );
    final emby = host.embySourceNav;
    final embyActive = emby?.active == true;
    final text = embyActive
        ? (narrow
              ? label('Emby')
              : Row(
                  children: [
                    label('Emby'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: label('·'),
                    ),
                    Flexible(child: label(emby!.label)),
                  ],
                ))
        : site != null && !narrow
        ? Row(
            children: [
              Flexible(child: label(configName)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: label('·'),
              ),
              Flexible(child: label(site)),
            ],
          )
        : label(site ?? configName);
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: iconOnly ? 0 : 10),
        child: Row(
          mainAxisAlignment: iconOnly
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            if (embyActive)
              Icon(
                Icons.video_library_outlined,
                size: 16,
                color: foreground,
                shadows: ink?.shadows,
              )
            else if (site != null)
              TitleBarSourceIcon(
                iconUrl: host.siteIcon,
                headers: host.siteHeaders,
                color: foreground,
                shadows: ink?.shadows,
              )
            else
              Icon(
                Icons.layers_outlined,
                size: 16,
                color: foreground,
                shadows: ink?.shadows,
              ),
            if (!iconOnly) ...[
              const SizedBox(width: 6),
              Expanded(child: text),
              const SizedBox(width: 2),
              Icon(
                Icons.expand_more_rounded,
                size: 14,
                color: foreground,
                shadows: ink?.shadows,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
