/// 離開行程畫面時沒有存成的就地編輯：留住輸入，回到那趟行程時交還編輯器。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import 'widgets/entry_field_merge.dart';

enum InlineEditField { time, note }

typedef UnsavedInlineEditKey = ({
  String tripId,
  int entryId,
  InlineEditField field,
});

class UnsavedInlineEdit {
  const UnsavedInlineEdit({
    required this.base,
    required this.ours,
    required this.version,
    this.poiId,
    this.stale = false,
    this.error,
    this.order = 0,
    this.dismissNotice,
  });

  /// 同樣的輸入，改用 [dismiss] 收掉橫幅。
  UnsavedInlineEdit _dismissedBy(void Function() dismiss) => UnsavedInlineEdit(
    base: base,
    ours: ours,
    version: version,
    poiId: poiId,
    stale: stale,
    error: error,
    order: order,
    dismissNotice: dismiss,
  );

  /// 開始編輯時伺服器的值。
  final EntryFields base;

  /// 使用者輸入的值。
  final EntryFields ours;
  final int version;

  /// 備註屬於哪個地點。
  final int? poiId;

  /// [version] 已知過期，要等新版到了才能再送。
  final bool stale;
  final String? error;

  /// 輸入的先後，越晚越大。
  final int order;

  /// 收掉離開時顯示的錯誤橫幅。
  final void Function()? dismissNotice;
}

/// 只放記憶體；換帳號或登出就清空。
class UnsavedInlineEdits
    extends Notifier<Map<UnsavedInlineEditKey, UnsavedInlineEdit>> {
  String? get owner => ref.read(authStateProvider).value?.id;

  @override
  Map<UnsavedInlineEditKey, UnsavedInlineEdit> build() {
    ref.listen(
      authStateProvider.select((state) => state.value?.id),
      weak: true,
      (_, _) => state = const {},
    );
    return const {};
  }

  /// 編輯者已經登出或換人時不留，回 false。已有較晚輸入的內容時留著較晚的。
  bool keep(
    UnsavedInlineEditKey key,
    UnsavedInlineEdit edit, {
    required String? owner,
  }) {
    if (!ownedBy(owner)) return false;
    final kept = state[key];
    state = {
      ...state,
      key: kept == null || kept.order <= edit.order
          ? edit
          : kept._dismissedBy(() {
              kept.dismissNotice?.call();
              edit.dismissNotice?.call();
            }),
    };
    return true;
  }

  bool ownedBy(String? owner) =>
      ref.mounted && (owner == null || owner == this.owner);

  void remove(UnsavedInlineEditKey key) {
    if (!ref.mounted || !state.containsKey(key)) return;
    state[key]?.dismissNotice?.call();
    state = {...state}..remove(key);
  }
}

final unsavedInlineEditsProvider =
    NotifierProvider<
      UnsavedInlineEdits,
      Map<UnsavedInlineEditKey, UnsavedInlineEdit>
    >(UnsavedInlineEdits.new);
