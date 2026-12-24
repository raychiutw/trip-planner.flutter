import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('feature screens use shared app bar and root scaffold primitives', () {
    const standaloneLandingPages = {'lib/features/auth/welcome_screen.dart'};
    final offenders = <String>[];
    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalizedPath = entity.path.replaceAll('\\', '/');
      if (standaloneLandingPages.contains(normalizedPath)) continue;
      final source = entity.readAsStringSync();
      if (RegExp(
        r'\b(?:AppBar|SliverAppBar|GlassAppBar)\s*\(',
      ).hasMatch(source)) {
        offenders.add(entity.path);
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'Root/detail title geometry must come from TpRootScaffold or TpAppBar.',
    );
  });

  test('標題列、搜尋欄與對話框只從共用元件建立', () {
    const owners = {
      'AppBar': <String>{},
      'SliverAppBar': {'lib/features/auth/welcome_screen.dart'},
      'GlassAppBar': {'lib/ui/tp_app_bar.dart'},
      'CupertinoNavigationBar': <String>{},
      'CupertinoSliverNavigationBar': <String>{},
      'CupertinoSearchTextField': {'lib/app/adaptive.dart'},
      'SearchBar': <String>{},
      'SearchAnchor': <String>{},
      'AlertDialog': <String>{},
      'SimpleDialog': <String>{},
      'CupertinoAlertDialog': <String>{},
      'CupertinoActionSheet': <String>{},
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final source = entity.readAsStringSync();
      for (final MapEntry(key: name, value: allowed) in owners.entries) {
        if (allowed.contains(path)) continue;
        if (RegExp('\\b$name(?:\\.\\w+)?\\(').hasMatch(source)) {
          offenders.add('$path: $name');
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('legacy root scaffold and feature-owned map app bar cannot return', () {
    expect(File('lib/ui/tp_root_scroll_scaffold.dart').existsSync(), isFalse);

    final offenders = <String>[];
    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      if (source.contains('TpRootScrollScaffold') ||
          source.contains('_MapRootAppBar')) {
        offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('features use only semantic app sheet wrappers', () {
    const forbidden = [
      'showModalBottomSheet',
      'showCupertinoModalPopup',
      'showGeneralDialog',
      'showAppLargeSheet',
      'showAppLargeScreenSheet',
    ];
    final violations = <String>[];

    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final token in forbidden) {
        if (source.contains(token)) violations.add('${entity.path}: $token');
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('shared boundaries own platform presentation and map SDK imports', () {
    final violations = <String>[];
    final mapSdkOwners = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      if (entity.path != 'lib/app/adaptive.dart' &&
          (source.contains('showModalBottomSheet(') ||
              source.contains('showCupertinoModalPopup(') ||
              source.contains('showGeneralDialog('))) {
        violations.add('${entity.path}: platform sheet API');
      }
      if (source.contains(
        "package:google_navigation_flutter/google_navigation_flutter.dart",
      )) {
        mapSdkOwners.add(entity.path.replaceAll('\\', '/'));
      }
    }

    final pubspec = File('pubspec.yaml').readAsStringSync();
    if (!pubspec.contains('google_navigation_flutter:')) {
      violations.add('pubspec.yaml: missing google_navigation_flutter');
    }
    if (pubspec.contains('google_maps_flutter:')) {
      violations.add('pubspec.yaml: legacy google_maps_flutter');
    }
    expect(mapSdkOwners, ['lib/features/map/map_canvas_mobile.dart']);

    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('compact navigation glass has one settings source', () {
    // 導覽角色由共用 module 成套提供材質、前景與無障礙降級；
    // 呼叫端只保留內容及操作。公開 widget／畫面測試另驗實際呈現。
    for (final path in [
      'lib/ui/tp_app_bar.dart',
      'lib/ui/tp_root_scaffold.dart',
      'lib/features/shell/apple_root_tab_bar.dart',
      'lib/ui/tp_horizontal_selector.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('tpNavigationGlassSettings(')));
      expect(source, isNot(contains('tpBarForeground(')));
      expect(source, isNot(contains('tpGlassQuality(')));
      expect(source, isNot(contains('LiquidGlassSettings(')));
    }
  });

  test('root and routed headers share title and action geometry owners', () {
    final appBar = File('lib/ui/tp_app_bar.dart').readAsStringSync();
    final rootHeader = File('lib/ui/tp_root_scaffold.dart').readAsStringSync();
    final glass = File('lib/ui/tp_glass_surface.dart').readAsStringSync();

    expect(glass, contains('class TpHeaderTitle'));
    expect(appBar, contains('TpHeaderTitle('));
    expect(appBar, contains('class TpHeaderActionRow'));
    expect(rootHeader, contains('TpHeaderTitle('));
    expect(rootHeader, contains('TpHeaderActionRow('));
  });

  test('removed compatibility symbols cannot return', () {
    const removed = [
      'TpRootScrollScaffold',
      '_MapRootAppBar',
      'TpMenuAction',
      'AppSheetAction',
      'GoogleTripMapController',
      'kTripMapDarkStyle',
      'showAppLargeSheet',
      'showAppLargeScreenSheet',
      'showAppFormSheet',
      'showAppScreenSheet',
      'AppSheetFormController',
      'TpToolbarDoneButton',
      'tpToolbarPrimaryButton',
      'showAppTimePicker',
      'showAppDatePicker',
    ];
    final violations = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final symbol in removed) {
        if (source.contains(symbol)) violations.add('${entity.path}: $symbol');
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('媒體背景由 TpMediaBackdropScope 宣告;features 不傳 bool、tab bar 不用魔術索引', () {
    final tabBar = File(
      'lib/features/shell/apple_root_tab_bar.dart',
    ).readAsStringSync();
    expect(
      RegExp(
        r'(?:selectedIndex|currentIndex|index)\s*[=!]=\s*\d',
      ).hasMatch(tabBar),
      isFalse,
      reason: '「是不是地圖分頁」不能用整數索引猜,要讀 TpMediaBackdropScope。',
    );
    final offenders = <String>[];
    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // 字面值、否定、比較都不行;只允許把讀到的 scope 值原樣往下傳。
      if (RegExp(
        r'platformViewBackdrop:\s*(?:true|false|!|[^,\n]*[=<>])',
      ).hasMatch(entity.readAsStringSync())) {
        offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty, reason: '媒體背景是 scope,不是 widget 之間手傳的 bool。');
  });

  test('ui 層只能依賴 app 的 accessibility_scope，既有例外不得增加', () {
    const allowed = {'lib/ui/tp_picker_field.dart: adaptive.dart'};
    final offenders = <String>{};
    for (final entity in Directory('lib/ui').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      for (final match in RegExp(
        r"import '\.\./app/([^']+)'",
      ).allMatches(entity.readAsStringSync())) {
        if (match[1] == 'accessibility_scope.dart') continue;
        offenders.add('${entity.path}: ${match[1]}');
      }
    }
    expect(offenders.difference(allowed), isEmpty);
  });

  test('features 不傳 transport 層的 cache bool', () {
    final offenders = <String>[];
    for (final entity in Directory('lib/features').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (RegExp(
        r'\b(?:fallbackToCache|writeCache)\b',
      ).hasMatch(entity.readAsStringSync())) {
        offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty);
  });
}
