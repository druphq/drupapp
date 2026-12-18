import 'package:flutter/material.dart';
import 'package:drup/utils/extension.dart';

class LocationDotWidget extends StatelessWidget {
  const LocationDotWidget({
    super.key,
    required this.bgColor,
    this.isActive = false,
    this.size = 16.0,
  });

  final Color bgColor;
  final bool isActive;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isActive ? bgColor : Colors.transparent,
        shape: BoxShape.circle,
        border: isActive
            ? null
            : Border.all(color: context.colors.divider, width: 1.5),
      ),
      child: isActive
          ? Icon(Icons.circle, color: context.colors.onAccent, size: size / 1.6)
          : null,
    );
  }
}
