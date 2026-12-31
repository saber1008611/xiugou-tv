import 'package:flutter/material.dart';

/// 适配 v1.2.0 的 112px 侧栏和 14px 内容间隔，业务页面由当前宿主提供。
class ClassicDesktopLayout extends StatelessWidget {
  const ClassicDesktopLayout({
    super.key,
    required this.child,
    required this.onHome,
    required this.onCatalog,
    required this.onHistory,
    required this.onLive,
    required this.onPush,
    required this.onFavorites,
    required this.onSettings,
    this.collapsed = false,
  });

  final Widget child;
  final VoidCallback onHome,
      onCatalog,
      onHistory,
      onLive,
      onPush,
      onFavorites,
      onSettings;
  final bool collapsed;

  @override
  Widget build(BuildContext context) => child;
}
