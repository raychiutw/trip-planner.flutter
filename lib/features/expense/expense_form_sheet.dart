/// 記支出的 sheet（iOS 分組清單樣式，原型 A）：新增是「取消／新增支出／加入」，編輯是「完成」。
/// 金額大字置中、幣別在正下方；名稱、付款人、分攤（推進下一頁）、日期、分類、備註是標準列。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../models/expense_draft.dart';
import '../../models/expense_ledger.dart';
import '../../models/split_core.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_large_content_viewer.dart';
import '../../ui/tp_segmented_control.dart';
import '../../ui/tp_settings_group.dart';
import '../trips/trip_currencies.dart';
import '../../app/my_trips.dart';
import 'expense_date_calendar.dart';
import 'expense_providers.dart';
import 'thousands_formatter.dart';
import 'expense_widgets.dart';
import '../../theme/button_styles.dart';

/// [expense] 有值是編輯；[copyFrom] 有值是以那筆為底新增一筆；[correction] 是被拒絕的
/// 支出（id 與送出內容），套在 [expense]（沒有就是新增）上修正，成功後呼叫 [onSubmitted]。
Future<void> showExpenseFormSheet(
  BuildContext context, {
  required ExpenseLedger ledger,
  LedgerExpense? expense,
  LedgerExpense? copyFrom,
  ({String id, Map<String, dynamic> body})? correction,
  Future<void> Function()? onSubmitted,
}) async {
  final controller = AppSheetFormController();
  try {
    await showAppFormSheet(
      context,
      title: correction != null
          ? '修正支出'
          : expense == null
          ? '新增支出'
          : '編輯支出',
      submitLabel: correction != null
          ? '送出'
          : expense == null
          ? '加入'
          : '完成',
      submitKey: const ValueKey('expense-form-submit'),
      cancelKey: const ValueKey('expense-form-cancel'),
      controller: controller,
      builder: (_) => ExpenseForm(
        ledger: ledger,
        expense: expense,
        copyFrom: copyFrom,
        correction: correction,
        onSubmitted: onSubmitted,
        formController: controller,
      ),
    );
  } finally {
    controller.dispose();
  }
}

class ExpenseForm extends ConsumerStatefulWidget {
  const ExpenseForm({
    super.key,
    required this.ledger,
    required this.formController,
    this.expense,
    this.copyFrom,
    this.correction,
    this.onSubmitted,
  });

  final ExpenseLedger ledger;
  final LedgerExpense? expense;
  final LedgerExpense? copyFrom;
  final ({String id, Map<String, dynamic> body})? correction;
  final Future<void> Function()? onSubmitted;
  final AppSheetFormController formController;

