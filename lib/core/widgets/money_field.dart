import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../utils/money_input_formatter.dart';

/// Money input with automatic `120 000` grouping and a one-tap `+000` helper.
///
/// The `+000` action lets shopkeepers type `30` then tap once instead of
/// typing three zeros, which is the common way prices are spoken in Uzbekistan.
///
/// Visual styling (fill, border, radius, label style) comes from the global
/// `InputDecorationTheme`, so this field always matches regular `TextFormField`s
/// on the same screen. Pass [decoration] when a screen needs extra decoration
/// options (custom suffix, prefix text, padding) that are not exposed here.
class MoneyField extends StatelessWidget {
  const MoneyField({
    required this.controller,
    this.decoration,
    this.labelText,
    this.hintText,
    this.helperText,
    this.errorText,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.autofocus = false,
    this.enabled = true,
    this.isDense = false,
    this.style,
    this.textInputAction,
    this.focusNode,
    this.prefixIcon,
    this.suffixText,
    this.showMingButton = true,
    this.textAlign = TextAlign.start,
    this.maxLines = 1,
    this.keyboardType,
    this.decimalRange = 2,
    super.key,
  });

  final TextEditingController controller;

  /// Base decoration. Explicit arguments below override only the matching
  /// properties, so custom borders/prefix/suffix from callers are preserved.
  final InputDecoration? decoration;
  final String? labelText;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final bool autofocus;
  final bool enabled;
  final bool isDense;
  final TextStyle? style;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;
  final Widget? prefixIcon;
  final String? suffixText;
  final bool showMingButton;
  final TextAlign textAlign;
  final int maxLines;
  final TextInputType? keyboardType;
  final int decimalRange;

  void _appendThousands() {
    final next = MoneyInputFormatter.appendZeros(controller.text);
    if (next.isEmpty) return;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    onChanged?.call(next);
  }

  Widget _buildMingButton() {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Semantics(
        label: "Ming qo'shish (+000)",
        button: true,
        child: TextButton(
          onPressed: _appendThousands,
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.compact,
            foregroundColor: AppColors.emerald,
            textStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: const Text('+000'),
        ),
      ),
    );
  }

  Widget? _buildSuffixIcon(Widget? customSuffixIcon) {
    final mingButton = showMingButton && enabled ? _buildMingButton() : null;
    if (customSuffixIcon != null && mingButton != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [customSuffixIcon, mingButton],
      );
    }
    return customSuffixIcon ?? mingButton;
  }

  @override
  Widget build(BuildContext context) {
    final base = decoration ?? const InputDecoration();
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      enabled: enabled,
      focusNode: focusNode,
      style: AppTypography.tabular(style),
      textAlign: textAlign,
      maxLines: maxLines,
      textInputAction: textInputAction,
      keyboardType:
          keyboardType ?? const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [MoneyInputFormatter(decimalRange: decimalRange)],
      validator: validator,
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      onTap: onTap,
      decoration: base.copyWith(
        labelText: labelText ?? base.labelText,
        hintText: hintText ?? base.hintText,
        helperText: helperText ?? base.helperText,
        errorText: errorText ?? base.errorText,
        isDense: isDense || (base.isDense ?? false),
        prefixIcon: prefixIcon ?? base.prefixIcon,
        suffixText: suffixText ?? base.suffixText,
        suffixIcon: _buildSuffixIcon(base.suffixIcon),
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      ),
    );
  }
}
