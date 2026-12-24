import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/features/trips/audit/trip_audit_text.dart';
import 'package:tripline/models/trip_audit.dart';

TripAuditRow _row({
  String table = 'trip_entries',
  TripAuditAction action = TripAuditAction.update,
  String? diff,
  String? snapshot,
  String? reason,
  String createdAt = '2026-07-09T10:00:00Z',
}) => TripAuditRow(
  id: 1,
  tripId: 't',
  tableName: table,
  action: action,
  diffJson: diff,
  snapshot: snapshot,
  companionFailureReason: reason,
  createdAt: createdAt,
);

void main() {
  test('標題寫動作與中文資料名稱，沒收錄的不露出資料表名稱', () {
    expect(auditTitle(_row()), '更新 · 停留點');
    expect(
      auditTitle(_row(table: 'trip_segments', action: TripAuditAction.delete)),
      '刪除 · 交通',
    );
    expect(auditTitle(_row(table: 'new_table')), '更新 · 其他資料');
  });

  test('空值寫「空白」，不寫 null', () {
    expect(
      auditLines(_row(diff: '{"note":{"old":null,"new":"帶傘"},"price":null}')),
      ['備註: 空白 → 帶傘', '價格: 空白'],
    );
    expect(auditLines(_row(diff: '{"title":{"from":"a","to":""}}')), [
      '標題: a → 空白',
    ]);
    expect(auditLines(_row(snapshot: '{"tripId":"t","note":null}')), [
      '快照：',
      '行程編號: t',
      '備註: 空白',
    ]);
  });

  test('欄位與值都用中文；沒收錄的欄位寫「其他欄位」', () {
    expect(
      auditLines(
        _row(
          diff:
              '{"defaultTravelMode":{"old":"driving","new":"transit"},'
              '"published":{"old":0,"new":1},'
              '"visible_sections":["flights","pretrip"],"brand_new":"x"}',
        ),
      ),
      ['預設交通方式: 開車 → 大眾運輸', '公開狀態: 否 → 是', '公開區塊: 航班、行前須知', '其他欄位: x'],
    );
    expect(auditLines(_row(diff: '{"role":"member","type":"hotel"}')), [
      '角色: 共編成員',
      '類別: 住宿',
    ]);
  });

  test('最多 4 項差異；忽略編碼警告；格式壞掉時不出錯', () {
    expect(
      auditLines(
        _row(
          diff:
              '{"_encoding_warning":true,"title":"1","name":"2","note":"3","time":"4","price":"5"}',
        ),
      ),
      hasLength(4),
    );
    expect(auditLines(_row(diff: '{壞掉', reason: '寄信失敗')), ['原因：寄信失敗']);
    expect(auditLines(_row(diff: '{"rates":{"JPY":0.21}}')), ['匯率: JPY 0.21']);
    expect(auditLines(_row(diff: '{"mode_breakdown":{"driving":2}}')), [
      '各交通方式數量: 開車 2',
    ]);
  });

  test('執行者：系統與第三方工具不露出代號', () {
    expect(auditActor(null), '系統');
    expect(auditActor('system'), '系統');
    expect(auditActor('pat:12'), '第三方工具');
    expect(auditActor('mcp:claude'), '第三方工具');
    expect(auditActor('ray@example.com'), 'ray@example.com');
  });

  test('依裝置日期分成今天、昨天與日期', () {
    String at(DateTime local) => local.toUtc().toIso8601String();
    final days = groupAuditByDay([
      _row(createdAt: at(DateTime(2026, 7, 9, 14, 20))),
      _row(createdAt: at(DateTime(2026, 7, 9, 0, 5))),
      _row(createdAt: at(DateTime(2026, 7, 8, 23, 59))),
      _row(createdAt: at(DateTime(2026, 7, 1, 8))),
    ], now: DateTime(2026, 7, 9, 15));
    expect([for (final d in days) d.title], ['今天', '昨天', '7 月 1 日（三）']);
    expect(
      [
        for (final d in days)
          for (final (_, t) in d.rows) t,
      ],
      ['14:20', '00:05', '23:59', '08:00'],
    );
  });
}
