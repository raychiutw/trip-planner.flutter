import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/app/app_environment.dart';
import 'package:tripline/app/app_version.dart';

void main() {
  // 一般 `flutter test` 沒帶 define,預設必須是 production;
  // CI 另以 `tool/app_environment.sh beta-defines` 的內容再跑一次(見 environment_defines_test.dart)。
  test(
    '沒有 --dart-define 時預設是 production',
    () {
      expect(AppEnvironment.current, AppEnvironment.production);
      expect(AppEnvironment.current.isBeta, isFalse);
    },
    skip: AppEnvironment.current.isBeta ? 'beta define 的那一輪不適用' : false,
  );

  test('解析 beta／production,認不得的值一律退回 production', () {
    expect(AppEnvironment.parse('beta'), AppEnvironment.beta);
    expect(AppEnvironment.parse('production'), AppEnvironment.production);
    expect(AppEnvironment.parse(''), AppEnvironment.production);
    expect(AppEnvironment.parse('stage'), AppEnvironment.production);
    expect(AppEnvironment.parse('BETA'), AppEnvironment.production);
  });

  test('設定頁版本文字:beta 帶 beta 字樣,正式不帶', () {
    const prod = AppVersion(
      version: '0.49.0',
      buildNumber: '1000012',
      environment: AppEnvironment.production,
    );
    const beta = AppVersion(
      version: '0.49.3',
      buildNumber: '1000012',
      environment: AppEnvironment.beta,
    );
    expect(prod.label, '版本 0.49.0（1000012）');
    expect(beta.label, '版本 0.49.3 beta（1000012）');
  });

  test('TRIPLINE_ENVIRONMENT 全 lib 只在一處讀取', () {
    final readers = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains("'TRIPLINE_ENVIRONMENT'"))
        .map((f) => f.path.replaceAll('\\', '/'))
        .toList();
    expect(readers, ['lib/app/app_environment.dart']);
  });
}
