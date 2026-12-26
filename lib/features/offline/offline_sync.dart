/// 離線同步:重連 / app-resume / 手動觸發 flush 佇列,暴露待同步筆數與衝突清單。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/cache/cache_store.dart';
import '../../api/providers.dart';
import '../expense/expense_providers.dart';
import '../favorites/favorites_providers.dart';
import '../trip_detail/entry_mutations.dart';
import '../../app/my_trips.dart';

/// 待同步(離線佇列)筆數;隨佇列變動(入隊/同步/清空)反應式更新,供 banner badge。
final offlinePendingCountProvider = StreamProvider<int>((ref) async* {
  final store = ref.watch(cacheStoreProvider);
  yield (await store.readQueue()).length;
  await for (final _ in store.changes) {
    yield (await store.readQueue()).length;
  }
});

/// 待解決衝突(持久化 conflict store);store 變動反應式刷新。
/// 真相源是 conflict store(flushQueue / resolveConflict 寫入),非記憶體。
final syncConflictRecordsProvider = StreamProvider<List<ConflictRecord>>((
  ref,
) async* {
  final store = ref.watch(cacheStoreProvider);
  yield await store.readConflicts();
  await for (final _ in store.changes) {
    yield await store.readConflicts();
  }
});

/// 裝置目前是否有連線型態（只是「可能能上網」的訊號，不是可達性保證）。
/// 由 [OfflineSyncController.handleNetworkAvailability] 寫入，來源是 app 層
/// 的 connectivity 串流；尚未收到任何事件時預設為線上，避免誤報離線。
final deviceOnlineProvider = NotifierProvider<DeviceOnlineNotifier, bool>(
  DeviceOnlineNotifier.new,
);

class DeviceOnlineNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool isOnline) => state = isOnline;
}

/// 同步控制器:sync() 觸發 flush、更新衝突/筆數、invalidate 讀取以套 server 真相。
final offlineSyncControllerProvider =
    NotifierProvider<OfflineSyncController, AsyncValue<void>>(
      OfflineSyncController.new,
    );

class OfflineSyncController extends Notifier<AsyncValue<void>> {
  bool? _wasOnline;
  bool _rerunAfterCurrentSync = false;

  @override
  AsyncValue<void> build() {
    final subscription = ref
        .watch(apiClientProvider)
        .queueFlushRequests
        .listen((_) => unawaited(sync()));
    ref.onDispose(() => unawaited(subscription.cancel()));
    return const AsyncData(null);
  }

  /// 平台連線型態從離線恢復時立即重試同步。首次線上事件不重複冷啟動同步。
  /// [isOnline] 只是重試訊號，不是可上網保證；真正錯誤仍由 [sync] 處理。
  void handleNetworkAvailability(bool isOnline) {
    final reconnected = _wasOnline == false && isOnline;
    _wasOnline = isOnline;
    ref.read(deviceOnlineProvider.notifier).set(isOnline);
    if (reconnected) unawaited(sync());
  }

  /// 重播離線佇列;成功有同步則 invalidate 受影響讀取(讓 server 真相上畫面)。
  /// 登入身分還沒確認時先等：確認後才知道佇列是不是這個帳號的。
  Future<void> sync() async {
    if (state.isLoading) {
      _rerunAfterCurrentSync = true;
      return;
    }
    state = const AsyncLoading();
    try {
      if (ref.exists(authStateProvider) &&
          ref.read(authStateProvider).isLoading) {
        await ref.read(authStateProvider.future);
        if (!ref.mounted) return;
      }
      final result = await ref.read(apiClientProvider).flushQueue();
      if (!ref.mounted) return;
      // 衝突已由 flushQueue 寫進 conflict store,syncConflictRecordsProvider
      // 透過 store.changes 反應式刷新,這裡不需手動 set。
      // offlinePendingCountProvider 由 cacheStore.changes 反應式更新,flush 的
      // removeMutation 會自動讓 badge 歸零,不需在此手動 invalidate。
      if (result.synced > 0 || result.conflicts.isNotEmpty) {
        // _send 已 evict 受影響快取;這裡讓讀取 providers 重跑取 server 真相
        //(臨時 id 的樂觀資料換成真實資料)。保守起見 invalidate 行程相關家族 + 清單
        //(family 不帶參數 = 全實例);精準 per-tripId 失效列為後續優化。
        invalidateTripFamilies(ref);
        ref.invalidate(expenseLedgerProvider);
        ref.invalidate(myTripsProvider);
        ref.invalidate(favoritesProvider);
      }
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      if (ref.mounted) state = AsyncError(error, stackTrace);
    } finally {
      if (ref.mounted && _rerunAfterCurrentSync) {
        _rerunAfterCurrentSync = false;
        unawaited(sync());
      }
    }
  }
}
