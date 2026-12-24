/// 移除其他裝置的登入前驗證身分：先用生物辨識，不能用或沒通過才輸入帳號密碼。
///
/// 密碼只存在輸入框與送出當下的請求，每次送出後清掉；驗證沒通過就不送撤銷。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_error.dart';
import '../../app/adaptive.dart';
import '../../app/app_lock.dart';
import '../../app/biometric_login.dart' show foregroundWaiterProvider;
import '../../app/error_message.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_dialog.dart';
import '../offline/offline_sync.dart';
import 'password_confirm_field.dart';

const revokeOfflineMessage = '目前離線，連線後才能登出裝置。';

enum SessionRevokeOutcome { revoked, cancelled, setPassword }

/// 送出撤銷；用生物辨識驗證過時 password 是 null。
typedef SessionRevokeRequest = Future<void> Function(String? password);

/// 驗證通過才呼叫 [revoke]。生物辨識通過後的送出失敗會丟出，由畫面顯示；
/// 密碼的失敗留在輸入畫面。[onVerified] 在生物辨識通過、送出之前呼叫。
Future<SessionRevokeOutcome> verifyAndRevokeSessions(
  BuildContext context,
  WidgetRef ref, {
  required String target,
  required String confirmLabel,
  required String failureMessage,
  required SessionRevokeRequest revoke,
  required VoidCallback onVerified,
}) async {
  final authenticator = ref.read(biometricAuthenticatorProvider);
  final waitForeground = ref.read(foregroundWaiterProvider);
  final kind = await authenticator.availableKind();
  Future<BiometricOutcome> verify() => authenticator.authenticate(
    reason: '確認是你本人，才能登出$target',
    biometricOnly: true,
  );

  if (kind.hasBiometric) {
    var outcome = await verify();
    if (outcome == BiometricOutcome.interrupted) {
      await waitForeground();
      if (!context.mounted) return SessionRevokeOutcome.cancelled;
      outcome = await verify();
    }
    if (!context.mounted || outcome == BiometricOutcome.cancelled) {
      return SessionRevokeOutcome.cancelled;
    }
    if (outcome == BiometricOutcome.success) {
      onVerified();
      await revoke(null);
      return SessionRevokeOutcome.revoked;
    }
  }
  if (!context.mounted) return SessionRevokeOutcome.cancelled;
  final result = await showCupertinoDialog<SessionRevokeOutcome>(
    context: context,
    builder: (_) => _PasswordDialog(
      message: kind.hasBiometric
          ? '${kind.lockLabel} 沒有通過。輸入帳號密碼就能登出$target。'
          : '輸入帳號密碼就能登出$target。',
      confirmLabel: confirmLabel,
      failureMessage: failureMessage,
      revoke: revoke,
    ),
  );
  return result ?? SessionRevokeOutcome.cancelled;
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const _PasswordDialog({
    required this.message,
    required this.confirmLabel,
    required this.failureMessage,
    required this.revoke,
  });

  final String message;
  final String confirmLabel;
  final String failureMessage;
  final SessionRevokeRequest revoke;

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _password = TextEditingController();
  bool _submitting = false;
  bool _noPassword = false;
  String? _error;

  @override
  void dispose() {
    _password
      ..clear()
      ..dispose();
    super.dispose();
  }

  void _close(SessionRevokeOutcome outcome) =>
      Navigator.of(context).pop(outcome);

  Future<void> _submit() async {
    if (_submitting || _password.text.isEmpty) return;
    if (!ref.read(deviceOnlineProvider)) {
      setState(() => _error = revokeOfflineMessage);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    Object? failure;
    try {
      await widget.revoke(_password.text);
    } on Object catch (error) {
      failure = error;
    }
    if (!mounted) return;
    _password.clear();
    if (failure == null) {
      _close(SessionRevokeOutcome.revoked);
      return;
    }
    final code = failure is ApiError ? failure.code : null;
    setState(() {
      _submitting = false;
      _noPassword = code == 'SESSION_REVOKE_NO_PASSWORD';
      _error = switch (code) {
        'SESSION_REVOKE_PASSWORD_INVALID' => '密碼不正確，請重新輸入',
        'SESSION_REVOKE_RATE_LIMITED' => rateLimitMessage(failure!),
        _ => widget.failureMessage,
      };
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting,
    child: _noPassword ? _setPasswordDialog(context) : _dialog(context),
  );

  Widget _setPasswordDialog(BuildContext context) => TpAlertDialog(
    title: const Text('還沒有設定密碼'),
    content: Semantics(
      liveRegion: true,
      child: const Text('此帳號沒有設定密碼，要先設定密碼才能登出其他裝置。'),
    ),
    actions: [
      CupertinoDialogAction(
        onPressed: () => _close(SessionRevokeOutcome.cancelled),
        child: const Text('取消'),
      ),
      CupertinoDialogAction(
        isDefaultAction: true,
        onPressed: () => _close(SessionRevokeOutcome.setPassword),
        child: const Text('設定密碼'),
      ),
    ],
  );

  Widget _dialog(BuildContext context) {
    final error = _error;
    return TpAlertDialog(
      title: const Text('確認是你本人'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.message),
          const SizedBox(height: TpSpacing.s3),
          PasswordConfirmField(
            fieldKey: const ValueKey('session-revoke-password'),
            controller: _password,
            enabled: !_submitting,
            placeholder: '目前密碼',
            autofocus: true,
            onChanged: () => setState(() => _error = null),
            onSubmitted: () => unawaited(_submit()),
          ),
          if (error != null) ...[
            const SizedBox(height: TpSpacing.s2),
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ],
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: _submitting
              ? null
              : () => _close(SessionRevokeOutcome.cancelled),
          child: const Text('取消'),
        ),
        CupertinoDialogAction(
          key: const ValueKey('session-revoke-submit'),
          isDestructiveAction: true,
          textStyle: tpDestructiveActionStyle(context),
          onPressed: _password.text.isEmpty || _submitting ? null : _submit,
          child: _submitting
              ? Semantics(
                  label: '登出中',
                  child: const CupertinoActivityIndicator(),
                )
              : Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
