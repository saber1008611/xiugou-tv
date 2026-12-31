import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';

class CurtainCatalogHeader extends StatelessWidget {
  const CurtainCatalogHeader({
    super.key,
    this.sourceName,
    this.onSource,
    this.sourceControl,
    required this.list,
    required this.onListChanged,
    required this.ratingPick,
    required this.onRefresh,
  });

  final String? sourceName;
  final ValueChanged<BuildContext>? onSource;
  final bool list;
  final ValueChanged<bool>? onListChanged;
  final Widget ratingPick;
  final Widget? sourceControl;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    if (sourceControl == null) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey('curtain-browse-heading'),
      padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.sm),
      child: Align(alignment: Alignment.centerLeft, child: sourceControl!),
    );
  }
}
