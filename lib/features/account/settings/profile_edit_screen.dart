/// 個人資料編輯:改 display_name → PATCH /account/profile → invalidate authState → pop。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_form_page.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../app/draft_session.dart';
import '../../../ui/tp_form.dart';

class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  final _name = TextEditingController();
  DraftSession<String, void>? _session;

  @override
  void dispose() {
    _name.dispose();
    _session?.dispose();
    super.dispose();
  }

  bool get _canSave {
    final session = _session;
    return session != null &&
        session.canSubmit &&
        session.draft.trim().isNotEmpty;
  }

  Future<void> _save() async {
    final session = _session;
    if (session == null || !_canSave) return;
    final saved = await session.submit();
    if (!mounted || saved == null) return;
    HapticFeedback.lightImpact();
    showAppNotice(context, session.dirty ? '已儲存先前的名稱，目前修改尚未儲存' : '已更新個人資料');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !session.canFinish(saved)) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) navigator.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final user = authState.value;
    if (_session == null && authState.hasValue && !authState.isLoading) {
      _startSession(user?.displayName ?? '');
    }
    final session = _session;
    return AppFormPage(
      title: '個人資料',
      hasChanges: session?.dirty ?? false,
      busy: session?.submitting ?? false,
      error: session?.error,
      action: AppFormAction(
        key: const ValueKey('profile-save'),
        label: '儲存',
        busyLabel: '儲存中…',
        onPressed: _canSave ? _save : null,
      ),
      body: session != null
          ? null
          : authState.hasError
          ? Center(child: _loadError())
          : const AppListLoadingSkeleton(
              key: ValueKey('profile-edit-loading'),
              itemCount: 2,
            ),
      children: [
        if (session != null) ...[
          if (authState.hasError) _loadError(),
          TpFormSection(
            key: const ValueKey('profile-fields'),
            title: '顯示名稱',
            footer: '旅伴會看到這個名稱。',
            error: session.dirty && session.draft.trim().isEmpty
                ? '顯示名稱不可空白'
                : null,
            children: [
              TpFormTextField(
                fieldKey: const ValueKey('profile-display-name'),
                controller: _name,
                label: '顯示名稱',
                autofocus: true,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.name],
                onChanged: session.edit,
                onSubmitted: (_) => _save(),
              ),
            ],
          ),
        ],
      ],
    );
  }

  void _startSession(String currentName) {
    _name.text = currentName;
    _session =
        DraftSession<String, void>(
          initial: currentName,
          equivalent: (a, b) => a.trim() == b.trim(),
          write: (snapshot) async {
            final name = snapshot.draft.trim();
            await ref
                .read(authStateProvider.notifier)
                .updateProfile(displayName: name);
            return DraftAccepted(draft: name, result: null);
          },
        )..addListener(() {
          if (mounted) setState(() {});
        });
  }

  Widget _loadError() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(liveRegion: true, child: const Text('無法載入個人資料')),
      TextButton(
        onPressed: () => ref.invalidate(authStateProvider),
        child: const Text('重試'),
      ),
    ],
  );
}
