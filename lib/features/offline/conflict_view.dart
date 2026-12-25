/// 衝突待處理每一筆的呈現內容；停留點、筆記與分帳各自由衝突紀錄組出。
library;

/// 一組要選邊的內容。
class ConflictGroup {
  const ConflictGroup(this.label, this.mine, this.theirs);

  final String label;
  final List<String> mine;
  final List<String> theirs;
}

/// 一筆衝突的呈現內容，畫面只負責排版。
class ConflictView {
  const ConflictView({
    required this.title,
    this.theirsLabel = '對方的',
    this.groups = const [],
    this.autoMerged,
    this.summary,
    this.summaryCaption = '你離線時改的',
    this.message,
  });

  final String title;

  /// 「小美的」；查不到最後修改的人時是「對方的」。
  final String theirsLabel;
  final List<ConflictGroup> groups;
  final String? autoMerged;

  /// 被拒絕時列出離線的內容，[summaryCaption] 是它的說明。
  final String? summary;
  final String summaryCaption;
  final String? message;
}

/// 沒有編輯權限時的說明，三種資料共用。
const conflictPermissionMessage = '你沒有編輯這趟行程的權限，這次的變更沒有存進去。';

/// 會自動合併的欄位說明；沒有這種欄位時是 null。
String? autoMergedMessage(Iterable<String> labels) =>
    labels.isEmpty ? null : '${labels.join('、')}只有你改到，會自動合併。';
