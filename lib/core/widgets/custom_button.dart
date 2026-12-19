import 'package:flutter/material.dart';
import '../animation/fade_rise.dart';
import '../../utils/extension.dart';

class CustomButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final bool isLoading;
  final Color? backgroundColor;
  final Color? textColor;
  final double? width;
  final double? height;
  final Widget? icon;
  final TextStyle? textStyle;
  final Color? progressColor;

  const CustomButton({
    super.key,
    required this.text,
    this.onPressed,
    this.isLoading = false,
    this.backgroundColor,
    this.textColor,
    this.width,
    this.height,
    this.icon,
    this.textStyle,
    this.progressColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PressScale(
      enabled: onPressed != null && !isLoading,
      child: SizedBox(
        width: width ?? double.infinity,
        height: height ?? 60,
        child: ElevatedButton(
          onPressed: isLoading ? null : onPressed,

          style: ElevatedButton.styleFrom(
            elevation: 0.0,
            backgroundColor: backgroundColor ?? colors.accent,
            // Same #E0E0E0 as before in light, so a loading button stays visible.
            disabledBackgroundColor: colors.divider,
            foregroundColor: textColor ?? colors.onAccent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(50),
            ),
          ),
          child: isLoading
              ? SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      progressColor ?? colors.accent,
                    ),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      text,
                      style:
                          textStyle ??
                          const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    if (icon != null) ...[const SizedBox(width: 8), icon!],
                  ],
                ),
        ),
      ),
    );
  }
}
