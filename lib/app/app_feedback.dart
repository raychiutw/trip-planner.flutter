import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

final _bannerVisible = ValueNotifier<bool>(false);
var _bannerSerial = 0;

/// 錯誤橫幅顯示期間，移除內容區的頂部 safe area。
///
/// 橫幅貼在外層 Scaffold 最上緣、已經讓出狀態列，內層頁面的 app bar 若仍讀到
/// 完整的 `padding.top`，橫幅與標題之間就會多出一段狀態列高度的空白。
class AppErrorBannerInset extends StatelessWidget {
  const AppErrorBannerInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: _bannerVisible,
    builder: (context, visible, child) => MediaQuery.removePadding(
      context: context,
      removeTop: visible,
      child: child!,
    ),
    child: child,
  );
}

/// 目前有沒有錯誤橫幅；被別則取代時不變，最後一則收掉才變成 false。
ValueListenable<bool> get appErrorVisible => _bannerVisible;

/// 換頁時不跟著 Hero 飛的橫幅：橫幅展開到一半就換頁，飛行途中的高度會放不下內容。
class _AppErrorBanner extends MaterialBanner {
  const _AppErrorBanner({
    super.key,
    required super.content,
    required super.actions,
    super.leading,
    super.backgroundColor,
    super.animation,
  });

  @override
  MaterialBanner withAnimation(
    Animation<double> newAnimation, {
    Key? fallbackKey,
  }) => _AppErrorBanner(
    key: key ?? fallbackKey,
    content: content,
    actions: actions,
    leading: leading,
    backgroundColor: backgroundColor,
    animation: newAnimation,
  );

  @override
  State<MaterialBanner> createState() => _AppErrorBannerState();
}

class _AppErrorBannerState extends State<MaterialBanner> {
  @override
  Widget build(BuildContext context) => HeroMode(
    enabled: false,
    child: MaterialBanner(
      content: widget.content,
      actions: widget.actions,
      leading: widget.leading,
      backgroundColor: widget.backgroundColor,
      animation: widget.animation,
    ),
  );
}

/// 顯示會持續留在畫面上的錯誤訊息，直到使用者關閉或重試。
///
/// 回傳的函式收掉這一則；已被別則取代時不動作。[onClose] 在使用者按「關閉」時呼叫。
VoidCallback showAppError(
  BuildContext context,
  String message, {
  VoidCallback? onRetry,
  bool allowDismiss = true,
  String retryLabel = '重試',
  VoidCallback? onClose,
}) {
  assert(
    allowDismiss || onRetry != null,
    'A non-dismissible error must provide a retry action.',
  );
  final messenger = ScaffoldMessenger.of(context);

  void dismiss() => messenger.hideCurrentMaterialBanner();

  messenger.hideCurrentMaterialBanner();
  _bannerVisible.value = true;
  final shown = ++_bannerSerial;
  final controller = messenger.showMaterialBanner(
    _AppErrorBanner(
      key: const ValueKey('app-error-banner'),
      leading: Icon(
        CupertinoIcons.exclamationmark_circle,
        color: Theme.of(context).colorScheme.onErrorContainer,
      ),
      backgroundColor: Theme.of(context).colorScheme.errorContainer,
      content: Semantics(
        liveRegion: true,
        child: Text(
          message,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onErrorContainer,
          ),
        ),
      ),
      actions: [
        if (onRetry != null)
          TextButton(
            onPressed: () {
              dismiss();
              onRetry();
            },
            child: Text(retryLabel),
          ),
        if (allowDismiss)
          TextButton(
            onPressed: () {
              dismiss();
              onClose?.call();
            },
            child: const Text('關閉'),
          ),
      ],
    ),
  );
  // 被新橫幅取代時，舊橫幅的 closed 不能把新橫幅的狀態關掉。
  unawaited(
    controller.closed.then((_) {
      if (shown == _bannerSerial) _bannerVisible.value = false;
    }),
  );
  return () {
    if (messenger.mounted && _bannerVisible.value && shown == _bannerSerial) {
      dismiss();
    }
  };
}
