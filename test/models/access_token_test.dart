import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/models/access_token.dart';
import 'package:tripline/models/oauth.dart';

void main() {
  group('TripRange.fromJson', () {
    test('全部行程', () {
      final range = TripRange.fromJson({'kind': 'all'});
      expect(range.isAll, isTrue);
      expect(range.tripIds, isEmpty);
    });

    test('指定行程保留 tripIds，略過非字串', () {
      final range = TripRange.fromJson({
        'kind': 'selected',
        'tripIds': ['t1', 2, 't2'],
      });
      expect(range.isAll, isFalse);
      expect(range.tripIds, ['t1', 't2']);
    });

    test('缺漏或壞掉視為指定 0 個行程（fail closed，不變成全部行程）', () {
      expect(TripRange.fromJson(null).isAll, isFalse);
      expect(TripRange.fromJson(null).tripIds, isEmpty);
      expect(TripRange.fromJson({'kind': 'everything'}).isAll, isFalse);
      expect(TripRange.fromJson('all').isAll, isFalse);
    });

    test('toJson 符合 api 契約', () {
      expect(const TripRange.all().toJson(), {'kind': 'all'});
      expect(const TripRange.selected(['t1']).toJson(), {
        'kind': 'selected',
        'tripIds': ['t1'],
      });
    });
  });

  group('AccessToken.fromJson', () {
    test('解析 api 實際輸出', () {
      final token = AccessToken.fromJson({
        'id': 'at_1',
        'name': 'MuseBot 旅遊群組',
        'tokenHint': '3f9a',
        'scopes': ['trips:read', 'trips:write'],
        'tripRange': {
          'kind': 'selected',
          'tripIds': ['okinawa'],
        },
        'expiresAt': '2027-01-03T00:00:00.000Z',
        'lastUsedAt': '2026-12-11T08:00:00.000Z',
        'createdAt': '2026-12-04T00:00:00.000Z',
      });

      expect(token.id, 'at_1');
      expect(token.name, 'MuseBot 旅遊群組');
      expect(token.tokenHint, '3f9a');
      expect(token.scopes, ['trips:read', 'trips:write']);
      expect(token.tripRange.tripIds, ['okinawa']);
      expect(token.expiresAt, '2027-01-03T00:00:00.000Z');
      expect(token.lastUsedAt, '2026-12-11T08:00:00.000Z');
      expect(token.createdAt, '2026-12-04T00:00:00.000Z');
    });

    test('lastUsedAt 為 null、scopes 缺漏時給空清單', () {
      final token = AccessToken.fromJson({
        'id': 'at_2',
        'name': '個人',
        'tokenHint': 'b21c',
        'tripRange': {'kind': 'all'},
        'expiresAt': '2027-01-03T00:00:00.000Z',
        'lastUsedAt': null,
        'createdAt': '2026-12-04T00:00:00.000Z',
      });
      expect(token.lastUsedAt, isNull);
      expect(token.scopes, isEmpty);
      expect(token.tripRange.isAll, isTrue);
    });
  });

  test('CreatedAccessToken.fromJson 保存只回一次的明文', () {
    final created = CreatedAccessToken.fromJson({
      'token': 'tripline_pat_abc',
      'accessToken': {
        'id': 'at_1',
        'name': 'MuseBot',
        'tokenHint': '_abc',
        'scopes': ['trips:read'],
        'tripRange': {'kind': 'all'},
        'expiresAt': '2027-01-10T00:00:00.000Z',
        'lastUsedAt': null,
        'createdAt': '2026-12-11T00:00:00.000Z',
      },
    });
    expect(created.token, 'tripline_pat_abc');
    expect(created.accessToken.name, 'MuseBot');
  });

  test('存取範圍文案', () {
    expect(kAccessScopes, [
      'trips:read',
      'trips:write',
      'trips:delete',
      'trips:manage',
      'favorites:read',
      'favorites:write',
    ]);
    expect(accessScopeLabel('trips:read'), '查看行程');
    expect(accessScopeLabel('trips:write'), '修改行程');
    expect(accessScopeLabel('trips:delete'), '刪除行程');
    expect(accessScopeLabel('trips:manage'), '管理成員、邀請與分享連結');
    expect(accessScopeLabel('favorites:read'), '查看收藏');
    expect(accessScopeLabel('favorites:write'), '修改收藏');
    expect(accessScopeLabel('unknown:x'), 'unknown:x');
  });

  group('ConnectedApp kind 與行程範圍', () {
    test('MCP client 帶 kind mcp_oauth 與 trip_range', () {
      final app = ConnectedApp.fromJson({
        'client_id': 'https://claude.ai/oauth/mcp-client-metadata',
        'app_name': 'Claude',
        'app_description': null,
        'app_logo_url': null,
        'homepage_url': 'https://claude.ai',
        'status': 'active',
        'scopes': ['trips:read', 'favorites:read'],
        'granted_at': 1783500000000,
        'kind': 'mcp_oauth',
        'trip_range': {'kind': 'all'},
      });
      expect(app.isMcp, isTrue);
      expect(app.tripRange?.isAll, isTrue);
    });

    test('預先註冊的 OAuth client 沒有 trip_range；缺 kind 視為 oauth', () {
      final app = ConnectedApp.fromJson({
        'client_id': 'tp_alpha',
        'app_name': 'Alpha',
        'status': 'active',
        'scopes': ['openid'],
        'granted_at': 1783500000000.0,
      });
      expect(app.kind, 'oauth');
      expect(app.isMcp, isFalse);
      expect(app.tripRange, isNull);
      expect(app.grantedAt, 1783500000000);
    });

    test('MCP client 的 trip_range 壞掉時 fail closed', () {
      final app = ConnectedApp.fromJson({
        'client_id': 'https://x.dev/c.json',
        'app_name': 'x.dev',
        'status': 'active',
        'scopes': ['trips:read'],
        'granted_at': 1,
        'kind': 'mcp_oauth',
      });
      expect(app.tripRange?.isAll, isFalse);
      expect(app.tripRange?.tripIds, isEmpty);
    });
  });
}
