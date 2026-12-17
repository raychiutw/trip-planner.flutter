import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android 不再宣告語音輸入的麥克風權限與辨識服務', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    expect(manifest, isNot(contains('android.permission.RECORD_AUDIO')));
    expect(manifest, isNot(contains('android.speech.RecognitionService')));
  });

  test('iOS 不再要求麥克風與語音辨識權限', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();

    expect(plist, isNot(contains('NSMicrophoneUsageDescription')));
    expect(plist, isNot(contains('NSSpeechRecognitionUsageDescription')));
  });

  test('不再依賴 speech_to_text', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();

    expect(pubspec, isNot(contains('speech_to_text')));
  });
}
