import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_form_page.dart';
import '../../app/app_loading_skeleton.dart';
import '../../models/entry.dart';
import '../../theme/tokens.dart';
import 'trip_providers.dart';
import 'widgets/entry_edit_sheet.dart';

class EntryEditRouteScreen extends ConsumerWidget {
  const EntryEditRouteScreen({
    super.key,
    required this.tripId,
    required this.entryId,
    this.initialEntry,
  });

  final String tripId;
  final int entryId;

  /// 呼叫端已有的資料；先顯示表單，最新版本到了再合併。
  final TimelineEntry? initialEntry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = entryDetailProvider((tripId: tripId, entryId: entryId));
    final entryAsync = ref.watch(detail);
    final source = ref.watch(
      entryEditSourceProvider((
        tripId: tripId,
        entryId: entryId,
        seedVersion: 0,
      )),
    );
    if (source.fresher ?? initialEntry case final entry?) {
      return EntryEditSheet(
        key: ValueKey(('entry-edit-form', tripId, entry.id)),
        tripId: tripId,
        args: EntryEditExisting(entry),
      );
    }
    return AppFormPage(
      title: '編輯停留點',
      action: const AppFormAction(
        key: ValueKey('entry-edit-submit'),
        label: '儲存',
        onPressed: null,
      ),
      hasChanges: false,
      body: SafeArea(
        child: entryAsync.when(
          loading: () => const AppListLoadingSkeleton(
            key: ValueKey('entry-edit-loading'),
            itemCount: 3,
          ),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(TpSpacing.s6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: const Text(
                      '目前無法載入停留點，請稍後重試。',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: TpSpacing.s3),
                  TextButton(
                    onPressed: () => ref.invalidate(detail),
                    child: const Text('重試'),
                  ),
                ],
              ),
            ),
          ),
          data: (_) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
