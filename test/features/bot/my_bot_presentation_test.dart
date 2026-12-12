import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/features/bot/my_bot_presentation.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/my_bot.dart';
import 'package:tripline/models/oauth.dart';

class _MockAccountRepository extends Mock implements AccountRepository {}

const _token = AccessToken(
  id: 'at_1',
  name: 'MuseBot 旅遊群組',
  tokenHint: '3f9a',
  scopes: ['trips:read', 'trips:write'],
  tripRange: TripRange.selected(['okinawa', 'kyoto']),
  expiresAt: '2026-12-15T12:00:00.000Z',
  createdAt: '2026-12-04T12:00:00.000Z',
);

const _mcpApp = ConnectedApp(
  clientId: 'https://claude.ai/mcp.json',
  appName: 'Claude',
  status: 'active',
  scopes: ['trips:read', 'trips:delete', 'trips:manage'],
  grantedAt: 1765400000000,
  kind: 'mcp_oauth',
  tripRange: TripRange.all(),
);

void main() {
  final now = DateTime.utc(2026, 12, 12, 9);

  group('權限摘要', () {
    test('依固定順序列出可查看／可修改／可刪除／可管理成員', () {
      expect(
        botPermissionSummary(const [
          'trips:manage',
          'favorites:read',
          'trips:read',
          'trips:delete',
          'trips:write',
        ]),
        ['可查看', '可修改', '可刪除', '可管理成員'],
      );
      expect(botPermissionSummary(const ['trips:read']), ['可查看']);
    });

    test('沒有行程相關範圍時是空的', () {
      expect(botPermissionSummary(const ['openid', 'profile']), isEmpty);
    });
  });

  group('存取權杖', () {
    final presentation = MyBot.fromAccessToken(_token).present(now);

    test('類型、清單副標與詳情欄位；尚未使用時直說', () {
      expect(presentation.kindLabel, '存取權杖');
      expect(
        presentation.listSubtitle,
        '可查看、可修改 · 2 個行程\n尚未使用 · 2026/12/15 到期',
      );
      expect(
        [for (final fact in presentation.facts) (fact.title, fact.value)],
        [
          ('存取權杖', '••••3f9a'),
          ('建立於', '2026/12/4'),
          ('到期日', '2026/12/15'),
          ('最後使用', '尚未使用'),
        ],
      );
      expect(
        presentation.facts.singleWhere((fact) => fact.expiringSoon).title,
        '到期日',
      );
      expect(presentation.recreateFrom, same(_token));
      expect(presentation.oauthScopeLabels, isNull);
    });

    test('撤銷用存取權杖 id', () async {
      final repository = _MockAccountRepository();
      when(() => repository.revokeAccessToken(any())).thenAnswer((_) async {});

      await presentation.revoke(repository);

      verify(() => repository.revokeAccessToken('at_1')).called(1);
    });
  });

  group('登入授權', () {
    test('類型、授權時間，不能重新建立；撤銷用 client_id', () async {
      final presentation = MyBot.fromLoginAuthorization(_mcpApp).present(now);
      final repository = _MockAccountRepository();
      when(() => repository.revokeConnectedApp(any())).thenAnswer((_) async {});

      expect(presentation.kindLabel, '登入授權');
      expect(
        presentation.listSubtitle,
        startsWith('可查看、可刪除、可管理成員 · 全部行程\n授權於 '),
      );
      expect(presentation.facts.single.title, '授權於');
      expect(presentation.recreateFrom, isNull);
      expect(presentation.oauthScopeLabels, isNull);

      await presentation.revoke(repository);
      verify(
        () => repository.revokeConnectedApp('https://claude.ai/mcp.json'),
      ).called(1);
    });

    test('非 MCP 的登入授權改列 OAuth 存取範圍文案', () {
      const app = ConnectedApp(
        clientId: 'legacy',
        appName: 'Legacy',
        status: 'active',
        scopes: ['openid', 'profile'],
        grantedAt: 1765400000000,
        kind: 'oauth',
      );

      expect(MyBot.fromLoginAuthorization(app).present(now).oauthScopeLabels, [
        '識別您的身分（唯一 ID）',
        '基本個人資料（名稱、頭像）',
      ]);
    });
  });
}
