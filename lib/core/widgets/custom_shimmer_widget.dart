import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../utils/extension.dart';

class CustomShimmerWidget extends StatelessWidget {
  const CustomShimmerWidget({
    super.key,
    this.color,
    required this.child,
  });
  /// Skeleton color; defaults to the theme's hint gray.
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = color ?? context.colors.textHint;
    return Shimmer.fromColors(
      baseColor: base.withValues(alpha: 0.5),
      highlightColor: base.withValues(alpha: 0.8),
      child: child,
    );
  }
}