  @override
  ConsumerState<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<ExpenseForm> {
  late ExpenseDraft _draft;
  late final ExpenseDraft _initial;
  late final TextEditingController _amount;
  late final TextEditingController _title;
  late final TextEditingController _note;
  final Map<String, TextEditingController> _values = {};
  final _amountFocus = FocusNode();
  final _titleFocus = FocusNode();
  final _noteFocus = FocusNode();
  final _scroll = ScrollController();

  /// 按過「加入」才標出缺漏欄位，使用者還沒操作前不滿版紅字。
  bool _triedSubmit = false;
  bool _splitOpen = false;

  ExpenseLedger get ledger => widget.ledger;
  List<Currency> get _currencies => ref.read(expenseCurrenciesProvider);

  @override
  void initState() {
    super.initState();
    final source = widget.expense ?? widget.copyFrom;
    final currencies = _currencies;
    if (source == null) {
      _draft = newExpenseDraft(
        ledger,
        id: newClientId(),
        today: _defaultDate(),
      );
    } else {
      final from = draftFromExpense(source, ledger, currencies);
      _draft = widget.expense != null
          ? from
          : ExpenseDraft(
              id: newClientId(),
              amount: from.amount,
              currency: from.currency,
              payerId: from.payerId,
              splitMethod: from.splitMethod,
              rows: from.rows,
              title: from.title,
              date: _defaultDate(),
              category: from.category,
              note: from.note,
            );
    }
    _initial = _draft;
    final correction = widget.correction;
    if (correction != null) {
      _draft = draftFromExpense(
        correctedExpense(correction.id, correction.body, widget.expense),
        ledger,
        currencies,
      );
    }
    _amount = TextEditingController(
      text: ThousandsSeparatorFormatter.format(_draft.amount),
    );
    _title = TextEditingController(text: _draft.title);
    _note = TextEditingController(text: _draft.note);
    _syncValueControllers();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.formController.attach(_submit);
      // 新增時直接聚焦金額、跳出數字鍵盤（編輯既有支出不自動聚焦）。
      if (widget.expense == null && widget.correction == null) {
        _amountFocus.requestFocus();
      }
      widget.formController.onBlockedSubmit = () {
        if (mounted) setState(() => _triedSubmit = true);
      };
      _syncFormState();
    });
  }

  String _defaultDate() {
    final trip = switch (ref.read(myTripsProvider)) {
      AsyncData(:final value) =>
        value.where((t) => t.tripId == ledger.tripId).firstOrNull,
      _ => null,
    };
    return defaultExpenseDate(
      DateTime.now(),
      startDate: trip?.startDate,
      endDate: trip?.endDate,
    );
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    _titleFocus.dispose();
    _noteFocus.dispose();
    _scroll.dispose();
    _amount.dispose();
    _title.dispose();
    _note.dispose();
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _valueOf(DraftRow row) => switch (_draft.splitMethod) {
    SplitMethod.exact => row.exact,
    SplitMethod.percent => row.percent,
    SplitMethod.equal || SplitMethod.shares => row.shares,
  };

  void _syncValueControllers() {
    for (final row in _draft.rows) {
      final text = _valueOf(row);
      final c = _values.putIfAbsent(row.memberId, TextEditingController.new);
      if (c.text != text) c.text = text;
    }
  }

  DraftEvaluation get _evaluation =>
      evaluateDraft(_draft, ledger, ref.read(expenseCurrenciesProvider));

  void _update(ExpenseDraft next) {
    setState(() => _draft = next);
    _syncFormState();
  }

  void _syncFormState() {
    widget.formController.update(
      dirty: !_sameDraft(_draft, _initial),
      canSubmit: _canSubmit,
    );
  }

  /// 草稿評估過關，加上 App 表單層的「名稱必填」。
  bool get _canSubmit =>
      _evaluation.expense != null && _draft.title.trim().isNotEmpty;

  String get _sheetTitle => widget.correction != null
      ? '修正支出'
      : widget.expense == null
      ? '新增支出'
      : '編輯支出';

  bool _sameDraft(ExpenseDraft a, ExpenseDraft b) {
    final currencies = _currencies;
    final ea = evaluateDraft(a, ledger, currencies).expense;
    final eb = evaluateDraft(b, ledger, currencies).expense;
    if (ea == null || eb == null) {
      return a.amount == b.amount &&
          a.title == b.title &&
          a.note == b.note &&
          a.splitMethod == b.splitMethod;
    }
    return changedFields(expenseBody(a, ea), expenseBody(b, eb)).isEmpty;
  }

  Future<bool> _submit() async {
    final evaluated = _evaluation.expense;
    if (evaluated == null || !_canSubmit) return false;
    final body = expenseBody(_draft, evaluated);
    final existing = widget.expense;
    final LedgerOp op;
    if (existing == null) {
      op = LedgerOp.put(LedgerCollection.expenses, _draft.id, body);
    } else {
      final original = expenseBody(_initial, existing.core);
      final changed = changedFields(original, body);
      if (changed.isEmpty) {
        await widget.onSubmitted?.call();
        return true;
      }
      op = LedgerOp.patch(
        LedgerCollection.expenses,
        existing.id,
        existing.version,
        changed,
      );
    }
    try {
      await submitLedgerOp(ref, ledger.tripId, op);
      await widget.onSubmitted?.call();
      return true;
    } on Exception catch (error) {
      if (mounted) showAppError(context, ledgerWriteErrorMessage(error));
      return false;
    }
  }

  void _setMethod(SplitMethod method) {
    setState(() => _draft = _draft.copyWith(splitMethod: method));
    _syncValueControllers();
    _syncFormState();
  }

  void _setRow(String memberId, DraftRow Function(DraftRow) change) {
    _update(
      _draft.copyWith(
        rows: [
          for (final r in _draft.rows) r.memberId == memberId ? change(r) : r,
        ],
      ),
    );
  }

  void _setRowValue(String memberId, String text) => _setRow(
    memberId,
    (r) => switch (_draft.splitMethod) {
      SplitMethod.exact => r.copyWith(exact: text),
      SplitMethod.percent => r.copyWith(percent: text),
      SplitMethod.equal || SplitMethod.shares => r.copyWith(shares: text),
    },
  );

  /// 月曆 popover：選了日期就關閉；行程期間寫在下方說明。
  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_draft.date) ?? DateTime.now();
    final trip = switch (ref.read(myTripsProvider)) {
      AsyncData(:final value) =>
        value.where((t) => t.tripId == ledger.tripId).firstOrNull,
      _ => null,
    };
    final start = DateTime.tryParse(trip?.startDate ?? '');
    final end = DateTime.tryParse(trip?.endDate ?? '');
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (dialogContext) => Dialog(
        key: const ValueKey('expense-date-popover'),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(TpSpacing.s3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExpenseDateCalendar(
                  selected: current,
                  tripStart: start,
                  tripEnd: end,
                  onPicked: (value) => Navigator.of(dialogContext).pop(value),
                ),
                if (start != null && end != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TpSpacing.s2,
                    ),
                    child: Text(
                      '行程期間：${start.month}月${start.day}日–${end.month}月${end.day}日',
                      style: Theme.of(dialogContext).textTheme.bodySmall
                          ?.copyWith(
                            color: Theme.of(
                              dialogContext,
                            ).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null) _update(_draft.copyWith(date: todayIso(picked)));
  }

  void _openSplit() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _splitOpen = true);
    widget.formController.headerOverride = TpSheetHeader(
      title: '分攤',
      leading: TpLargeContentViewer(
        label: _sheetTitle,
        icon: CupertinoIcons.chevron_back,
        onActivate: _closeSplit,
        child: TextButton.icon(
          key: const ValueKey('expense-split-back'),
          style:
              tpButtonStyle(
                Theme.of(context),
                size: TpButtonSize.capsule,
                role: TpButtonRole.plain,
              ).copyWith(
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.only(right: TpSpacing.s2),
                ),
              ),
          onPressed: _closeSplit,
          icon: const Icon(CupertinoIcons.chevron_back, size: 20),
          label: Text(_sheetTitle, maxLines: 1),
        ),
      ),
    );
  }

  void _closeSplit() {
    setState(() => _splitOpen = false);
    widget.formController.headerOverride = null;
  }

  String _memberLabel(LedgerMember m) =>
      m.id == ledger.myMemberId ? '${m.name}（你）' : m.name;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Offstage(offstage: _splitOpen, child: _buildForm(context)),
              if (_splitOpen) _buildSplitPage(context),
            ],
          ),
        ),
        if (keyboard > 0)
          _KeyboardDoneBar(
            onDone: () => FocusManager.instance.primaryFocus?.unfocus(),
          ),
        SizedBox(height: keyboard),
      ],
    );
  }

  Widget _buildForm(BuildContext context) {
    final theme = Theme.of(context);
    final currencyOptions = ref.watch(expenseCurrencyOptionsProvider);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final evaluation = evaluateDraft(_draft, ledger, currencies);
    final members = visibleMembers(ledger);
    final large = isLargeTextScale(context);
    final scheme = theme.colorScheme;
    final showNameError = _triedSubmit && _draft.title.trim().isEmpty;
    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s8,
      ),
      children: [
        // 金額：大字置中，沒輸入時是灰色「輸入金額」；先輸入金額、再選幣別。
        Padding(
          padding: const EdgeInsets.only(top: TpSpacing.s4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 空白時的「輸入金額」放在欄位左邊，游標在它後面，不會畫進字中間。
                  if (_amount.text.isEmpty)
                    Flexible(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _amountFocus.requestFocus,
                        child: ExcludeSemantics(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: TpSpacing.tapMin,
                            ),
                            child: Center(
                              widthFactor: 1,
                              child: Text(
                                '輸入金額',
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Flexible(
                    key: const ValueKey('expense-amount-slot'),
                    flex: _amount.text.isEmpty ? 0 : 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: TpSpacing.tapMin,
                      ),
                      child: IntrinsicWidth(
                        child: Semantics(
                          hint: '輸入金額',
                          child: TextField(
                            key: const ValueKey('expense-amount-field'),
                            controller: _amount,
                            focusNode: _amountFocus,
                            textAlign: TextAlign.start,
                            maxLines: 1,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: const [
                              ThousandsSeparatorFormatter(),
                            ],
                            style: theme.textTheme.displayMedium?.copyWith(
                              fontSize: 52,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            cursorColor: scheme.primary,
                            decoration: _plainDecoration(''),
                            onChanged: (v) => _update(
                              _draft.copyWith(
                                amount: ThousandsSeparatorFormatter.stripped(v),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: TpSpacing.s1),
        Center(
          child: _CurrencyPill(
            key: const ValueKey('expense-currency-button'),
            value: _draft.currency,
            options: {
              for (final code in allowedCurrencies(ledger))
                code: currencyLabel(code, currencyOptions),
            },
            onChanged: (code) => _update(_draft.copyWith(currency: code)),
          ),
        ),
        const ExpenseCurrencyOptionsStatus(),
        const SizedBox(height: TpSpacing.s5),
        TpGroupedSurface(
          children: [
            _TitleRow(
              controller: _title,
              focusNode: _titleFocus,
              large: large,
              onChanged: (v) => _update(_draft.copyWith(title: v)),
            ),
          ],
        ),
        if (showNameError)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TpSpacing.s4,
              TpSpacing.s1,
              TpSpacing.s4,
              0,
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(
                '請輸入名稱',
                key: const ValueKey('expense-title-error'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
          ),
        const SizedBox(height: TpSpacing.s5),
        TpGroupedSurface(
          children: [
            ExpensePopRow(
              title: '付款人',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('expense-payer-button'),
                tooltip: '付款人',
                muted: true,
                value: _draft.payerId,
                options: {for (final m in members) m.id: _memberLabel(m)},
                onChanged: (id) => _update(_draft.copyWith(payerId: id)),
              ),
            ),
            _SplitSummaryRow(
              draft: _draft,
              evaluation: evaluation,
              onTap: _openSplit,
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s5),
        TpGroupedSurface(
          children: [
            ExpensePopRow(
              title: '日期',
              child: ExpenseCompactDateButton(
                label: _draft.date.isEmpty ? '請選日期' : _dateText(_draft.date),
                onPressed: _pickDate,
              ),
            ),
            ExpensePopRow(
              title: '分類',
              child: ExpensePopUpButton<ExpenseCategory?>(
                key: const ValueKey('expense-category-button'),
                tooltip: '分類',
                muted: true,
                value: _draft.category,
                options: {
                  null: '未分類',
                  for (final c in ExpenseCategory.values) c: c.label,
                },
                dividerBefore: {ExpenseCategory.values.first},
                onChanged: (v) => _update(_draft.withCategory(v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: TpSpacing.s5),
        Padding(
          padding: const EdgeInsets.only(left: TpSpacing.s4, bottom: 6),
          child: Text(
            '備註',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        TpGroupedSurface(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 88),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TpSpacing.s4,
                  vertical: TpSpacing.s3,
                ),
                child: TextField(
                  key: const ValueKey('expense-note-field'),
                  controller: _note,
                  focusNode: _noteFocus,
                  minLines: 3,
                  maxLines: 6,
                  style: theme.textTheme.bodyLarge,
                  scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
                  decoration: _plainDecoration('選填'),
                  onChanged: (v) => _update(_draft.copyWith(note: v)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 分攤推進頁：分段控制切換方式，每人一列，底部是合計。
  Widget _buildSplitPage(BuildContext context) {
    final theme = Theme.of(context);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final evaluation = evaluateDraft(_draft, ledger, currencies);
    final members = visibleMembers(ledger);
    final (footText, footOk) = _splitFooter(_draft, evaluation, currencies);
    final hint = switch (_draft.splitMethod) {
      SplitMethod.equal => '勾選要分攤的人，金額平均分配',
      SplitMethod.exact => '輸入每人負擔的金額，合計要等於總額',
      SplitMethod.percent => '輸入每人負擔的比例，合計要等於 100%',
      SplitMethod.shares => '依份數分配，例如大人 2 份、小孩 1 份',
    };
    return ListView(
      key: const ValueKey('expense-split-page'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        TpSpacing.s8,
      ),
      children: [
        TpSegmentedControl<SplitMethod>(
          value: _draft.splitMethod,
          options: _splitMethodLabels,
          onChanged: _setMethod,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s3,
            TpSpacing.s4,
            TpSpacing.s2,
          ),
          child: Text(
            hint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        TpGroupedSurface(
          children: [
            for (final row in _draft.rows)
              _SplitRow(
                label: () {
                  final m = members.where((m) => m.id == row.memberId);
                  return m.isEmpty
                      ? memberName(ledger, row.memberId)
                      : _memberLabel(m.first);
                }(),
                row: row,
                method: _draft.splitMethod,
                controller: _values[row.memberId]!,
                preview: evaluation.preview[row.memberId],
                currency: _draft.currency,
                currencies: currencies,
                onIncluded: (v) =>
                    _setRow(row.memberId, (r) => r.copyWith(included: v)),
                onValue: (v) => _setRowValue(row.memberId, v),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s2,
            TpSpacing.s4,
            0,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                footOk
                    ? CupertinoIcons.checkmark_circle
                    : CupertinoIcons.exclamationmark_circle_fill,
                size: 16,
                color: footOk
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.error,
              ),
              const SizedBox(width: TpSpacing.s2),
              Expanded(
                child: Text(
                  footText,
                  key: const ValueKey('expense-split-footer'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: footOk ? null : theme.colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _dateText(String iso) {
    final d = DateTime.parse(iso);
    return '${d.year}年${d.month}月${d.day}日';
  }
}

/// 列內行內輸入用：不要外框、不要填色（iOS 分組清單的輸入列沒有輸入框）。
/// App 主題的 `inputDecorationTheme` 預設有外框與填色，這裡逐項關掉。
InputDecoration _plainDecoration(String hint, {TextStyle? hintStyle}) =>
    InputDecoration(
      hintText: hint,
      hintStyle: hintStyle,
      isCollapsed: true,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      contentPadding: EdgeInsets.zero,
    );

/// 金額正下方的幣別膠囊，點開是 pull-down 選單（旅行幣別排前面）。
class _CurrencyPill extends StatelessWidget {
  const _CurrencyPill({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return TpMoreMenuButton<String>(
      tooltip: '幣別',
      onSelected: onChanged,
      items: [
        for (final MapEntry(:key, value: label) in options.entries)
          TpActionItem(value: key, label: label, selected: key == value),
      ],
      triggerBuilder: (context, onPressed) => InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(TpRadius.pill),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TpSpacing.s3,
                vertical: TpSpacing.s2,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(TpRadius.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      options[value] ?? value,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: TpSpacing.s1),
                  Icon(CupertinoIcons.chevron_down, size: 12, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.controller,
    required this.focusNode,
    required this.large,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool large;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final field = TextField(
      key: const ValueKey('expense-title-field'),
      controller: controller,
      focusNode: focusNode,
      style: theme.textTheme.bodyLarge,
      textInputAction: TextInputAction.next,
      decoration: _plainDecoration('必填，例如：午餐'),
      onChanged: onChanged,
    );
    final label = Text('名稱', style: theme.textTheme.bodyLarge);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s4,
          vertical: TpSpacing.s3,
        ),
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  const SizedBox(height: TpSpacing.s1),
                  field,
                ],
              )
            : Row(
                children: [
                  SizedBox(width: 72, child: label),
                  Expanded(child: field),
                ],
              ),
      ),
    );
  }
}

/// 表單裡的「分攤」列：目前方式與人數，點了推進分攤頁；金額或比例對不上時標紅。
class _SplitSummaryRow extends StatelessWidget {
  const _SplitSummaryRow({
    required this.draft,
    required this.evaluation,
    required this.onTap,
  });

  final ExpenseDraft draft;
  final DraftEvaluation evaluation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final included = draft.rows.where((r) => r.included).length;
    final mismatch =
        (draft.splitMethod == SplitMethod.exact ||
            draft.splitMethod == SplitMethod.percent) &&
        (evaluation.remaining ?? 0) != 0;
    final text = switch (draft.splitMethod) {
      SplitMethod.equal => '$included 人均分',
      SplitMethod.exact when mismatch => '指定金額・合計不符',
      SplitMethod.percent when mismatch => '依比例・合計不符',
      final m => m.summary,
    };
    if (isLargeTextScale(context)) {
      return TpSettingsRow(
        key: const ValueKey('expense-split-row'),
        title: '分攤',
        value: text,
        valueColor: mismatch ? theme.colorScheme.error : null,
        onTap: onTap,
      );
    }
    return TpSettingsRow(
      key: const ValueKey('expense-split-row'),
      title: '分攤',
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: mismatch
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: TpSpacing.s1),
          Icon(
            CupertinoIcons.chevron_forward,
            size: 16,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// 鍵盤上方的「完成」工具列。
class _KeyboardDoneBar extends StatelessWidget {
  const _KeyboardDoneBar({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      child: SizedBox(
        height: TpSpacing.tapMin,
        child: Align(
          alignment: Alignment.centerRight,
          child: TpLargeContentViewer(
            label: '完成',
            onActivate: onDone,
            child: TextButton(
              key: const ValueKey('expense-keyboard-done'),
              onPressed: onDone,
              child: const Text('完成'),
            ),
          ),
        ),
      ),
    );
  }
}

class _SplitRow extends StatelessWidget {
  const _SplitRow({
    required this.label,
    required this.row,
    required this.method,
    required this.controller,
    required this.preview,
    required this.currency,
    required this.currencies,
    required this.onIncluded,
    required this.onValue,
  });

  final String label;
  final DraftRow row;
  final SplitMethod method;
  final TextEditingController controller;
  final int? preview;
  final String currency;
  final List<Currency> currencies;
  final ValueChanged<bool> onIncluded;
  final ValueChanged<String> onValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final large = isLargeTextScale(context);
    final previewText = Text(
      !row.included
          ? '不參與'
          : preview == null
          ? '—'
          : formatMoney(preview!, currency, currencies),
      style: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final Widget? control = !row.included
        ? null
        : switch (method) {
            SplitMethod.equal => Icon(
              CupertinoIcons.checkmark,
              size: 20,
              color: scheme.primary,
              semanticLabel: '已選',
            ),
            SplitMethod.shares => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${int.tryParse(row.shares) ?? 1} 份',
                  style: theme.textTheme.bodyLarge,
                ),
                ExpenseSharesStepper(
                  value: int.tryParse(row.shares) ?? 1,
                  onChanged: (n) => onValue('$n'),
                  minusKey: ValueKey('expense-shares-minus-${row.memberId}'),
                  plusKey: ValueKey('expense-shares-plus-${row.memberId}'),
                ),
              ],
            ),
            SplitMethod.exact || SplitMethod.percent => Container(
              width: 112,
              padding: const EdgeInsets.symmetric(
                horizontal: TpSpacing.s3,
                vertical: TpSpacing.s2,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(TpRadius.md),
              ),
              child: TextField(
                key: ValueKey('expense-split-value-${row.memberId}'),
                controller: controller,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: theme.textTheme.bodyLarge,
                decoration: _plainDecoration(
                  method == SplitMethod.percent ? '0 %' : '0',
                ),
                onChanged: onValue,
              ),
            ),
          };
    // 均分時點名字排除；其他方式只有「不參與」的人點了才加回來。
    final toggleable = method == SplitMethod.equal || !row.included;
    final name = Opacity(
      opacity: method == SplitMethod.equal && !row.included ? 0.5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodyLarge),
          previewText,
        ],
      ),
    );
    final nameArea = Semantics(
      container: true,
      button: toggleable,
      checked: method == SplitMethod.equal ? row.included : null,
      child: InkWell(
        onTap: toggleable ? () => onIncluded(!row.included) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: 52,
            minWidth: TpSpacing.tapMin,
          ),
          child: Align(alignment: Alignment.centerLeft, child: name),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                nameArea,
                if (control != null)
                  Align(alignment: Alignment.centerRight, child: control),
              ],
            )
          : Row(
              children: [
                Expanded(child: nameArea),
                const SizedBox(width: TpSpacing.s2),
                ?control,
              ],
            ),
    );
  }
}

String _percentText(int basis) {
  final whole = basis.abs() ~/ 100;
  final frac = basis.abs() % 100;
  return frac == 0 ? '$whole%' : '$whole.${'$frac'.padLeft(2, '0')}%';
}

/// 分攤頁底部的合計說明；第二個值為 false 時標紅，表示現在不能加入。
(String, bool) _splitFooter(
  ExpenseDraft draft,
  DraftEvaluation evaluation,
  List<Currency> currencies,
) {
  final included = draft.rows.where((r) => r.included).length;
  final remaining = evaluation.remaining ?? 0;
  String money(int n) => formatMoney(n, draft.currency, currencies);
  return switch (draft.splitMethod) {
    SplitMethod.exact when remaining > 0 => (
      '還差 ${money(remaining)} 未分配',
      false,
    ),
    SplitMethod.exact when remaining < 0 => ('超出 ${money(-remaining)}', false),
    SplitMethod.percent when remaining > 0 => (
      '還差 ${_percentText(remaining)} 未分配',
      false,
    ),
    SplitMethod.percent when remaining < 0 => (
      '超出 ${_percentText(remaining)}',
      false,
    ),
    SplitMethod.exact => (
      '合計 ${money(evaluation.expense?.amount.toInt() ?? 0)}',
      true,
    ),
    SplitMethod.percent => ('合計 100%', true),
    SplitMethod.shares => (
      '共 ${draft.rows.where((r) => r.included).fold<int>(0, (t, r) => t + (int.tryParse(r.shares) ?? 0))} 份',
      true,
    ),
    SplitMethod.equal => () {
      final amounts = {
        for (final r in draft.rows)
          if (r.included && evaluation.preview[r.memberId] != null)
            evaluation.preview[r.memberId]!,
      };
      return (
        amounts.length == 1
            ? '$included 人均分，每人 ${money(amounts.single)}'
            : '$included 人均分',
        true,
      );
    }(),
  };
}

final _splitMethodLabels = {for (final m in SplitMethod.values) m: m.label};
