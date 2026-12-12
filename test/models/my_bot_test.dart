import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/my_bot.dart';
import 'package:tripline/models/oauth.dart';

AccessToken _token({String expiresAt = '2027-01-10T00:00:00.000Z'}) =>
    AccessToken(
      id: 'at_1',
      name: 'MuseBot 旅遊群組',
      tokenHint: '3f9a',
      scopes: const ['trips:read', 'trips:write'],
      tripRange: const TripRange.selected(['okinawa', 'kyoto']),
      expiresAt: expiresAt,
      lastUsedAt: '2026-12-11T08:00:00.000Z',
      createdAt: '2026-12-04T00:00:00.000Z',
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
  group('MyBot', () {
    test('存取權杖與登入授權各自帶類型、名稱、存取範圍與行程範圍', () {
      final token = MyBot.fromAccessToken(_token());
      final link = MyBot.fromLoginAuthorization(_mcpApp);

      expect(token, isA<AccessTokenBot>());
      expect(token.kindLabel, '存取權杖');
      expect(token.name, 'MuseBot 旅遊群組');
      expect(token.tripRange!.tripIds, ['okinawa', 'kyoto']);

      expect(link, isA<LoginAuthorizationBot>());
      expect(link.kindLabel, '登入授權');
      expect(link.name, 'Claude');
      expect(link.tripRange!.isAll, isTrue);
    });

    test('同一個應用重新授權後是不同的一筆（key 含授權時間）', () {
      final first = MyBot.fromLoginAuthorization(_mcpApp);
      final again = MyBot.fromLoginAuthorization(
        const ConnectedApp(
          clientId: 'https://claude.ai/mcp.json',
          appName: 'Claude',
          status: 'active',
          scopes: ['trips:read'],
          grantedAt: 1765500000000,
          kind: 'mcp_oauth',
        ),
      );

      expect(first.key, isNot(again.key));
      expect(MyBot.fromAccessToken(_token()).key, isNot(first.key));
    });
  });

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

  group('即將到期', () {
    final now = DateTime.utc(2026, 12, 12, 9);

    test('剩 7 天內（含第 7 天）標即將到期', () {
      expect(
        AccessTokenBot(
          _token(expiresAt: '2026-12-19T09:00:00.000Z'),
        ).isExpiringSoon(now),
        isTrue,
      );
      expect(
        AccessTokenBot(
          _token(expiresAt: '2026-12-13T00:00:00.000Z'),
        ).isExpiringSoon(now),
        isTrue,
      );
    });

    test('超過 7 天不標', () {
      expect(
        AccessTokenBot(
          _token(expiresAt: '2026-12-19T09:00:01.000Z'),
        ).isExpiringSoon(now),
        isFalse,
      );
    });

    test('到期日壞掉不標，登入授權沒有到期日', () {
      expect(
        AccessTokenBot(_token(expiresAt: '')).isExpiringSoon(now),
        isFalse,
      );
      expect(
        MyBot.fromLoginAuthorization(_mcpApp).isExpiringSoon(now),
        isFalse,
      );
    });
  });
}
