import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_tokens.dart';
import '../widgets/desktop_config_loading.dart';
import 'app_dialog.dart';

/// 等待可放弃的加载；取消不会被当作空结果或加载失败。
/// 统一采用原生 iOS 风格毛玻璃指示器浮层（替代旧版小狗 GIF）。
Future<({T? value, bool cancelled})> loadWithDialog<T>({
  required BuildContext context,
  required Future<T?> Function() load,
  String label = '正在获取详情…',
  bool useLoadingGif = false,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final result = Completer<({T? value, bool cancelled})>();
  void cancel() {
    if (!result.isCompleted) result.complete((value: null, cancelled: true));
  }

  final route = AppDialogRoute<void>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    builder: (_) => PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) cancel();
      },
      child: _IosLoadingHud(
        label: label,
        onCancel: cancel,
        showLabel: useLoadingGif,
      ),
    ),
  );
  unawaited(navigator.push(route).then((_) => cancel()));
  unawaited(Future<T?>.sync(load).then<void>((value) {
    if (!result.isCompleted) result.complete((value: value, cancelled: false));
  }, onError: (Object error, StackTrace stack) {
    if (!result.isCompleted) result.completeError(error, stack);
  }));

  try {
    return await result.future;
  } finally {
    // invariant: 站源可在其上方弹出扫码窗口，只移除本次加载持有的路由。
    if (navigator.mounted && route.isActive) navigator.removeRoute(route);
  }
}

class _IosLoadingHud extends StatelessWidget {
  const _IosLoadingHud({
    required this.label,
    required this.onCancel,
    required this.showLabel,
  });

  final String label;
  final VoidCallback onCancel;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final light = palette.brightness == Brightness.light;
    return Dialog(
      key: const ValueKey('detail-loading'),
      backgroundColor: Colors.transparent,
      elevation: 0,
      constraints: const BoxConstraints(),
      insetPadding: const EdgeInsets.all(AppSpacing.xl),
      child: Container(
        constraints: const BoxConstraints(minWidth: 168),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: light
              ? Colors.white.withValues(alpha: 0.90)
              : const Color(0xE61C1F2B),
          border: Border.all(
            color: Colors.white.withValues(alpha: light ? 0.95 : 0.16),
            width: 0.9,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: light ? 0.12 : 0.42),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(28, 22, 28, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showLabel)
              DesktopConfigLoading(label: label)
            else
              Semantics(
                liveRegion: true,
                label: label,
                child: CupertinoActivityIndicator(
                  radius: 15,
                  color: palette.t1,
                ),
              ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: onCancel,
              style: TextButton.styleFrom(
                foregroundColor: palette.accent,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }
}
