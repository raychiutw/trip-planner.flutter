import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/bot/connect/bot_connect_draft.dart';
import 'package:tripline/models/access_token.dart';

void main() {
  group('依「誰會使用」帶預設（規格決策 6）', () {
    test('只有我自己：查看＋修改、全部行程', () {
      final draft = BotConnectDraft()..chooseAudience(ConnectAudience.self);

      expect(draft.scopes, {'trips:read', 'trips:write'});
      expect(draft.tripRange.isAll, isTrue);
      expect(draft.canLeaveTripRange, isTrue);
    });

    test('群組 bot：只勾查看、預設指定行程且要先挑行程', () {
      final draft = BotConnectDraft()..chooseAudience(ConnectAudience.group);

      expect(draft.scopes, {'trips:read'});
      expect(draft.tripRange.isAll, isFalse);
      expect(draft.tripRange.tripIds, isEmpty);
      expect(draft.canLeaveTripRange, isFalse);

      draft.toggleTrip('okinawa');
      expect(draft.tripRange.tripIds, ['okinawa']);
      expect(draft.canLeaveTripRange, isTrue);
    });

    test('改選對象會重新套用該對象的預設', () {
      final draft = BotConnectDraft()
        ..chooseAudience(ConnectAudience.self)
        ..setScope('trips:delete', true)
        ..chooseAudience(ConnectAudience.group);

      expect(draft.scopes, {'trips:read'});
    });

    test('選同一個對象不會蓋掉使用者改過的設定', () {
      final draft = BotConnectDraft()
        ..chooseAudience(ConnectAudience.self)
        ..setScope('trips:delete', true)
        ..chooseAudience(ConnectAudience.self);

      expect(draft.scopes, {'trips:read', 'trips:write', 'trips:delete'});
    });
  });

  test('還沒做任何選擇時不算已填資料；選了對象之後算', () {
    final draft = BotConnectDraft();
    expect(draft.touched, isFalse);
    draft.chooseAudience(ConnectAudience.self);
    expect(draft.touched, isTrue);
  });

  test('存取範圍依固定順序送出', () {
    final draft = BotConnectDraft()
      ..chooseAudience(ConnectAudience.self)
      ..setScope('favorites:read', true);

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
      expect(draft.audience, ConnectAudience.self);
      expect(draft.touched, isFalse);
    });

    test('只能查看且指定行程的權杖推定為群組 bot', () {
      final draft = BotConnectDraft.fromToken(
        token(
          scopes: const ['trips:read'],
          range: const TripRange.selected(['okinawa']),
        ),
        now: now,
      );

      expect(draft.audience, ConnectAudience.group);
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
