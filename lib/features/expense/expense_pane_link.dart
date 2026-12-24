/// 支出明細與結算：iPad 開在帳本右邊的欄，手機開整頁；直接連結也照這個規則。
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../app/right_pane.dart';
import '../../app/trip_pane_link.dart' show tripPaneFullPage;
import 'expense_detail_screen.dart';
import 'expense_settlement_screen.dart';
import 'expense_widgets.dart';

/// 要開在右欄的內容；[expenseId] 是 null 時是結算。
typedef ExpensePaneRequest = ({String? expenseId});

ExpensePaneRequest? expensePaneFromQuery(Uri uri) {
  final expenseId = uri.queryParameters['expense'];
  if (expenseId != null && expenseId.isNotEmpty) return (expenseId: expenseId);
  return uri.queryParameters['pane'] == 'settlement' ? (expenseId: null) : null;
}

/// 整頁直接連結在有右欄的寬度改到帳本；手機寬度回 null。
String? expensePaneRedirect(BuildContext context, Map<String, String> params) {
  if (!hasRightPaneWidth(context)) return null;
  final expenseId = params['expenseId'];
  return Uri(
    path: '/expense',
    queryParameters: {
      'tripId': params['tripId']!,
      if (expenseId == null) 'pane': 'settlement' else 'expense': expenseId,
    },
  ).toString();
}

/// 右欄裡支出明細（[expenseId]）或結算的識別。
Object expensePaneId(String tripId, String? expenseId) =>
    ('expense', tripId, expenseId);

/// 打開支出明細（[expenseId]）或結算。
Future<void> openExpensePane(
  BuildContext context,
  String tripId, {
  String? expenseId,
}) async {
  final opened = await AppRightPane.open(
    context,
    id: expensePaneId(tripId, expenseId),
    builder: (_) => expenseId == null
        ? ExpenseSettlementScreen(tripId: tripId)
        : ExpenseDetailScreen(tripId: tripId, expenseId: expenseId),
  );
  if (opened || !context.mounted) return;
  unawaited(
    context.push<void>(
      expenseId == null
          ? expenseSettlementLocation(tripId)
          : expenseDetailLocation(tripId, expenseId),
      extra: tripPaneFullPage,
    ),
  );
}
