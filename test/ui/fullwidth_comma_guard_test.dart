import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('畫面上的中文字串使用全形逗號', () {
    final halfWidth = RegExp(
      r'''[\u4E00-\u9FFF」』）],[^\s'"]|[^\s'"],[\u4E00-\u9FFF「『（]''',
    );
    final found = <String>[];
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'))) {
      for (final (index, line) in file.readAsLinesSync().indexed) {
        final code = line.replaceFirst(RegExp(r'(^|\s)//.*$'), '');
        if (halfWidth.hasMatch(code)) {
          found.add('${file.path}:${index + 1}: ${line.trim()}');
        }
      }
    }
    expect(found, isEmpty);
  });
}
