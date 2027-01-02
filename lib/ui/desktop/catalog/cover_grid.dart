import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/settings/models/appearance_preferences.dart';
import '../../theme/app_palette.dart';
import '../../theme/xtv_icons.dart';

/// Shared by the More overlay and the slivers below it. The local width from
/// layout constraints takes precedence over the window size for split views.
class CoverGridScope extends InheritedWidget {
  const CoverGridScope({
    super.key,
    required this.columns,
    required this.onChanged,
    this.scrollSpeed = AppearancePreferences.defaultScrollSpeed,
    this.onScrollSpeedChanged,
    required super.child,
  });
  final int? columns;
  final ValueChanged<int?> onChanged;
  final double scrollSpeed;
  final ValueChanged<double>? onScrollSpeedChanged;

  static CoverGridScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoverGridScope>();

  static int maximum(TargetPlatform platform) =>
      platform == TargetPlatform.android ? 7 : 10;

  static int count(double width, TargetPlatform platform, int? manual) =>
      (manual ?? ((width + 120) / 160).round()).clamp(2, maximum(platform));

  static ({int columns, double gap, double inset, double tileWidth}) layout(
    BuildContext context,
    double width,
  ) {
    final columns = count(
      width,
      Theme.of(context).platform,
      of(context)?.columns,
    );
    final inset = math.min(width * .04, width >= 1160 ? 48.0 : 24.0);
    final available = width - 2 * inset;
    final gap = math.min(16.0, available / columns * .095);
    return (
      columns: columns,
      gap: gap,
      inset: inset,
      tileWidth: (available - (columns - 1) * gap) / columns,
    );
  }

  @override
  bool updateShouldNotify(CoverGridScope oldWidget) =>
      oldWidget.columns != columns ||
      oldWidget.scrollSpeed != scrollSpeed ||
      oldWidget.onScrollSpeedChanged != onScrollSpeedChanged;
}

class CoverCountSlider extends StatefulWidget {
  const CoverCountSlider({super.key});
  static const double height = 82;
  @override
  State<CoverCountSlider> createState() => _CoverCountSliderState();
}

class _CoverCountSliderState extends State<CoverCountSlider> {
  int? _dragging;

  @override
  Widget build(BuildContext context) {
    final grid = CoverGridScope.of(context)!;
    final platform = Theme.of(context).platform;
    final max = CoverGridScope.maximum(platform);
    final manual = _dragging ?? grid.columns;
    final value = CoverGridScope.count(
      MediaQuery.sizeOf(context).width,
      platform,
      manual,
    );
    final palette = context.palette;
    final automatic = manual == null;
    return Container(
      height: CoverCountSlider.height,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.divider)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(XtvIcons.layoutGrid, size: 17, color: palette.textBody),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '封面数量',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: palette.textTitle,
                    ),
                  ),
                ),
                Text(
                  '$value 列',
                  style: TextStyle(color: palette.textSub, fontSize: 13),
                ),
                const SizedBox(width: 10),
                Semantics(
                  selected: automatic,
                  child: TextButton(
                    onPressed: () => grid.onChanged(null),
                    style: TextButton.styleFrom(
                      foregroundColor: automatic
                          ? palette.accent
                          : palette.textSub,
                      backgroundColor: automatic
                          ? palette.accent.withValues(alpha: .12)
                          : palette.wash,
                      minimumSize: const Size(48, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      '自动',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 40,
            child: Slider(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              min: 2,
              max: max.toDouble(),
              divisions: max - 2,
              activeColor: palette.accent,
              value: value.toDouble(),
              semanticFormatterCallback: (v) => '每行 ${v.round()} 张封面',
              onChanged: (v) => setState(() => _dragging = v.round()),
              onChangeEnd: (v) {
                setState(() => _dragging = null);
                grid.onChanged(v.round());
              },
            ),
          ),
        ],
      ),
    );
  }
}

class ScrollSpeedSlider extends StatelessWidget {
  const ScrollSpeedSlider({super.key});
  static const double height = 82;

  @override
  Widget build(BuildContext context) {
    final grid = CoverGridScope.of(context);
    final onChanged = grid?.onScrollSpeedChanged;
    if (grid == null || onChanged == null) {
      return const SizedBox.shrink();
    }
    final value = AppearancePreferences.normalizeScrollSpeed(grid.scrollSpeed);
    final isDefault = value == AppearancePreferences.defaultScrollSpeed;
    final palette = context.palette;
    return Container(
      height: height,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.divider)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(XtvIcons.gauge, size: 17, color: palette.textBody),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '滑动速度',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: palette.textTitle,
                    ),
                  ),
                ),
                Text(
                  '${value.toStringAsFixed(1)}×',
                  style: TextStyle(color: palette.textSub, fontSize: 13),
                ),
                const SizedBox(width: 10),
                Semantics(
                  selected: isDefault,
                  child: TextButton(
                    onPressed: isDefault
                        ? null
                        : () => onChanged(
                              AppearancePreferences.defaultScrollSpeed,
                            ),
                    style: TextButton.styleFrom(
                      foregroundColor: isDefault
                          ? palette.accent
                          : palette.textSub,
                      disabledForegroundColor: palette.accent,
                      backgroundColor: isDefault
                          ? palette.accent.withValues(alpha: .12)
                          : palette.wash,
                      disabledBackgroundColor:
                          palette.accent.withValues(alpha: .12),
                      minimumSize: const Size(48, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      '默认',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 40,
            child: Slider(
              key: const ValueKey('more-scroll-speed-slider'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              min: AppearancePreferences.minScrollSpeed,
              max: AppearancePreferences.maxScrollSpeed,
              divisions: 20,
              activeColor: palette.accent,
              value: value,
              semanticFormatterCallback: (v) =>
                  '滑动速度 ${v.toStringAsFixed(1)} 倍',
              onChanged: (v) =>
                  onChanged(AppearancePreferences.normalizeScrollSpeed(v)),
            ),
          ),
        ],
      ),
    );
  }
}
