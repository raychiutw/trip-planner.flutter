/// 離開行程畫面時沒有存成的就地編輯：留住輸入，回到那趟行程時交還編輯器。
library;

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import '../../app/app_feedback.dart' show appErrorVisible;
import 'inline_draft.dart';
import 'widgets/entry_field_merge.dart' show EntryFields;

enum InlineEditField { time, note }

/// 備註另外記住屬於哪個地點。
typedef UnsavedInlineEditKey = ({
  String tripId,
  int entryId,
  InlineEditField field,
  int? poiId,
});

class UnsavedInlineEdit {
  const UnsavedInlineEdit({required this.draft, this.placeName, this.error});

  final InlineDraft draft;

  /// 輸入時的地點名稱。
  final String? placeName;
  final String? error;
}

/// 顯示一則提示，回傳收掉它的函式。
typedef ShowNotice = void Function() Function();

/// 只放記憶體；換帳號或登出就清空。
class UnsavedInlineEdits
    extends Notifier<Map<UnsavedInlineEditKey, UnsavedInlineEdit>> {
  final _saved = <UnsavedInlineEditKey, SavedDraft>{};

  /// 各欄最近一次和雲端相同的輸入先後；更早沒存成的輸入不必再存。
  final _settled = <UnsavedInlineEditKey, Map<String, int>>{};

  /// 使用者還沒關閉或回去處理的提示，最近顯示的在最後；被別則取代的也在。
  final _notices = <Object, ({ShowNotice show, void Function() dismiss})>{};

  /// 使用者正回去處理其中一則；處理完或又離開之前不提醒別則。
  bool _isReturning = false;

  String? get owner => ref.read(authStateProvider).value?.id;

  @override
  Map<UnsavedInlineEditKey, UnsavedInlineEdit> build() {
    ref.listen(
      authStateProvider.select((state) => state.value?.id),
      weak: true,
      (_, _) {
        _saved.clear();
        _settled.clear();
        final shown = _notices.values.toList();
        _notices.clear();
        _isReturning = false;
        for (final notice in shown) {
          notice.dismiss();
        }
        state = const {};
      },
    );
    appErrorVisible.addListener(_onBannerChanged);
    ref.onDispose(() => appErrorVisible.removeListener(_onBannerChanged));
    return const {};
  }

  /// 從第 [version] 版的 [cloud] 開始編輯；自己存好過更新的內容時以那份為準。
  InlineDraft start(UnsavedInlineEditKey key, EntryFields cloud, int? version) {
    final saved = _saved[key];
    final draft = InlineDraft(
      cloud: cloud,
      version: version,
      savedSerial: saved?.serial ?? 0,
    );
    return saved != null && (saved.version ?? 0) > (version ?? 0)
        ? draft.onto(saved.cloud, saved.version)
        : draft;
  }

  /// 記下 [draft] 裡和雲端相同的輸入；留著的更早輸入要另外 [refresh]。
  void settle(UnsavedInlineEditKey key, InlineDraft draft) {
    for (final MapEntry(key: field, value: turn) in draft.settled.entries) {
      (_settled[key] ??= {}).update(
        field,
        (before) => max(before, turn),
        ifAbsent: () => turn,
      );
    }
  }

  /// 算進這段期間自己存好，以及已經和雲端相同的內容。
  InlineDraft update(UnsavedInlineEditKey key, InlineDraft draft) {
    final saved = _saved[key];
    final own = saved == null ? draft : draft.afterSaved(saved);
    final turns = _settled[key];
    return turns == null ? own : own.withoutBefore(turns);
  }

  /// [sent] 存成第 [version] 版；留著的較早輸入不必再存。
  void saved(UnsavedInlineEditKey key, InlineDraft sent, int? version) {
    if (!ref.mounted) return;
    _saved[key] = sent.savedAs(version, _saved[key]);
    refresh(key);
  }

  /// 留著的輸入裡，不必再存的不留。
  void refresh(UnsavedInlineEditKey key) {
    if (!ref.mounted) return;
    final kept = state[key];
    if (kept == null) return;
    final left = update(key, kept.draft).unsavedOnly();
    if (!left.isDirty) {
      remove(key);
      return remindNext();
    }
    state = {
      ...state,
      key: UnsavedInlineEdit(
        draft: left,
        placeName: kept.placeName,
        error: kept.error,
      ),
    };
  }

  /// [draft] 裡還需要留住的輸入；已經存好或有較晚輸入的不算。
  InlineDraft unsaved(UnsavedInlineEditKey key, InlineDraft draft) =>
      update(key, draft).unsavedOnly();

  /// 編輯者已經登出或換人時不留，回 false。每欄留較晚輸入的。
  bool keep(
    UnsavedInlineEditKey key,
    UnsavedInlineEdit edit, {
    required String? owner,
  }) {
    if (!ownedBy(owner)) return false;
    final kept = state[key];
    final left = unsaved(key, edit.draft);
    state = {
      ...state,
      key: UnsavedInlineEdit(
        draft: kept == null ? left : left.mergedWith(kept.draft),
        placeName: edit.placeName,
        error: edit.error,
      ),
    };
    return true;
  }

  bool ownedBy(String? owner) =>
      ref.mounted && (owner == null || owner == this.owner);

  void remove(UnsavedInlineEditKey key) {
    if (!ref.mounted || !state.containsKey(key)) return;
    _notices.remove(key)?.dismiss();
    state = {...state}..remove(key);
  }

  /// 任何錯誤橫幅收掉後，接著提醒被它取代的提示。
  void _onBannerChanged() {
    if (!appErrorVisible.value && !_isReturning) remindNext();
  }

  /// 提示 [key] 沒有存到；被別則取代時記著，橫幅收掉後再顯示，直到 [acknowledge]。
  void notify(Object key, ShowNotice show) {
    if (!ref.mounted) return;
    _isReturning = false;
    _notices.remove(key);
    _notices[key] = (show: show, dismiss: show());
  }

  /// 使用者看過 [key] 的提示了，不必再提醒。
  void acknowledge(Object key) => _notices.remove(key);

  /// 使用者要回去處理 [key]。
  void returnTo(UnsavedInlineEditKey key) {
    acknowledge(key);
    _isReturning = true;
  }

  /// 還有被取代的提示時，再顯示最近的一則；別的橫幅還在時等它收掉。
  void remindNext() {
    _isReturning = false;
    if (!ref.mounted || _notices.isEmpty || appErrorVisible.value) return;
    final MapEntry(:key, :value) = _notices.entries.last;
    notify(key, value.show);
  }
}

final unsavedInlineEditsProvider =
    NotifierProvider<
      UnsavedInlineEdits,
      Map<UnsavedInlineEditKey, UnsavedInlineEdit>
    >(UnsavedInlineEdits.new);
