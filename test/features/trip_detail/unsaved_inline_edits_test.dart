import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/trip_detail/inline_draft.dart';
import 'package:tripline/features/trip_detail/unsaved_inline_edits.dart';
import 'package:tripline/models/user.dart';

class _Auth extends AuthNotifier {
  @override
  Future<UserInfo?> build() async => const UserInfo(id: 'u1', email: 'a@b.c');

  void become(UserInfo? user) => state = AsyncData(user);
}

void main() {
  const key = (
    tripId: 't1',
    entryId: 11,
    field: InlineEditField.note,
    poiId: 101,
  );
  final edit = UnsavedInlineEdit(
    draft: const InlineDraft(
      cloud: {'note': ''},
      version: 3,
    ).typed('note', '私人備註', 1),
  );

  test('登出或換帳號後清空，也不再收下前一個人的輸入', () async {
    final container = ProviderContainer(
      overrides: [authStateProvider.overrideWith(_Auth.new)],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);
    final edits = container.read(unsavedInlineEditsProvider.notifier);
    final owner = edits.owner;
    expect(owner, 'u1');
    expect(edits.keep(key, edit, owner: owner), isTrue);
    expect(container.read(unsavedInlineEditsProvider), contains(key));

    final auth = container.read(authStateProvider.notifier) as _Auth;
    auth.become(null);
    await container.pump();
    expect(edits.keep(key, edit, owner: owner), isFalse);
    expect(container.read(unsavedInlineEditsProvider), isEmpty);

    auth.become(const UserInfo(id: 'u2', email: 'c@d.e'));
    await container.pump();
    expect(edits.keep(key, edit, owner: owner), isFalse);
    expect(container.read(unsavedInlineEditsProvider), isEmpty);
  });
}
