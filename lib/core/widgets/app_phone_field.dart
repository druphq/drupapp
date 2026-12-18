import 'package:drup/resources/app_assets.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/resources/app_strings.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';

class AppPhoneField extends StatelessWidget {
  const AppPhoneField({
    super.key,
    required this.hint,
    this.controller,
    this.borderRadius,
    this.validator,
    this.style,
  });
  final String hint;
  final double? borderRadius;
  final String? Function(String?)? validator;
  final TextEditingController? controller;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fieldEdge = BorderSide(width: 1.5, color: colors.inputFill);
    return Column(
      children: [
        TextFormField(
          controller: controller,
          keyboardType: TextInputType.number,
          validator: validator,
          style: style ?? TextStyles.h4,
          maxLength: 11,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9]')),
            FilteringTextInputFormatter.deny(RegExp(r'^\+')),
            FilteringTextInputFormatter.deny(RegExp(r'^234')),
            LengthLimitingTextInputFormatter(12),
            FilteringTextInputFormatter.digitsOnly,
          ],
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            filled: true,
            fillColor: colors.inputFill,
            contentPadding: const EdgeInsets.symmetric(vertical: 10.0),
            prefixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Gap(20.0),
                Container(
                  clipBehavior: Clip.hardEdge,
                  height: 40.0,
                  width: 25,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Corners.c8),
                  ),
                  child: Image.asset(AppAssets.ngFlag.assetName),
                ),
                const Gap(5.0),
                Text(AppStrings.ngCode, style: TextStyles.h4),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10.0),
                  child: SizedBox(
                    height: 40.0,
                    child: VerticalDivider(color: colors.textSecondary),
                  ),
                ),
                const Gap(5.0),
              ],
            ),
            hintText: hint,
            hintStyle: TextStyles.body2.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w300,
              fontSize: 18,
            ),
            disabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: colors.textPrimary),
            ),
            border: OutlineInputBorder(
              borderSide: fieldEdge,
              borderRadius: BorderRadius.circular(borderRadius ?? 12.0),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: fieldEdge,
              borderRadius: BorderRadius.circular(borderRadius ?? 12.0),
            ),
            enabledBorder: OutlineInputBorder(
              borderSide: fieldEdge,
              borderRadius: BorderRadius.circular(borderRadius ?? 12.0),
            ),
            errorBorder: OutlineInputBorder(
              borderSide: BorderSide(width: 1.5, color: colors.error),
              borderRadius: BorderRadius.circular(borderRadius ?? 12.0),
            ),
          ),
        ),
      ],
    );
  }
}
