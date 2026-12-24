/// Login-adjacent account flows ported from the web auth pages.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_error.dart';
import '../../api/oauth/oauth_providers.dart';
import '../../api/providers.dart';
import '../../app/adaptive_content.dart';
import '../../app/error_message.dart';
import '../../app/external_links.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_field_hint.dart';
import '../../ui/tp_button.dart';

/// Email/password signup page, including optional invitation token handoff.
class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key, this.invitationToken});

  final String? invitationToken;

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _displayNameController = TextEditingController();
  bool _submitting = false;
  bool _obscurePassword = true;
  bool _privacyConsent = false;
  String? _emailServerError;
  String? _passwordServerError;
  String? _privacyConsentError;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
      _emailServerError = null;
      _passwordServerError = null;
      _privacyConsentError = null;
    });
    try {
      final email = _emailController.text.trim();
      final result = await ref
          .read(authRepositoryProvider)
          .signup(
            email: email,
            password: _passwordController.text,
            privacyConsent: _privacyConsent,
            displayName: _displayNameController.text,
            invitationToken: widget.invitationToken,
          );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      TextInput.finishAutofillContext();
      try {
        await ref
            .read(authRepositoryProvider)
            .sendVerificationEmail(result.email);
      } catch (_) {
        // Verification resend is best-effort, matching the web flow.
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      ref.invalidate(authStateProvider);
      if (result.joinedTrip != null) {
        context.go(
          '/trips?selected=${Uri.encodeQueryComponent(result.joinedTrip!.id)}',
        );
      } else if (result.requiresVerification) {
        final query = <String, String>{'email': result.email};
        if (result.invitationError != null) {
          query['invitationError'] = result.invitationError!;
        }
        context.go(
          Uri(path: '/signup/check-email', queryParameters: query).toString(),
        );
      } else {
        context.go('/trips');
      }
    } on Exception catch (error) {
      if (!mounted) return;
      if (error is ApiError) {
        switch (error.code) {
          case 'SIGNUP_CONSENT_REQUIRED':
            setState(() => _privacyConsentError = '請先閱讀並同意個資條款');
            return;
          case 'SIGNUP_INVALID_EMAIL':
            setState(() => _emailServerError = '電子郵件格式無效');
            return;
          case 'SIGNUP_INVALID_PASSWORD':
          case 'SIGNUP_PASSWORD_TOO_SHORT':
            setState(() => _passwordServerError = '密碼至少 8 字元');
            return;
          case 'SIGNUP_RATE_LIMITED':
            final seconds = error.retryAfterSeconds;
            setState(
              () => _error = seconds == null
                  ? '註冊請求過多，請幾分鐘後再試'
                  : '註冊請求過多，請在 $seconds 秒後再試',
            );
            return;
        }
      }
      setState(
        () => _error = _authErrorMessage(error, const {
          'SIGNUP_EMAIL_TAKEN': '此電子郵件已註冊，請改用登入或重設密碼',
        }, '註冊失敗，請稍後再試'),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invitation = widget.invitationToken;
    return _AuthScaffold(
      title: '建立帳號',
      backFallback: invitation == null
          ? '/login'
          : '/invite?token=${Uri.encodeQueryComponent(invitation)}',
      subtitle: widget.invitationToken == null
          ? '用 Email 加入 Tripline'
          : '建立帳號後加入這趟行程',
      primaryActionLabel: _submitting ? '建立中…' : '建立',
      primaryActionKey: const ValueKey('signup-submit-button'),
      onPrimaryAction: _submit,
      // 必填未完成時主要動作停用（HIG F5），與 web 一致：沒勾同意就不能建立，原因由下方說明交代。
      primaryActionEnabled: !_submitting && _privacyConsent,
      footer: TpButton(
        label: '已有帳號，改用登入',
        onPressed: _submitting ? null : () => context.go('/login'),
        size: TpButtonSize.wide,
        role: TpButtonRole.secondary,
      ),
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                _InlineAuthMessage(
                  key: const ValueKey('signup-error-banner'),
                  message: _error!,
                ),
                const SizedBox(height: TpSpacing.s4),
              ],
              TextFormField(
                key: const ValueKey('signup-email-field'),
                controller: _emailController,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                readOnly: _submitting,
                forceErrorText: _emailServerError,
                onChanged: (_) {
                  if (_emailServerError != null) {
                    setState(() => _emailServerError = null);
                  }
                },
                decoration: const InputDecoration(labelText: 'Email'),
                validator: (value) =>
                    value == null || value.trim().isEmpty ? '請輸入 Email' : null,
              ),
              const SizedBox(height: TpSpacing.s4),
              TextFormField(
                key: const ValueKey('signup-display-name-field'),
                controller: _displayNameController,
                autofillHints: const [AutofillHints.name],
                textInputAction: TextInputAction.next,
                readOnly: _submitting,
                decoration: const InputDecoration(labelText: '顯示名稱（選填）'),
              ),
              const SizedBox(height: TpSpacing.s4),
              TextFormField(
                key: const ValueKey('signup-password-field'),
                controller: _passwordController,
                autofillHints: const [AutofillHints.newPassword],
                autocorrect: false,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                readOnly: _submitting,
                forceErrorText: _passwordServerError,
                onChanged: (_) {
                  if (_passwordServerError != null) {
                    setState(() => _passwordServerError = null);
                  }
                },
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: '密碼',
                  helperText: '至少 8 個字元',
                  suffixIcon: IconButton(
                    key: const ValueKey('signup-password-visibility-toggle'),
                    tooltip: _obscurePassword ? '顯示密碼' : '隱藏密碼',
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? CupertinoIcons.eye
                          : CupertinoIcons.eye_slash,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) return '請輸入密碼';
                  if (value.length < 8) return '密碼至少 8 字元';
                  return null;
                },
              ),
              const SizedBox(height: TpSpacing.s3),
              FormField<bool>(
                key: const ValueKey('signup-privacy-consent-field'),
                initialValue: false,
                validator: (value) => value == true ? null : '請先閱讀並同意個資條款',
                builder: (field) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CheckboxListTile(
                      key: const ValueKey('signup-privacy-consent-checkbox'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      value: field.value ?? false,
                      onChanged: _submitting
                          ? null
                          : (value) {
                              field.didChange(value);
                              setState(() {
                                _privacyConsent = value ?? false;
                                _privacyConsentError = null;
                              });
                            },
                      title: const Text('我已閱讀並同意個資條款'),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        key: const ValueKey('signup-privacy-policy-link'),
                        onPressed: () =>
                            openPrivacyPolicy(ref.read(webThemeProvider)()),
                        child: const Text('查看個資條款'),
                      ),
                    ),
                    if (!_privacyConsent)
                      const TpFieldHint(
                        '請先同意個資條款，才能建立帳號。',
                        textKey: ValueKey('signup-consent-hint'),
                      ),
                    if (field.errorText != null || _privacyConsentError != null)
                      TpFieldHint(
                        field.errorText ?? _privacyConsentError!,
                        textKey: const ValueKey('signup-privacy-consent-error'),
                        color: Theme.of(context).colorScheme.error,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Post-signup page that tells users to verify email and can resend the email.
class EmailVerifyPendingScreen extends ConsumerStatefulWidget {
  const EmailVerifyPendingScreen({
    super.key,
    required this.email,
    this.invitationError,
  });

  final String email;
  final String? invitationError;

  @override
  ConsumerState<EmailVerifyPendingScreen> createState() =>
      _EmailVerifyPendingScreenState();
}

class _EmailVerifyPendingScreenState
    extends ConsumerState<EmailVerifyPendingScreen> {
  bool _sending = false;
  String? _message;

  Future<void> _resend() async {
    if (_sending || widget.email.trim().isEmpty) return;
    setState(() {
      _sending = true;
      _message = null;
    });
    try {
      final message = await ref
          .read(authRepositoryProvider)
          .sendVerificationEmail(widget.email);
      if (mounted) setState(() => _message = message ?? '驗證信已重新寄出');
    } on Exception catch (error) {
      if (mounted) {
        setState(
          () => _message = _authErrorMessage(error, const {
            'VERIFY_EMAIL_RATE_LIMITED': '驗證信請求過多，請稍後再試',
          }, '暫時無法重寄驗證信，請稍後再試'),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthScaffold(
      title: '查看你的信箱',
      subtitle: widget.email.isEmpty ? '註冊已送出，請回信箱確認驗證信' : widget.email,
      primaryActionLabel: _sending ? '寄送中…' : '重新寄送',
      primaryActionKey: const ValueKey('verify-pending-resend-button'),
      onPrimaryAction: _resend,
      primaryActionEnabled: !_sending && widget.email.trim().isNotEmpty,
      footer: TpButton(
        label: '回登入',
        onPressed: () => context.go('/login'),
        size: TpButtonSize.wide,
        role: TpButtonRole.secondary,
      ),
      child: Column(
        key: const ValueKey('verify-pending-page'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.invitationError != null) ...[
            _InlineAuthMessage(
              message: '帳號已建立，但邀請加入未完成：${widget.invitationError}',
            ),
            const SizedBox(height: TpSpacing.s4),
          ],
          Text(
            '點開信中的連結即可完成驗證。若沒有收到，可重新寄送驗證信。',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (_message != null) ...[
            const SizedBox(height: TpSpacing.s3),
            Semantics(
              key: const ValueKey('verify-pending-message'),
              container: true,
              liveRegion: true,
              child: Text(_message!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Password-reset request page.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _submitting = false;
  bool _submitted = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .requestPasswordReset(_emailController.text);
      if (mounted) setState(() => _submitted = true);
    } on Exception catch (error) {
      if (mounted) {
        setState(
          () => _error = _authErrorMessage(error, const {
            'FORGOT_PASSWORD_RATE_LIMITED': '重設請求過多，請幾分鐘後再試',
          }, '暫時無法處理，請稍後再試'),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_submitted) {
      return _AuthScaffold(
        title: '查看你的信箱',
        subtitle: '若 ${_emailController.text.trim()} 已註冊，重設連結已寄出',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(key: ValueKey('forgot-password-success'), '連結 1 小時內有效。'),
            const SizedBox(height: TpSpacing.s6),
            TpButton(
              label: '回登入',
              size: TpButtonSize.wide,
              onPressed: () => context.go('/login'),
            ),
          ],
        ),
      );
    }
    return _AuthScaffold(
      title: '重設密碼',
      subtitle: '輸入帳號 Email，我們會寄出重設連結',
      primaryActionLabel: _submitting ? '寄送中…' : '寄送',
      primaryActionKey: const ValueKey('forgot-password-submit-button'),
      onPrimaryAction: _submit,
      primaryActionEnabled: !_submitting,
      footer: TpButton(
        label: '回登入',
        onPressed: () => context.go('/login'),
        size: TpButtonSize.wide,
        role: TpButtonRole.secondary,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              _InlineAuthMessage(
                key: const ValueKey('forgot-password-error'),
                message: _error!,
              ),
              const SizedBox(height: TpSpacing.s4),
            ],
            TextFormField(
              key: const ValueKey('forgot-password-email-field'),
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              readOnly: _submitting,
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (value) =>
                  value == null || value.trim().isEmpty ? '請輸入 Email' : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// New-password form opened from a reset token link.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _submitting = false;
  bool _success = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String? _passwordServerError;
  String? _error;
  bool _tokenInvalid = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) return;
    setState(() {
      _submitting = true;
      _passwordServerError = null;
      _error = null;
      _tokenInvalid = false;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .resetPassword(
            token: widget.token,
            password: _passwordController.text,
          );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      TextInput.finishAutofillContext();
      setState(() => _success = true);
    } on Exception catch (error) {
      if (mounted) {
        if (error is ApiError && error.code == 'RESET_INVALID_PASSWORD') {
          setState(() => _passwordServerError = '密碼至少 8 字元');
          return;
        }
        setState(() {
          _tokenInvalid =
              error is ApiError &&
              (error.code == 'RESET_TOKEN_INVALID' ||
                  error.code == 'RESET_TOKEN_MISSING');
          _error = _authErrorMessage(error, const {
            'RESET_TOKEN_INVALID': '重設連結無效或已過期',
            'RESET_TOKEN_MISSING': '重設連結不完整，請重新申請',
          }, '暫時無法處理，請稍後再試');
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.token.trim().isEmpty) {
      return _AuthScaffold(
        title: '重設連結無效',
        closes: true,
        subtitle: '請重新申請密碼重設信',
        child: TpButton(
          label: '重新申請',
          onPressed: () => context.go('/login/forgot'),
          size: TpButtonSize.wide,
        ),
      );
    }
    if (_success) {
      return _AuthScaffold(
        title: '密碼已更新',
        closes: true,
        subtitle: '請使用新密碼登入',
        child: TpButton(
          key: const ValueKey('reset-password-success'),
          label: '前往登入',
          onPressed: () => context.go('/login'),
          size: TpButtonSize.wide,
        ),
      );
    }
    return _AuthScaffold(
      title: '設定新密碼',
      closes: true,
      subtitle: '請輸入至少 8 字元的新密碼',
      primaryActionLabel: _submitting ? '更新中…' : '更新',
      primaryActionKey: const ValueKey('reset-password-submit-button'),
      onPrimaryAction: _submit,
      primaryActionEnabled: !_submitting,
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                _InlineAuthMessage(
                  key: const ValueKey('reset-password-error'),
                  message: _error!,
                ),
                if (_tokenInvalid)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () => context.go('/login/forgot'),
                      child: const Text('重新申請'),
                    ),
                  ),
                const SizedBox(height: TpSpacing.s4),
              ],
              TextFormField(
                key: const ValueKey('reset-password-field'),
                controller: _passwordController,
                autofillHints: const [AutofillHints.newPassword],
                autocorrect: false,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.next,
                readOnly: _submitting,
                forceErrorText: _passwordServerError,
                onChanged: (_) {
                  if (_passwordServerError != null) {
                    setState(() => _passwordServerError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: '新密碼',
                  helperText: '至少 8 個字元',
                  suffixIcon: IconButton(
                    tooltip: _obscurePassword ? '顯示密碼' : '隱藏密碼',
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? CupertinoIcons.eye
                          : CupertinoIcons.eye_slash,
                    ),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) return '請輸入新密碼';
                  if (value.length < 8) return '密碼至少 8 字元';
                  return null;
                },
              ),
              const SizedBox(height: TpSpacing.s4),
              TextFormField(
                key: const ValueKey('reset-password-confirm-field'),
                controller: _confirmController,
                autofillHints: const [AutofillHints.newPassword],
                autocorrect: false,
                obscureText: _obscureConfirm,
                textInputAction: TextInputAction.done,
                readOnly: _submitting,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: '再次輸入新密碼',
                  suffixIcon: IconButton(
                    tooltip: _obscureConfirm ? '顯示確認密碼' : '隱藏確認密碼',
                    onPressed: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                    icon: Icon(
                      _obscureConfirm
                          ? CupertinoIcons.eye
                          : CupertinoIcons.eye_slash,
                    ),
                  ),
                ),
                validator: (value) =>
                    value != _passwordController.text ? '兩次輸入的密碼不一致' : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Email verification confirmation page opened from a verification token link.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _verifying = false;
  bool _success = false;
  String? _error;
  bool _tokenInvalid = false;

  @override
  void initState() {
    super.initState();
    if (widget.token.trim().isEmpty) {
      _tokenInvalid = true;
      _error = '驗證連結不完整';
    }
  }

  Future<void> _verify() async {
    if (_verifying || _tokenInvalid) return;
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final ok = await ref
          .read(authRepositoryProvider)
          .verifyEmail(widget.token);
      if (mounted) {
        setState(() {
          _success = ok;
          _error = ok ? null : '暫時無法確認驗證結果，請再試一次';
        });
      }
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _tokenInvalid =
              error is ApiError &&
              const {'missing_token', 'expired', 'used'}.contains(error.code);
          _error = _authErrorMessage(error, const {
            'expired': '驗證連結無效或已過期',
            'missing_token': '驗證連結不完整',
            'used': '驗證連結已使用，請開啟最新的驗證信',
          }, '驗證失敗，請稍後再試');
        });
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthScaffold(
      title: _success ? '信箱已驗證' : '確認信箱驗證',
      closes: true,
      subtitle: _success
          ? '可以回到登入頁繼續使用 Tripline'
          : _tokenInvalid
          ? '請重新開啟最新的驗證信，或重新開始使用 Tripline'
          : '點擊下方按鈕完成驗證',
      primaryActionLabel: _success || _tokenInvalid
          ? null
          : (_verifying ? '驗證中…' : (_error != null ? '重試' : '驗證')),
      primaryActionKey: _success || _tokenInvalid
          ? null
          : const ValueKey('verify-email-confirm-button'),
      onPrimaryAction: _success || _tokenInvalid ? null : _verify,
      primaryActionEnabled: !_verifying,
      child: Column(
        key: const ValueKey('verify-email-page'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            _InlineAuthMessage(
              key: const ValueKey('verify-email-error'),
              message: _error!,
            ),
            const SizedBox(height: TpSpacing.s4),
          ],
          if (_tokenInvalid)
            TpButton(
              label: '重新開始',
              onPressed: () => context.go('/login'),
              size: TpButtonSize.wide,
            ),
          if (_success)
            TpButton(
              key: const ValueKey('verify-email-success'),
              label: '前往登入',
              onPressed: () => context.go('/login?verified=1'),
              size: TpButtonSize.wide,
            ),
        ],
      ),
    );
  }
}

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({
    required this.title,
    required this.subtitle,
    required this.child,
    this.primaryActionLabel,
    this.primaryActionKey,
    this.onPrimaryAction,
    this.primaryActionEnabled = true,
    this.backFallback = '/login',
    this.footer,
    this.closes = false,
  });

  final String title;
  final String subtitle;
  final Widget child;

  /// 返回時沒有可 pop 的 route 才去的位置(例如從邀請頁進來要回邀請頁)。
  final String backFallback;

  final Widget? footer;

  final bool closes;
  final String? primaryActionLabel;
  final Key? primaryActionKey;
  final VoidCallback? onPrimaryAction;
  final bool primaryActionEnabled;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: TpAppBar(
        role: closes ? TpAppBarRole.modalContent : TpAppBarRole.publicDetail,
        title: Text(title),
        // 優先 pop 保留原本的 route stack;沒有可 pop 的才走 fallback。
        onBack: () =>
            context.canPop() ? context.pop() : context.go(backFallback),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(
              horizontal: TpSpacing.s6,
              vertical: TpSpacing.s10,
            ),
            child: ConstrainedBox(
              key: const ValueKey('auth-card'),
              constraints: const BoxConstraints(
                maxWidth: AppContentWidth.authCard,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Tripline',
                      textAlign: TextAlign.center,
                      style: textTheme.displaySmall?.copyWith(
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: TpSpacing.s6),
                  Text(
                    subtitle,
                    style: textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: TpSpacing.s6),
                  child,
                  if (primaryActionLabel case final label?) ...[
                    const SizedBox(height: TpSpacing.s5),
                    TpButton(
                      key: primaryActionKey,
                      label: label,
                      onPressed: primaryActionEnabled ? onPrimaryAction : null,
                      size: TpButtonSize.wide,
                    ),
                  ],
                  if (footer case final footer?) ...[
                    const SizedBox(height: TpSpacing.s3),
                    footer,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineAuthMessage extends StatelessWidget {
  const _InlineAuthMessage({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      label: '錯誤：$message',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TpSpacing.s4,
          vertical: TpSpacing.s3,
        ),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(TpRadius.md),
        ),
        child: Text(
          message,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface),
        ),
      ),
    );
  }
}

String _authErrorMessage(
  Object error,
  Map<String, String> fallbackByCode,
  String defaultMessage,
) {
  if (error is ApiError) {
    if (hasCjk(error.message)) return error.message;
    return fallbackByCode[error.code] ?? defaultMessage;
  }
  return '網路連線失敗，請稍後再試';
}
