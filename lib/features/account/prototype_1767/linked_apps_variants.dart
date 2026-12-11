/// PROTOTYPE（#1767，丟棄式）：「已連結的應用」頁兩個變體。
///
/// 列出透過 OAuth 同意畫面（只在 web）授權過的 MCP client，並可撤銷。
/// 與存取權杖分開管理（GLOSSARY「已連結的應用」）。
///
/// - A：設定清單＋詳情頁（列表只放名稱與上次使用，細節與撤銷在下一層）
/// - B：展開式卡片（範圍、行程、時間與撤銷全部攤在列表上，沿用現有「已連結的應用程式」頁的密度）
library;

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../app/adaptive.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_settings_group.dart';
import 'proto_data.dart';
import 'proto_shared.dart';

Future<bool> _confirm(BuildContext context, ProtoLinkedApp app) async {
  final ok = await protoConfirmRevoke(
    context,
    name: app.name,
    impact: '${app.name} 會立即無法存取你的行程與收藏，之後要再用必須重新授權。',
  );
  if (ok && context.mounted) showAppNotice(context, '已撤銷 ${app.name}');
  return ok;
}

Widget _appIcon(BuildContext context, ProtoLinkedApp app, {double size = 36}) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(size * 0.25),
    ),
    child: Text(
      app.name.characters.first,
      style: TextStyle(
        fontSize: size * 0.45,
        fontWeight: FontWeight.w600,
        color: scheme.primary,
      ),
    ),
  );
}

Widget _intro(BuildContext context) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.fromLTRB(
      TpSpacing.s7,
      TpSpacing.s3,
      TpSpacing.s7,
      0,
    ),
    child: Text(
      '你在網頁上按「允許」授權過的第三方工具（例如 Claude）。新增連結請在該工具裡發起；'
      '只能帶固定 header 的工具請改用「存取權杖」。',
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

// ════════════════════════════════════════════════════════════════════
// 變體 A：設定清單＋詳情頁
// ════════════════════════════════════════════════════════════════════

class LinkedAppsVariantA extends StatefulWidget {
  const LinkedAppsVariantA({super.key});

  static const label = '設定清單＋詳情頁';

  @override
  State<LinkedAppsVariantA> createState() => _LinkedAppsVariantAState();
}

class _LinkedAppsVariantAState extends State<LinkedAppsVariantA> {
  final _apps = protoInitialApps();

  Future<void> _open(ProtoLinkedApp app) async {
    final revoked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _LinkedAppDetailA(app: app)),
    );
    if (revoked == true) setState(() => _apps.remove(app));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TpAppBar(
        role: TpAppBarRole.detail,
        title: Text('已連結的應用'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          _intro(context),
          if (_apps.isEmpty)
            const Padding(
              padding: EdgeInsets.all(TpSpacing.s8),
              child: Center(child: Text('目前沒有已連結的應用')),
            )
          else
            TpSettingsGroup(
              children: [
                for (final app in _apps)
                  TpSettingsRow(
                    leading: _appIcon(context, app, size: 30),
                    title: app.name,
                    subtitle: '${app.host} · 上次使用 ${protoRelative(app.lastUsedAt)}',
                    onTap: () => unawaited(_open(app)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _LinkedAppDetailA extends StatelessWidget {
  const _LinkedAppDetailA({required this.app});

  final ProtoLinkedApp app;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: TpAppBar(role: TpAppBarRole.detail, title: Text(app.name)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          const SizedBox(height: TpSpacing.s4),
          Center(child: _appIcon(context, app, size: 64)),
          const SizedBox(height: TpSpacing.s2),
          Center(child: Text(app.name, style: theme.textTheme.headlineSmall)),
          Center(
            child: Text(
              app.host,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TpSettingsGroup(
            title: '存取範圍',
            children: [
              for (final s in ProtoScope.values.where(app.scopes.contains))
                TpSettingsRow(title: s.label, subtitle: s.detail),
            ],
          ),
          TpSettingsGroup(
            title: '行程範圍',
            children: [TpSettingsRow(title: protoTripSummary(app.tripIds))],
          ),
          TpSettingsGroup(
            children: [
              TpSettingsRow(
                title: '授權於',
                value: formatAppFullDate(context, app.grantedAt),
              ),
              TpSettingsRow(
                title: '上次使用',
                value: protoRelative(app.lastUsedAt),
              ),
            ],
          ),
          const ProtoScopeFootnote(),
          TpSettingsGroup(
            children: [
              TpSettingsRow(
                title: '撤銷 ${app.name} 的存取',
                destructive: true,
                onTap: () async {
                  final ok = await _confirm(context, app);
                  if (ok && context.mounted) Navigator.of(context).pop(true);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════
// 變體 B：展開式卡片
// ════════════════════════════════════════════════════════════════════

class LinkedAppsVariantB extends StatefulWidget {
  const LinkedAppsVariantB({super.key});

  static const label = '展開式卡片';

  @override
  State<LinkedAppsVariantB> createState() => _LinkedAppsVariantBState();
}

class _LinkedAppsVariantBState extends State<LinkedAppsVariantB> {
  final _apps = protoInitialApps();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: const TpAppBar(
        role: TpAppBarRole.detail,
        title: Text('已連結的應用'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          _intro(context),
          const SizedBox(height: TpSpacing.s4),
          if (_apps.isEmpty)
            const Padding(
              padding: EdgeInsets.all(TpSpacing.s8),
              child: Center(child: Text('目前沒有已連結的應用')),
            ),
          for (final app in _apps)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                0,
                TpSpacing.s4,
                TpSpacing.s3,
              ),
              child: Material(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(TpRadius.lg),
                child: Padding(
                  padding: const EdgeInsets.all(TpSpacing.s4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _appIcon(context, app),
                          const SizedBox(width: TpSpacing.s3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(app.name, style: theme.textTheme.titleLarge),
                                Text(
                                  app.host,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: scheme.error,
                              minimumSize: const Size(
                                TpSpacing.tapMin,
                                TpSpacing.tapMin,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () async {
                              if (await _confirm(context, app)) {
                                setState(() => _apps.remove(app));
                              }
                            },
                            child: Text(
                              '撤銷',
                              semanticsLabel: '撤銷 ${app.name}',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: TpSpacing.s3),
                      Wrap(
                        spacing: TpSpacing.s1,
                        runSpacing: TpSpacing.s1,
                        children: [
                          for (final s in ProtoScope.values.where(
                            app.scopes.contains,
                          ))
                            ProtoBadge(label: s.label, emphasis: s.isWrite),
                        ],
                      ),
                      const SizedBox(height: TpSpacing.s2),
                      Row(
                        children: [
                          Icon(
                            CupertinoIcons.map,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: TpSpacing.s1),
                          Expanded(
                            child: Text(
                              protoTripSummary(app.tripIds),
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: TpSpacing.s1),
                      Text(
                        '授權於 ${formatAppFullDate(context, app.grantedAt)} · '
                        '上次使用 ${protoRelative(app.lastUsedAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const ProtoScopeFootnote(),
        ],
      ),
    );
  }
}
