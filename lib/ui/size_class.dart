import 'package:flutter/widgets.dart';

/// 全 App 判定 regular size class(iPad、大螢幕)的**唯一**規則。
///
/// 門檻沿用 `showAppContentSheet` 原本就在用的那一組,不另訂新的寬度;需要依
/// size class 分流的地方一律呼叫這裡,不要各自量 `MediaQuery`。
bool appIsRegularSizeClass(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width >= 720 && size.height >= 700;
}
