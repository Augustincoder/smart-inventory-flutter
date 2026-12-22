import 'package:flutter/services.dart';

/// Restricts numeric input to non-negative decimals with up to [decimalRange] fractional digits.
class DecimalTextInputFormatter extends TextInputFormatter {
  DecimalTextInputFormatter({this.decimalRange = 2})
    : assert(decimalRange >= 0),
      _pattern = decimalRange == 0
          ? RegExp(r'^\d*$')
          : RegExp('^\\d*[.,]?\\d{0,$decimalRange}\$');

  final int decimalRange;
  final RegExp _pattern;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty || _pattern.hasMatch(text)) {
      return newValue;
    }
    return oldValue;
  }
}
