/// 變更密碼:已登入、知道目前密碼 → POST /account/password → 回上一頁。
///
/// 成功後後端會登出其他裝置、保留這台。密碼只存在表單控制項與送出當下的請求,
/// 不寫入任何儲存(ADR-0014 對 App 內密碼表單的例外:只用來改密碼,不用來登入)。
/// 與「忘記密碼」(寄信重設)是兩件事。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_form_page.dart';
import '../../../app/error_message.dart';
import '../../../ui/tp_form.dart';

/// 與後端 `MIN_PASSWORD_LEN` 一致。
const _minPasswordLength = 8;

const _rateLimitedCode = 'CHANGE_PASSWORD_RATE_LIMITED';

/// server 變更密碼錯誤碼 → 文案（單一來源；限流用 [rateLimitMessage]）。
///
/// `CHANGE_PASSWORD_TOO_SHORT`／`_SAME` 刻意不列：本地已在送出前擋下同樣的規則
/// （[_ChangePasswordScreenState._localError]），server 若仍回這兩個碼，
/// 由 [userFacingApiError] 採 server 給的繁中說明，沒有繁中才落到通用文案。
const _errorMessageByCode = {
  'CHANGE_PASSWORD_CURRENT_INVALID': '目前密碼不正確',
  'CHANGE_PASSWORD_NO_PASSWORD': '此帳號沒有設定密碼',
};

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _nextFocus = FocusNode();
  bool _obscureNext = true;
  bool _showLocalError = false;
  bool _submitting = false;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _current.addListener(_rebuild);
    _next.addListener(_rebuild);
    _nextFocus.addListener(() {
      if (!_nextFocus.hasFocus && _next.text.isNotEmpty) {
        setState(() => _showLocalError = true);
      }
    });
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _nextFocus.dispose();
    super.dispose();
  }

  void _rebuild() => setState(() => _error = null);

  /// 本地規則(過短、與目前相同)的提示:離開新密碼欄位後、或按主要動作後才顯示,打字中不跳錯。
  /// 之後(已顯示過)隨輸入即時更新,改對就消失。與 web 版同一套時機(HIG:輸入完成前不打斷)。
  String? get _nextError => _showLocalError ? _localError : null;

  /// 新密碼欄位的規則檢查;空白時不提示(還沒開始填)。
  String? get _localError {
    final value = _next.text;
    if (value.isEmpty) return null;
    if (value.length < _minPasswordLength) {
      return '新密碼至少 $_minPasswordLength 字元';
    }
    if (value == _current.text) return '新密碼不能和目前密碼相同';
    return null;
  }

  /// 主要動作只在「任一欄空白或送出中」停用;內容不合法時仍可按,按了才看到原因。
  bool get _canSubmit =>
      !_submitting && _current.text.isNotEmpty && _next.text.isNotEmpty;

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (_localError != null) {
      setState(() => _showLocalError = true);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(accountRepositoryProvider)
          .changePassword(
            currentPassword: _current.text,
            newPassword: _next.text,
          );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error is ApiError && error.code == _rateLimitedCode
            ? rateLimitMessage(error)
            : userFacingApiError(
                error,
                fallback: '無法變更密碼，請稍後再試',
                byCode: _errorMessageByCode,
              );
      });
      return;
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    showAppNotice(context, '密碼已更新，其他裝置已登出');
    final navigator = Navigator.of(context);
    setState(() {
      _submitting = false;
      _done = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AppFormPage(
      title: '變更密碼',
      hasChanges: !_done && (_current.text.isNotEmpty || _next.text.isNotEmpty),
      busy: _submitting,
      error: _error,
      action: AppFormAction(
        key: const ValueKey('change-password-submit'),
        label: '變更',
        busyLabel: '變更中',
        onPressed: _canSubmit ? _submit : null,
      ),
      children: [
        AutofillGroup(
          child: TpFormSection(
            footer: '新密碼至少 $_minPasswordLength 字元。變更後其他裝置會登出，這台維持登入。',
            error: _nextError,
            children: [
              TpFormTextField(
                fieldKey: const ValueKey('change-password-current'),
                controller: _current,
                label: '目前密碼',
                obscureText: true,
                enabled: !_submitting,
                autofocus: true,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.password],
              ),
              TpFormTextField(
                fieldKey: const ValueKey('change-password-new'),
                controller: _next,
                focusNode: _nextFocus,
                label: '新密碼',
                obscureText: _obscureNext,
                enabled: !_submitting,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                onSubmitted: (_) => _submit(),
                trailing: IconButton(
                  key: const ValueKey('change-password-visibility-toggle'),
                  tooltip: _obscureNext ? '顯示密碼' : '隱藏密碼',
                  icon: Icon(
                    _obscureNext
                        ? CupertinoIcons.eye
                        : CupertinoIcons.eye_slash,
                  ),
                  onPressed: () => setState(() => _obscureNext = !_obscureNext),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
