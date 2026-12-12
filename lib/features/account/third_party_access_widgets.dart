/// 第三方存取（存取權杖、已連結的應用）兩頁共用的文案與零件。
///
/// 詞彙依 GLOSSARY「第三方存取」：存取範圍、行程範圍、公開 MCP。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../models/access_token.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_settings_group.dart';

/// 公開 MCP 的網址：第三方工具設定裡要填的 URL。
String get kPublicMcpUrl => '$kTriplineOrigin/mcp';

/// 存取範圍的補充說明（詳情頁與建立表單的副標）。
String? accessScopeDetail(String scope) {
  return switch (scope) {
    'trips:read' => '行程、停留點、筆記與交通',
    'trips:write' => '新增與修改停留點、筆記、交通',
    'trips:delete' => '刪除停留點、整天或整個行程，無法復原',
    'favorites:read' => '收藏的地點',
    'favorites:write' => '新增與移除收藏的地點',
    _ => null,
  };
}

/// 依固定順序排好的存取範圍文案，用「、」串起來（列表副標用）。
String accessScopeSummary(List<String> scopes) {
  final known = kAccessScopes.where(scopes.contains);
  final unknown = scopes.where((scope) => !kAccessScopes.contains(scope));
  return [...known, ...unknown].map(accessScopeLabel).join('、');
}

/// 行程範圍文案。指定行程用名稱，超過兩個只列前兩個；找不到名稱（例如已被移出）就只報數量。
String tripRangeLabel(TripRange range, List<TripSummary> trips) {
  if (range.isAll) return '全部行程';
  if (range.tripIds.isEmpty) return '沒有行程';
  final names = {for (final trip in trips) trip.tripId: trip.name};
  final found = [
    for (final id in range.tripIds)
      if (names[id] != null) names[id]!,
  ];
  if (found.length != range.tripIds.length) {
    return '${range.tripIds.length} 個行程';
  }
  if (found.length <= 2) return found.join('、');
  return '${found.take(2).join('、')} 等 ${found.length} 個行程';
}

/// 詳情頁的「存取範圍」群組：一個範圍一列，順序固定。
class AccessScopeGroup extends StatelessWidget {
  const AccessScopeGroup({super.key, required this.scopes});

  final List<String> scopes;

  @override
  Widget build(BuildContext context) {
    final known = kAccessScopes.where(scopes.contains);
    final unknown = scopes.where((scope) => !kAccessScopes.contains(scope));
    return TpSettingsGroup(
      title: '存取範圍',
      children: [
        for (final scope in [...known, ...unknown])
          TpSettingsRow(
            title: accessScopeLabel(scope),
            subtitle: accessScopeDetail(scope),
          ),
      ],
    );
  }
}

/// 存取範圍與成員角色取交集的說明（GLOSSARY「存取範圍」）。
class AccessScopeFootnote extends StatelessWidget {
  const AccessScopeFootnote({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s7,
        0,
        TpSpacing.s7,
        TpSpacing.s3,
      ),
      child: Text(
        '實際能做的事是存取範圍與你在該行程的角色取交集：你在行程裡是檢視者，'
        '就算勾了「修改行程」也只能看。帳號設定（密碼、刪除帳號、管理存取權杖）不在任何範圍內。',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 群組 bot 警告（ADR-0014：建立畫面要明確警告，並建議只給查看）。
class GroupBotWarning extends StatelessWidget {
  const GroupBotWarning({super.key, this.hasWriteScope = false});

  /// 已勾寫入類範圍時，說明群組成員也能修改。
  final bool hasWriteScope;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: TpGroupedSurface(
        color: scheme.errorContainer,
        children: [
          Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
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
                        '群組 bot 共用這一組存取權杖，群組成員都能透過它'
                        '${hasWriteScope ? '讀取並修改' : '讀取'}你選的行程。'
                        '建議只給「查看行程」，並只指定需要的行程。',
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
        ],
      ),
    );
  }
}

/// 第三方存取頁共用的錯誤面板（持續顯示，附重試）。
class ThirdPartyErrorPanel extends StatelessWidget {
  const ThirdPartyErrorPanel({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: TpGroupedSurface(
        color: colorScheme.errorContainer,
        children: [
          Padding(
            padding: const EdgeInsets.all(TpSpacing.s4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  CupertinoIcons.exclamationmark_circle,
                  color: colorScheme.onErrorContainer,
                ),
                const SizedBox(width: TpSpacing.s3),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
                if (onRetry != null)
                  TextButton(onPressed: onRetry, child: const Text('重試')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 頁首說明文字（設定頁 grouped list 上方的灰字）。
class ThirdPartyIntro extends StatelessWidget {
  const ThirdPartyIntro(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s7,
        TpSpacing.s3,
        TpSpacing.s7,
        0,
      ),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
