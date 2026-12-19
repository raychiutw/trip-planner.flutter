import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// 照 api 帳本語意運作的假伺服器（PUT 依 id 冪等建立、PATCH／DELETE 比對版本），
/// 可切換離線，讓離線佇列的重播走完整的 ApiClient。
class FakeLedgerServer implements HttpClientAdapter {
  FakeLedgerServer({
    this.tripId = 't',
    List<Map<String, dynamic>>? members,
    List<Map<String, dynamic>>? expenses,
    List<Map<String, dynamic>>? repayments,
    this.canWrite = true,
  }) : members = members ?? [],
       expenses = expenses ?? [],
       repayments = repayments ?? [];

  final String tripId;
  final List<Map<String, dynamic>> members;
  final List<Map<String, dynamic>> expenses;
  final List<Map<String, dynamic>> repayments;
  List<String> allowedCurrencies = ['JPY', 'TWD'];
  String? settlementCurrency;
  Map<String, String> rates = {};
  bool canWrite;
  bool online = true;
  final List<String> requests = [];

  Map<String, dynamic> ledgerJson() => {
    'tripId': tripId,
    'settings': {
      'tripId': tripId,
      'homeCurrency': 'TWD',
      'travelCurrencies': ['JPY'],
      'settlementCurrency': settlementCurrency,
      'rates': {...rates},
      'version': 1,
    },
    'members': [
      for (final m in members) {...m},
    ],
    'expenses': [
      for (final e in expenses) {...e},
    ],
    'repayments': [
      for (final r in repayments) {...r},
    ],
    'myMemberId': members.isEmpty ? null : members.first['id'],
    'canWrite': canWrite,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.split('?').first;
    requests.add('${options.method} $path');
    if (!online) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    if (options.method == 'GET' && path == '/currencies') {
      return _json(200, {
        'items': [
          {'code': 'JPY', 'name': '日圓', 'decimals': 0},
          {'code': 'TWD', 'name': '新台幣', 'decimals': 0},
        ],
      });
    }
    if (options.method == 'GET' && path == '/trips/$tripId/ledger') {
      return _json(200, ledgerJson());
    }
    final m = RegExp(
      '^/trips/$tripId/(expenses|expense-members|repayments)/([^/]+)\$',
    ).firstMatch(path);
    if (m == null) return _json(404, _error('DATA_NOT_FOUND'));
    final rows = switch (m.group(1)) {
      'expenses' => expenses,
      'repayments' => repayments,
      _ => members,
    };
    final id = m.group(2)!;
    final index = rows.indexWhere((r) => r['id'] == id);
    final body = (options.data as Map?)?.cast<String, dynamic>() ?? {};
    final currency = body['currency'];
    if (currency is String && !allowedCurrencies.contains(currency)) {
      return _json(400, {
        'error': {
          'code': 'EXPENSE_INVALID',
          'message': 'EXPENSE_INVALID',
          'reason': 'CURRENCY_NOT_ALLOWED',
        },
      });
    }
    switch (options.method) {
      case 'PUT':
        if (index >= 0) return _json(200, rows[index]);
        final row = {...body, 'id': id, 'version': 1};
        rows.add(row);
        return _json(201, row);
      case 'PATCH':
        if (index < 0) return _json(404, _error('DATA_NOT_FOUND'));
        final row = rows[index];
        if (body['expectedVersion'] != row['version']) {
          return _json(409, _error('STALE_ENTRY', current: row));
        }
        final next = {
          ...row,
          for (final e in body.entries)
            if (e.key != 'expectedVersion') e.key: e.value,
          'version': (row['version'] as int) + 1,
        };
        rows[index] = next;
        return _json(200, next);
      case 'DELETE':
        if (index < 0) return _json(404, _error('DATA_NOT_FOUND'));
        final expected = int.tryParse(
          '${options.queryParameters['expectedVersion']}',
        );
        if (expected != rows[index]['version']) {
          return _json(409, _error('STALE_ENTRY', current: rows[index]));
        }
        rows.removeAt(index);
        return _json(200, {'id': id, 'deleted': true});
    }
    return _json(405, _error('DATA_VALIDATION'));
  }

  Map<String, dynamic> _error(String code, {Map<String, dynamic>? current}) => {
    'error': {'code': code, 'message': code, 'current': ?current},
  };

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}
