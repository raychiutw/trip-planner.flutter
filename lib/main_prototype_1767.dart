/// PROTOTYPE（#1767，丟棄式）進入點：「存取權杖」與「已連結的應用」版面變體。
///
/// 不登入、不接 API，只用記憶體假資料。
///
/// ```bash
/// flutter run -t lib/main_prototype_1767.dart                       # 模擬器／實機
/// flutter run -t lib/main_prototype_1767.dart \
///   --dart-define=PROTO_PAGE=apps --dart-define=PROTO_VARIANT=B     # 指定起始頁與變體
/// ```
///
/// 截圖（不開模擬器）：
///   flutter test test/prototype_1767/prototype_1767_screenshots_test.dart --dart-define=PROTO_SHOTS=true
///
/// 底部浮動列（或鍵盤 ←／→）切換變體，右側按鈕切換「存取權杖」／「已連結的應用」。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'features/account/prototype_1767/prototype_1767_app.dart';
import 'theme/tokens.dart';

const _definePage = String.fromEnvironment(
  'PROTO_PAGE',
  defaultValue: 'tokens',
);
const _defineVariant = String.fromEnvironment(
  'PROTO_VARIANT',
  defaultValue: 'A',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();
  final query = Uri.base.queryParameters;
  final page = (query['page'] ?? _definePage) == 'apps'
      ? ProtoPage.apps
      : ProtoPage.tokens;
  final variant = query['variant'] ?? _defineVariant;
  runApp(
    LiquidGlassWidgets.wrap(
      theme: GlassThemeData(
        light: GlassThemeVariant.light.copyWith(
          glowColors: const GlassGlowColors(primary: TpSystemColorsLight.tint),
        ),
        dark: GlassThemeVariant.dark.copyWith(
          glowColors: const GlassGlowColors(primary: TpSystemColorsDark.tint),
        ),
      ),
      adaptiveQuality: true,
      child: ProviderScope(
        child: Prototype1767App(initialPage: page, initialVariant: variant),
      ),
    ),
  );
}
