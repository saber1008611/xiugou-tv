import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// The two side buttons share the exit command. Do not synthesize key presses
/// or handle pointer-up: either would risk closing two layers for one click.
class MouseSideBack extends StatelessWidget {
  const MouseSideBack({super.key, required this.onBack, required this.child});
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).platform != TargetPlatform.windows) return child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.kind != PointerDeviceKind.mouse ||
            (event.buttons != kBackMouseButton &&
                event.buttons != kForwardMouseButton)) {
          return;
        }
        if (ModalRoute.of(context)?.isCurrent == false) return;
        onBack();
      },
      child: child,
    );
  }
}
