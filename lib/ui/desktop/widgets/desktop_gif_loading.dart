import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_tokens.dart';

/// Clean native iOS-style loading indicator (replaces legacy dog GIF assets).
class DesktopGifLoading extends StatelessWidget {
  const DesktopGifLoading({super.key, required this.label});

  // Kept for source/test compatibility.
  static const firstAsset = 'assets/config_loading/load01.gif';
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final light = palette.brightness == Brightness.light;
    return Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: light
                  ? Colors.black.withValues(alpha: 0.05)
                  : Colors.white.withValues(alpha: 0.10),
            ),
            child: Center(
              child: CupertinoActivityIndicator(
                radius: 14,
                color: palette.t1,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.t1,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
