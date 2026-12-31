part of 'desktop_title_bar.dart';

extension _CaptionControls on DesktopTitleBar {
  List<Widget> _windowActions(BuildContext context) {
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.android) return const [];
    return [
    ValueListenableBuilder<bool>(
      valueListenable: windowManager.isAlwaysOnTopNotifier,
      builder: (context, pinned, _) => _WindowButton(
        key: const ValueKey('title-pin-slot'),
        icon: pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
        selected: pinned,
        iconColor: pinned ? context.palette.accentInk : null,
        tooltip: pinned ? '取消置顶' : '窗口置顶',
        onPressed: windowManager.toggleAlwaysOnTop,
      ),
    ),
    if (platform != TargetPlatform.macOS) ...[
      _WindowButton(
        key: const ValueKey('title-minimize-slot'),
        icon: context.isGlass ? Icons.remove_rounded : Icons.minimize_rounded,
        tooltip: '最小化',
        onPressed: windowManager.minimize,
      ),
      ValueListenableBuilder<bool>(
        valueListenable: windowManager.isMaximizedNotifier,
        builder: (context, maximized, _) => _WindowButton(
          key: const ValueKey('title-maximize-slot'),
          icon: maximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          tooltip: maximized ? '向下还原' : '最大化',
          onPressed: windowManager.toggleMaximize,
        ),
      ),
      _WindowButton(
        key: const ValueKey('title-close-slot'),
        icon: Icons.close_rounded,
        tooltip: '关闭',
        isCloseButton: true,
        onPressed: windowManager.onWindowClose,
      ),
    ],
  ];
  }
}
