import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

const mediaHoldDuration = Duration(milliseconds: 1500);

/// A real long-press recognizer lets a scroll or a seek win before the deadline.
class MediaHold extends StatelessWidget {
  const MediaHold({
    super.key,
    required this.child,
    this.onHold,
    this.onStart,
    this.onEnd,
    this.onCancel,
  });
  final Widget child;
  final VoidCallback? onHold, onCancel;
  final GestureLongPressStartCallback? onStart;
  final GestureLongPressEndCallback? onEnd;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    gestures: {
      if (onHold != null || onStart != null)
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: mediaHoldDuration),
              (r) => r
                ..onLongPress = onHold
                ..onLongPressStart = onStart
                ..onLongPressEnd = onEnd
                ..onLongPressCancel = onCancel,
            ),
    },
    child: child,
  );
}
