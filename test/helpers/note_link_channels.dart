import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 攔截 url_launcher 的 `launch` 呼叫，回傳每次呼叫的參數。
List<Map<Object?, Object?>> mockUrlLauncher(WidgetTester tester) {
  final calls = <Map<Object?, Object?>>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    if (call.method == 'launch') {
      calls.add(call.arguments as Map<Object?, Object?>);
    }
    return true;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    ),
  );
  return calls;
}

/// 攔截剪貼簿寫入，回傳最後一次複製的文字。
String? Function() mockClipboard(WidgetTester tester) {
  String? copied;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return () => copied;
}

/// 長按 [text] 所在段落，叫出系統選取選單後全選並複製。
Future<void> selectAllAndCopy(WidgetTester tester, Finder text) async {
  await tester.longPress(text);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Select all'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Copy'));
  await tester.pumpAndSettle();
}
