import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/trips/trip_download.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  const paths = MethodChannel('plugins.flutter.io/path_provider');

  test('匯出 JSON 以系統分享面板送出檔案，帶檔名與 iPad 需要的錨點；關閉面板算取消', () async {
    final temp = Directory.systemTemp.createTempSync('trip-export');
    addTearDown(() => temp.deleteSync(recursive: true));
    MethodCall? sent;
    var result = 'com.apple.DocumentManager.SaveToFiles';
    messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    messenger.setMockMethodCallHandler(share, (call) async {
      sent = call;
      return result;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(share, null);
    });

    Future<bool> save() => const ShareTripExportFileWriter().save(
      suggestedName: '沖繩.json',
      content: '{"name":"沖繩"}',
      origin: const Rect.fromLTWH(100, 200, 1, 1),
    );

    expect(await save(), isTrue);
    final arguments = sent!.arguments as Map;
    final path = (arguments['paths'] as List).single as String;
    expect(path, endsWith('沖繩.json'));
    expect(jsonDecode(File(path).readAsStringSync()), {'name': '沖繩'});
    expect(arguments['mimeTypes'], ['application/json']);
    expect(arguments['originX'], 100);
    expect(arguments['originWidth'], 1);

    result = '';
    expect(await save(), isFalse);
  });
}
