import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// A big round call button (one to one and group calls) with its label under it; 72 px, well past the
/// 48 px minimum, with a small press squash.
class CallRoundButton extends StatefulWidget {
  const CallRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
    this.iconColor,
    this.size = 72,
    this.selected,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  /// White on the red or green circle unless set.
  final Color? iconColor;

  /// 72 for the main buttons, 60 for Mute and Audio; both past 48.
  final double size;

  /// For a toggle (Mute): read out as on or off.
  final bool? selected;

  @override
  State<CallRoundButton> createState() => CallRoundButtonState();
}

class CallRoundButtonState extends State<CallRoundButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reduceMotion = prefersLessMotion(context);
    return Semantics(
      button: true,
      toggled: widget.selected,
      label: widget.label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (_) => setState(() => _pressed = false),
            onTap: widget.onPressed,
            child: AnimatedScale(
              scale: _pressed && !reduceMotion ? 0.94 : 1,
              duration: const Duration(milliseconds: 90),
              curve: Curves.easeOut,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
                // White on the red or green circle in both looks.
                child: Icon(
                  widget.icon,
                  color: widget.iconColor ?? FixedColors.white,
                  size: widget.size * 0.44,
                ),
              ),
            ),
          ),
          const Gap(10),
          ExcludeSemantics(
            child: Text(
              widget.label,
              style: TextStyles.t2.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
