/// 別處（Bot／MCP、網頁、其他成員）改的資料要讓 App 看得到。
///
/// 伺服器資料的 provider 都不會自動釋放，只有 App 自己寫入後才 invalidate，
/// 所以別處改的資料要等 App 重開才看得到。這裡在 App 回到前景時讓它們全部重新讀取；
/// 讀取走 `ApiClient.getStream`（先給快取、再換成伺服器版本並套上尚未送出的離線操作），
/// 畫面不會閃成載入中，離線時也只是保留快取。
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/expense/expense_providers.dart';
import '../features/favorites/favorites_providers.dart';
import '../features/trip_detail/trip_providers.dart';
import '../features/trips/trips_list_screen.dart';

/// 讓所有伺服器資料重新讀取；沒有人在看的會等下次被讀到時才抓。
void refreshServerData(WidgetRef ref) {
  ref
    ..invalidate(myTripsProvider)
    ..invalidate(tripDetailProvider)
    ..invalidate(tripDaysProvider)
    ..invalidate(tripNotesProvider)
    ..invalidate(tripSegmentsProvider)
    ..invalidate(entryDetailProvider)
    ..invalidate(expenseLedgerProvider)
    ..invalidate(favoritesProvider);
}

/// App 回到前景時呼叫 [refreshServerData]。
class RefreshServerDataOnResume extends ConsumerStatefulWidget {
  const RefreshServerDataOnResume({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RefreshServerDataOnResume> createState() =>
      _RefreshServerDataOnResumeState();
}

class _RefreshServerDataOnResumeState
    extends ConsumerState<RefreshServerDataOnResume> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => refreshServerData(ref));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
