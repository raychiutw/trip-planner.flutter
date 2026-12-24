/// 行程「…」與長按選單的內容：行程詳情與行程卡共用，項目、順序與用詞和 Web 相同。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueKey;

import '../../models/trip.dart';
import '../../ui/tp_action_item.dart';

enum TripMenuAction {
  share,
  collab,
  health,
  edit,
  reorder,
  notes,
  print,
  pdf,
  exportJson,
  audit,
  archive,
  delete,
}

typedef TripMenuItems = List<TpActionItem<TripMenuAction>>;

class TripMenuContent {
  const TripMenuContent({
    required this.quickActions,
    required this.items,
    required this.contextItems,
  });

  final TripMenuItems quickActions;
  final TripMenuItems items;

  /// 長按只列最常用的，每一項都在 [items] 裡。
  final TripMenuItems contextItems;
}

/// [trip] 還沒載入時先當作可以編輯、但不是擁有者；真正的權限由伺服器判斷。
TripMenuContent tripMenuContent({
  required TripSummary? trip,
  required String? currentUserId,
  required ValueKey<String> Function(String name) keyOf,

  /// 正在下載：下載類的項目變淡。
  bool downloading = false,

  /// 只有行程卡提供刪除。
  bool canDelete = false,
}) {
  final canEdit = trip?.canEdit ?? true;
  final isOwner = trip?.isOwnedBy(currentUserId) ?? false;
  final archived = trip?.isArchived ?? false;

  final edit = TpActionItem(
    key: keyOf('edit-info'),
    value: TripMenuAction.edit,
    label: '編輯行程',
    icon: CupertinoIcons.pencil,
  );
  final notes = TpActionItem(
    key: keyOf('notes'),
    value: TripMenuAction.notes,
    label: '行程筆記',
    icon: CupertinoIcons.doc_text,
  );
  final delete = [
    if (canDelete && isOwner)
      TpActionItem(
        key: keyOf('delete'),
        value: TripMenuAction.delete,
        label: '刪除行程',
        icon: CupertinoIcons.delete,
        role: TpActionRole.destructive,
      ),
  ];

  return TripMenuContent(
    quickActions: [
      if (canEdit)
        TpActionItem(
          key: keyOf('share'),
          value: TripMenuAction.share,
          label: '分享',
          icon: CupertinoIcons.share,
        ),
      TpActionItem(
        key: keyOf('collab'),
        value: TripMenuAction.collab,
        label: '共編',
        semanticLabel: '共編設定',
        icon: CupertinoIcons.person_2,
      ),
      TpActionItem(
        key: keyOf('health'),
        value: TripMenuAction.health,
        label: '健檢',
        semanticLabel: '行程健檢',
        icon: CupertinoIcons.waveform_path_ecg,
      ),
    ],
    items: joinActionGroups([
      [
        if (canEdit) edit,
        if (canEdit)
          TpActionItem(
            key: keyOf('reorder'),
            value: TripMenuAction.reorder,
            label: '調整順序',
            icon: CupertinoIcons.line_horizontal_3,
          ),
        notes,
      ],
      [
        TpActionItem(
          key: keyOf('print'),
          value: TripMenuAction.print,
          label: '列印',
          icon: CupertinoIcons.printer,
        ),
        TpActionItem(
          key: keyOf('pdf'),
          value: TripMenuAction.pdf,
          label: '下載 PDF',
          icon: CupertinoIcons.square_arrow_down,
          enabled: !downloading,
        ),
        TpActionItem(
          key: keyOf('export'),
          value: TripMenuAction.exportJson,
          label: '匯出 JSON',
          icon: CupertinoIcons.chevron_left_slash_chevron_right,
          enabled: !downloading,
        ),
        if (canEdit)
          TpActionItem(
            key: keyOf('audit'),
            value: TripMenuAction.audit,
            label: '異動紀錄',
            icon: CupertinoIcons.clock,
          ),
      ],
      [
        if (isOwner)
          TpActionItem(
            key: keyOf('archive'),
            value: TripMenuAction.archive,
            label: archived ? '取消歸檔' : '歸檔',
            icon: CupertinoIcons.archivebox,
          ),
      ],
      delete,
    ]),
    contextItems: joinActionGroups([
      [if (canEdit) edit, notes],
      delete,
    ]),
  );
}
