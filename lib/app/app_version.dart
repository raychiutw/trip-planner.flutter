import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app_environment.dart';

class AppVersion {
  const AppVersion({
    required this.version,
    required this.buildNumber,
    this.environment = AppEnvironment.current,
  });

  final String version;
  final String buildNumber;
  final AppEnvironment environment;

  String get label {
    final name = environment.isBeta ? '$version beta' : version;
    return buildNumber.isEmpty ? '版本 $name' : '版本 $name（$buildNumber）';
  }
}

final appVersionProvider = FutureProvider<AppVersion>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return AppVersion(version: info.version, buildNumber: info.buildNumber);
});
