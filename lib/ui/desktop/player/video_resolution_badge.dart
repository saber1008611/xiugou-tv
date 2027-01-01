import 'package:flutter/material.dart';
import '../../../core/player/models/player_state.dart';
import '../../theme/liquid_glass.dart';
import '../../theme/app_tokens.dart';
import 'player_glass.dart';

class VideoResolutionBadge extends StatelessWidget {
  const VideoResolutionBadge(this.dimensions, {super.key});
  final VideoDimensions dimensions;

  @override
  Widget build(BuildContext context) {
    if (dimensions.width <= 0 || dimensions.height <= 0) {
      return const SizedBox.shrink();
    }
    return Semantics(
      label: '视频分辨率 ${dimensions.width} × ${dimensions.height}',
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('player-resolution'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: context.isGlass
            ? PlayerGlass.lens(tint: const Color(0x850D1016), shadow: false)
            : BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(AppRadii.xs),
              ),
        child: Text(
          '${dimensions.width} × ${dimensions.height}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: AppType.caption,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
