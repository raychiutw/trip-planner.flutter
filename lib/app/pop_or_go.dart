import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'right_pane.dart';

extension PopOrGoTrip on BuildContext {
  /// 關閉整頁 modal:有上一頁就返回,深連結直接進來(沒有上一頁)就回該行程。
  ///
  /// 在右欄裡則退回上一層;已經是第一層就關閉右欄,時間軸不動。
  void popOrGoTrip(String tripId) {
    if (AppRightPane.contentOf(this) case final pane?) {
      final navigator = Navigator.of(this);
      navigator.canPop() ? navigator.pop() : pane.close();
      return;
    }
    if (canPop()) {
      pop();
    } else {
      go('/trips/${Uri.encodeComponent(tripId)}');
    }
  }
}
