/// 行程選單的「下載 PDF」與「匯出 JSON」：行程詳情與行程卡共用。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../trip_detail/trip_pdf_service.dart';
import '../trip_detail/trip_print_screen.dart';

/// 匯出 JSON 檔案寫入器；widget test 以 provider override 避免開啟系統分享面板。
final tripExportFileWriterProvider = Provider<TripExportFileWriter>(
  (ref) => const ShareTripExportFileWriter(),
);

abstract class TripExportFileWriter {
  const TripExportFileWriter();

  /// 回 false 代表使用者取消。[origin] 是 iPad 分享面板的錨點。
  Future<bool> save({
    required String suggestedName,
    required String content,
    required Rect origin,
  });
}

/// 交給系統分享面板，由使用者選「儲存到檔案」或傳給別人。
class ShareTripExportFileWriter implements TripExportFileWriter {
  const ShareTripExportFileWriter();

  @override
  Future<bool> save({
    required String suggestedName,
    required String content,
    required Rect origin,
  }) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(content),
            mimeType: 'application/json',
            name: suggestedName,
          ),
        ],
        fileNameOverrides: [suggestedName],
        sharePositionOrigin: origin,
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }
}

enum TripDownloadFormat { pdf, json }

/// 是否正在下載；同一時間只跑一個。
final tripDownloadingProvider = NotifierProvider<TripDownloading, bool>(
  TripDownloading.new,
);

class TripDownloading extends Notifier<bool> {
  @override
  bool build() => false;

  /// 已經有一個在跑時回 null。
  Future<T>? run<T>(Future<T> Function() task) {
    if (state) return null;
    state = true;
    return task().whenComplete(() => state = false);
  }
}

Future<void> downloadTrip(
  BuildContext context,
  WidgetRef ref, {
  required String tripId,
  required TripDownloadFormat format,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final repository = ref.read(tripRepositoryProvider);
  final writer = ref.read(tripExportFileWriterProvider);
  final printActions = ref.read(tripPrintActionsProvider);
  final screen = MediaQuery.sizeOf(context);
  final origin = Rect.fromCenter(
    center: screen.center(Offset.zero),
    width: 1,
    height: 1,
  );

  void failed(String message) {
    if (!context.mounted) return;
    showAppError(
      context,
      message,
      onRetry: () {
        if (!context.mounted) return;
        unawaited(downloadTrip(context, ref, tripId: tripId, format: format));
      },
    );
  }

  final download = ref.read(tripDownloadingProvider.notifier).run(() async {
    switch (format) {
      case TripDownloadFormat.json:
        final export = await repository.exportTripJson(tripId);
        final saved = await writer.save(
          suggestedName: export.fileName,
          content: export.content,
          origin: origin,
        );
        return saved ? '匯出成功' : '已取消匯出';
      case TripDownloadFormat.pdf:
        if (context.mounted) showAppNotice(context, '正在建立 PDF…');
        container
          ..invalidate(tripPrintNotesProvider(tripId))
          ..invalidate(tripPrintDataProvider(tripId));
        final document = container.listen(
          tripPrintDataProvider(tripId).future,
          (_, _) {},
        );
        try {
          final shared = await printActions.sharePdf(await document.read());
          if (!shared) return null;
          if (container.read(tripPrintNotesProvider(tripId)).hasError) {
            failed('筆記讀取失敗，這份 PDF 沒有筆記');
            return null;
          }
          return '已開啟分享選單';
        } finally {
          document.close();
        }
    }
  });
  if (download == null) return;
  try {
    final message = await download;
    if (message != null && context.mounted) showAppNotice(context, message);
  } on TripPdfOfflineException {
    failed('需要網路連線才能下載中文字型，請連線後再試');
  } on Object {
    failed(switch (format) {
      TripDownloadFormat.json => '匯出失敗，請稍後再試',
      TripDownloadFormat.pdf => 'PDF 建立失敗，請稍後再試',
    });
  }
}
