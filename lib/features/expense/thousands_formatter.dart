/// 金額輸入的千分位格式化：輸入中即時加逗號，游標留在使用者剛輸入的字後面。
library;

import 'package:flutter/services.dart';

/// 只留數字與第一個小數點，整數部分每三位加逗號（2400 → 2,400；1234. → 1,234.）。
class ThousandsSeparatorFormatter extends TextInputFormatter {
  const ThousandsSeparatorFormatter();

  /// 去掉逗號等非金額字元，給送出與草稿使用。
  static String stripped(String text) => _clean(text);

  static String _clean(String text) {
    final out = StringBuffer();
    var dot = false;
    for (final unit in text.split('')) {
      if (_isDigit(unit)) {
        out.write(unit);
      } else if (unit == '.' && !dot) {
        dot = true;
        out.write(unit);
      }
    }
    return out.toString();
  }

  static bool _isDigit(String c) =>
      c.compareTo('0') >= 0 && c.compareTo('9') <= 0;

  /// 格式化一個已清乾淨的字串。
  static String format(String clean) {
    final dot = clean.indexOf('.');
    final integer = dot < 0 ? clean : clean.substring(0, dot);
    final fraction = dot < 0 ? '' : clean.substring(dot);
    final grouped = StringBuffer();
    for (var i = 0; i < integer.length; i++) {
      if (i > 0 && (integer.length - i) % 3 == 0) grouped.write(',');
      grouped.write(integer[i]);
    }
    return '$grouped$fraction';
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    final formatted = format(_clean(raw));
    int mapOffset(int offset) {
      if (offset < 0) return offset;
      final end = offset.clamp(0, raw.length);
      final kept = _clean(raw.substring(0, end));
      // 第一個小數點之後再出現的點會被丟掉；前段的 clean 與整串的 clean 前綴一致。
      final keptCount = kept.length;
      if (keptCount == 0) return 0;
      var seen = 0;
      for (var i = 0; i < formatted.length; i++) {
        if (formatted[i] != ',') seen++;
        if (seen == keptCount) return i + 1;
      }
      return formatted.length;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection(
        baseOffset: mapOffset(newValue.selection.baseOffset),
        extentOffset: mapOffset(newValue.selection.extentOffset),
        affinity: newValue.selection.affinity,
      ),
    );
  }
}
