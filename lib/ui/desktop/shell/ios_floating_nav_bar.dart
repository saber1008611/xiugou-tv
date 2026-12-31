import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/settings/models/appearance_preferences.dart';
import '../../theme/app_palette.dart';
import '../../theme/app_tokens.dart';
import '../../theme/ios_glass.dart';

/// Single floating capsule tabs in exact user-specified order:
/// 片库 | 首页 | 搜索 | 我的 | 设置.
enum IosDockTab {
  catalog('片库'),
  home('首页'),
  search('搜索'),
  library('我的'),
  settings('设置');

  const IosDockTab(this.label);
  final String label;
}

/// Bottom clearance reserved by scrollable pages so content clears the floating dock.
const double kIosFloatingDockHeight = 84.0;

class IosFloatingNavBar extends StatelessWidget {
  const IosFloatingNavBar({
    super.key,
    required this.current,
    required this.onSelect,
    this.alignment = NavBarAlignment.center,
  });

  /// Nullable so pages opened from the overflow menu (e.g. 直播) leave no tab falsely lit.
  final IosDockTab? current;
  final ValueChanged<IosDockTab> onSelect;
  final NavBarAlignment alignment;

  static const double _slotWidth = 52.0;
  static const double _barHeight = 54.0;
  static const double _padding = 4.0;
  static const double _indicatorHeight = _barHeight - _padding * 2;

  static Alignment _resolveAlignment(NavBarAlignment value) => switch (value) {
    NavBarAlignment.left => Alignment.bottomLeft,
    NavBarAlignment.center => Alignment.bottomCenter,
    NavBarAlignment.right => Alignment.bottomRight,
  };

  static IconData _iconFor(IosDockTab tab, bool selected) => switch (tab) {
    IosDockTab.catalog =>
      selected
          ? CupertinoIcons.square_grid_2x2_fill
          : CupertinoIcons.square_grid_2x2,
    IosDockTab.home =>
      selected ? CupertinoIcons.house_fill : CupertinoIcons.house,
    IosDockTab.search => CupertinoIcons.search,
    IosDockTab.library =>
      selected ? CupertinoIcons.person_fill : CupertinoIcons.person,
    IosDockTab.settings =>
      selected ? CupertinoIcons.gear_solid : CupertinoIcons.gear,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dark = p.brightness == Brightness.dark;
    final duration = AppMotion.durationOf(
      context,
      const Duration(milliseconds: 240),
    );
    final selectedIndex = current?.index;
    final capsuleWidth =
        _slotWidth * IosDockTab.values.length + _padding * 2;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: AnimatedAlign(
          alignment: _resolveAlignment(alignment),
          duration: duration,
          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
          child: SizedBox(
            width: capsuleWidth,
            height: _barHeight,
            child: IosGlassSurface(
              key: const ValueKey('ios-floating-nav-bar'),
              radius: BorderRadius.circular(AppRadii.pill),
              blur: true,
              elevated: true,
              floating: true,
              child: Padding(
                padding: const EdgeInsets.all(_padding),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedPositioned(
                      duration: duration,
                      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                      left: (selectedIndex ?? 0) * _slotWidth,
                      top: 0,
                      width: _slotWidth,
                      height: _indicatorHeight,
                      child: AnimatedOpacity(
                        duration: AppMotion.durationOf(context, AppMotion.fast),
                        opacity: selectedIndex == null ? 0 : 1,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppRadii.pill,
                              ),
                              color: p.ink.withValues(alpha: dark ? .24 : .13),
                              border: Border.all(
                                width: .75,
                                color: p.ink.withValues(
                                  alpha: dark ? .28 : .18,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final tab in IosDockTab.values)
                          _DockIconButton(
                            tab: tab,
                            icon: _iconFor(tab, tab == current),
                            selected: tab == current,
                            width: _slotWidth,
                            height: _indicatorHeight,
                            onTap: () => onSelect(tab),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({
    required this.tab,
    required this.icon,
    required this.selected,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final IosDockTab tab;
  final IconData icon;
  final bool selected;
  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? p.ink : p.t2;
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: Tooltip(
        message: tab.label,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 500),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('ios-dock-tab-${tab.name}'),
            onTap: onTap,
            customBorder: const StadiumBorder(),
            hoverColor: p.t1.withValues(alpha: .06),
            splashColor: p.ink.withValues(alpha: .12),
            highlightColor: p.ink.withValues(alpha: .08),
            child: SizedBox(
              width: width,
              height: height,
              child: Center(
                child: Icon(
                  icon,
                  size: tab == IosDockTab.search ? 22 : 21,
                  color: color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
