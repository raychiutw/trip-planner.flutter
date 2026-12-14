import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/bot/connect/bot_connect_draft.dart';
import 'package:tripline/models/access_token.dart';

void main() {
  test('預設只勾查看行程、全部行程', () {
    final draft = BotConnectDraft();

    expect(draft.scopes, {'trips:read'});
    expect(draft.tripRange.isAll, isTrue);
    expect(draft.canLeaveScopes, isTrue);
    expect(draft.canLeaveTripRange, isTrue);
  });

  test('還沒做任何選擇時不算已填資料；改了設定之後算', () {
    final draft = BotConnectDraft();
    expect(draft.touched, isFalse);
    draft.setScope('trips:write', true);
    expect(draft.touched, isTrue);
  });

  test('存取範圍依固定順序送出', () {
    final draft = BotConnectDraft()
      ..setScope('favorites:read', true)
      ..setScope('trips:write', true);

    expect(draft.orderedScopes, [
      'trips:read',
      'trips:write',
      'favorites:read',
    ]);
  });

  group('重新建立帶入原設定', () {
    final now = DateTime(2026, 12, 12, 10);

    AccessToken token({
      List<String> scopes = const ['trips:read', 'trips:write'],
      TripRange range = const TripRange.all(),
      Duration lifetime = const Duration(days: 60),
    }) {
      final created = DateTime.utc(2026, 11, 1);
      return AccessToken(
        id: 'at_old',
        name: '個人筆記同步',
        tokenHint: 'b21c',
        scopes: scopes,
        tripRange: range,
        expiresAt: created.add(lifetime).toIso8601String(),
        createdAt: created.toIso8601String(),
      );
    }

    test('名稱、存取範圍、行程範圍與原本的有效天數都帶入，且不算已填資料', () {
      final draft = BotConnectDraft.fromToken(token(), now: now);

      expect(draft.name, '個人筆記同步');
      expect(draft.scopes, {'trips:read', 'trips:write'});
      expect(draft.tripRange.isAll, isTrue);
      expect(draft.expiresInDays, 60);
      expect(draft.customExpiry, isNull);
      expect(draft.touched, isFalse);
    });

    test('指定行程的權杖帶入原本的行程', () {
      final draft = BotConnectDraft.fromToken(
        token(
          scopes: const ['trips:read'],
          range: const TripRange.selected(['okinawa']),
        ),
        now: now,
      );

      expect(draft.scopes, {'trips:read'});
      expect(draft.tripRange.tripIds, ['okinawa']);
    });

    test('有效天數不在預設選項時改成自訂日期', () {
      final draft = BotConnectDraft.fromToken(
        token(lifetime: const Duration(days: 45)),
        now: now,
      );

      expect(draft.expiresInDays, 45);
      expect(draft.customExpiry, DateTime(2027, 1, 26));
    });
  });
}
