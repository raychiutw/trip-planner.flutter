/// PROTOTYPE（#1767，丟棄式）：各變體共用的小元件。
///
/// 只放「不決定版面」的零件（明文框、群組 bot 警告、行程挑選頁、撤銷確認）；
/// 版面與資訊層級各變體自己畫，避免變體互相拖成同一個樣子。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/adaptive.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_settings_group.dart';
import 'proto_data.dart';

/// 公開 MCP 的網址（ADR-0014：沿用 workers.dev，是第三方設定裡的 canonical resource）。
const protoMcpUrl =
    'https://trip-planner-api-production.lean-lean.workers.dev/mcp';

/// 群組 bot 警告（ADR-0014 Consequences：建立畫面要明確警告，並建議只給讀取）。
class ProtoGroupBotWarning extends StatelessWidget {
  const ProtoGroupBotWarning({super.key, this.hasWriteScope = false});

  /// 已勾寫入類範圍時，加一句更強的提醒。
  final bool hasWriteScope;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(TpSpacing.s3),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(TpRadius.lg),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              CupertinoIcons.exclamationmark_triangle_fill,
              color: scheme.onErrorContainer,
              size: 20,
            ),
            const SizedBox(width: TpSpacing.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '注意：群組裡的每個人都能用你的身分',
                    style: text.bodyLarge?.copyWith(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: TpSpacing.s1),
                  Text(
                    '群組 bot 共用這一組存取權杖，群組成員都能透過它讀取'
                    '${hasWriteScope ? '並修改' : ''}你選的行程。'
                    '建議只給「讀取行程」，並只指定需要的行程。',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 存取範圍與角色取交集的說明（GLOSSARY「存取範圍」）。
class ProtoScopeFootnote extends StatelessWidget {
  const ProtoScopeFootnote({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s3),
      child: Text(
        '實際能做的事是存取範圍與你在該行程的角色取交集：你在行程裡是檢視者，'
        '就算勾了「編輯行程」也只能讀。帳號設定（密碼、刪除帳號、管理存取權杖）不在任何範圍內。',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 明文權杖框：等寬字、可選取、複製鈕。
class ProtoSecretBox extends StatelessWidget {
  const ProtoSecretBox({
    super.key,
    required this.secret,
    required this.onCopied,
  });

  final String secret;
  final VoidCallback onCopied;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s3,
          TpSpacing.s2,
          TpSpacing.s1,
          TpSpacing.s2,
        ),
        child: Row(
          children: [
            Expanded(
              child: SelectableText(
                secret,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: 'Menlo',
                  fontFamilyFallback: const ['Courier', 'monospace'],
                ),
              ),
            ),
            IconButton(
              tooltip: '複製存取權杖',
              icon: const Icon(CupertinoIcons.doc_on_doc),
              onPressed: () {
                unawaited(Clipboard.setData(ClipboardData(text: secret)));
                onCopied();
                showAppNotice(context, '已複製存取權杖');
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 第三方工具的設定提示：網址＋Authorization header。
class ProtoUsageHint extends StatelessWidget {
  const ProtoUsageHint({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mono = theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'Menlo',
      fontFamilyFallback: const ['Courier', 'monospace'],
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '在第三方工具的 MCP 設定填入：',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TpSpacing.s1),
          Text('URL: $protoMcpUrl', style: mono),
          Text('Authorization: Bearer <存取權杖>', style: mono),
        ],
      ),
    );
  }
}

/// 行程範圍「指定行程」的挑選頁（push）。回傳選中的行程 id；取消回 null。
class ProtoTripPickerPage extends StatefulWidget {
  const ProtoTripPickerPage({super.key, required this.initial});

  final Set<String> initial;

  @override
  State<ProtoTripPickerPage> createState() => _ProtoTripPickerPageState();
}

class _ProtoTripPickerPageState extends State<ProtoTripPickerPage> {
  late final Set<String> _selected = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TpAppBar(
        role: TpAppBarRole.modalForm,
        title: const Text('指定行程'),
        onCancel: () => Navigator.of(context).pop(),
        primaryActionLabel: '完成',
        primaryActionEnabled: _selected.isNotEmpty,
        onPrimaryAction: () => Navigator.of(context).pop(_selected),
      ),
      body: ListView(
        children: [
          TpSettingsGroup(
            title: '可存取的行程',
            children: [
              for (final trip in protoTrips)
                TpSettingsRow(
                  title: trip.name,
                  subtitle: '你的角色：${protoRoleLabel(trip.role)}',
                  selected: _selected.contains(trip.id),
                  onTap: () => setState(() {
                    if (!_selected.remove(trip.id)) _selected.add(trip.id);
                  }),
                ),
            ],
          ),
          const ProtoScopeFootnote(),
        ],
      ),
    );
  }
}

/// 自訂到期日：system date picker，只能選明天到 90 天內。
Future<DateTime?> protoPickExpiryDate(BuildContext context, DateTime current) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return showAppDatePicker(
    context,
    initialDate: current,
    firstDate: today.add(const Duration(days: 1)),
    lastDate: today.add(const Duration(days: protoMaxExpiryDays)),
  );
}

/// 撤銷確認（DESIGN §12：顯示對象、影響與無法復原；按鈕寫「撤銷」）。
Future<bool> protoConfirmRevoke(
  BuildContext context, {
  required String name,
  required String impact,
}) {
  return showAppDestructiveConfirm(
    context,
    source: TpDestructiveConfirmSource.direct,
    title: '撤銷「$name」？',
    message: '$impact這項操作無法復原。',
    confirmLabel: '撤銷',
  );
}

/// 明文還沒複製就要離開時的確認。
Future<bool> protoConfirmLeaveWithoutCopy(BuildContext context) {
  return showAppConfirm(
    context,
    title: '還沒複製存取權杖',
    message: '離開後就看不到完整的存取權杖，只能撤銷再建立一組。',
    confirmLabel: '仍要離開',
    cancelLabel: '返回複製',
    isDestructive: true,
  );
}

/// 小標籤：狀態（即將到期／已過期／群組 bot）。不只靠顏色，一律帶文字。
class ProtoBadge extends StatelessWidget {
  const ProtoBadge({super.key, required this.label, this.emphasis = false});

  final String label;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TpSpacing.s2,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: emphasis ? scheme.errorContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.pill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: emphasis ? scheme.onErrorContainer : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
