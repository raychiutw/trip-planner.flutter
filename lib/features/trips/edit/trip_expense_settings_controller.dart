/// 編輯行程的幣別段：讀分帳設定、每次修改帶 expectedVersion 立即寫入；
/// 沒設定過（version 0）的舊行程先在本機調整建議，按「確認幣別」才寫入。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../models/expense_settings.dart';
import '../../expense/expense_providers.dart';
import '../trip_currencies.dart';

class TripExpenseSettingsState {
  const TripExpenseSettingsState({
    this.settings,
    this.loadFailed = false,
    this.pending,
    this.localDraft,
    this.saving = false,
    this.error,
  });

  final ExpenseSettings? settings;
  final bool loadFailed;

  /// 送出中的選擇，先顯示在畫面上；失敗時回復。
  final CurrencyDraft? pending;

  /// 還沒確認的舊行程，使用者在本機調整過的選擇。
  final CurrencyDraft? localDraft;
  final bool saving;
  final String? error;

  bool get unconfirmed => settings != null && !settings!.confirmed;

  /// 畫面上的幣別：送出中的選擇 → 未確認時的本機選擇或建議 → 已存的設定。
  CurrencyDraft? draft(List<String> suggestion) {
    final s = settings;
    if (s == null) return null;
    if (pending != null) return pending;
    if (!s.confirmed) {
      return localDraft ??
          CurrencyDraft(
            homeCurrency: s.homeCurrency,
            travelCurrencies: suggestion,
          );
    }
    return s.draft;
  }
}

class TripExpenseSettingsController extends Notifier<TripExpenseSettingsState> {
  TripExpenseSettingsController(this.tripId);

  final String tripId;
  bool _disposed = false;

  @override
  TripExpenseSettingsState build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return const TripExpenseSettingsState();
  }

  Future<void> _load() async {
    try {
      final settings = await ref
          .read(expenseRepositoryProvider)
          .fetchSettings(tripId);
      if (_disposed) return;
      state = TripExpenseSettingsState(
        settings: settings,
        localDraft: state.localDraft,
        error: state.error,
      );
    } on Exception {
      if (_disposed) return;
      state = TripExpenseSettingsState(
        settings: state.settings,
        loadFailed: state.settings == null,
        error: state.error,
      );
    }
  }

  void retryLoad() {
    if (!state.loadFailed) return;
    state = const TripExpenseSettingsState();
    unawaited(_load());
  }

  /// 已確認的設定立即寫入；未確認的只更新本機選擇。
  Future<void> save(CurrencyDraft next, List<CurrencyOption> currencies) async {
    if (state.unconfirmed) {
      state = TripExpenseSettingsState(
        settings: state.settings,
        localDraft: next,
      );
      return;
    }
    await _persist(next, currencies);
  }

  /// 「確認幣別」：把目前顯示的建議或本機選擇寫入。
  Future<void> confirm(
    List<String> suggestion,
    List<CurrencyOption> currencies,
  ) async {
    final draft = state.draft(suggestion);
    if (draft != null) await _persist(draft, currencies);
  }

  Future<void> _persist(
    CurrencyDraft next,
    List<CurrencyOption> currencies,
  ) async {
    final saved = state.settings;
    if (saved == null || state.saving) return;
    String label(String code) => currencyLabel(code, currencies);
    switch (buildSettingsPatch(saved, next)) {
      case SettingsPatchBlocked(:final settlementCurrency):
        state = TripExpenseSettingsState(
          settings: saved,
          localDraft: state.localDraft,
          error: settlementBlockedMessage(label(settlementCurrency)),
        );
      case SettingsPatchReady(:final body):
        state = TripExpenseSettingsState(
          settings: saved,
          localDraft: state.localDraft,
          pending: next,
          saving: true,
        );
        try {
          final updated = await ref
              .read(expenseRepositoryProvider)
              .updateSettings(tripId, body);
          if (_disposed) return;
          state = TripExpenseSettingsState(settings: updated);
          ref.invalidate(expenseLedgerProvider(tripId));
        } on Exception catch (error) {
          if (_disposed) return;
          state = TripExpenseSettingsState(
            settings: saved,
            localDraft: state.localDraft,
            error: settingsSaveErrorMessage(error, label),
          );
          if (error is ApiError && error.code == 'STALE_ENTRY') {
            await _load();
          }
        }
    }
  }
}

final tripExpenseSettingsControllerProvider = NotifierProvider.autoDispose
    .family<TripExpenseSettingsController, TripExpenseSettingsState, String>(
      TripExpenseSettingsController.new,
    );
