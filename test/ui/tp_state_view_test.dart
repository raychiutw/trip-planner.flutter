import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/ui/tp_state_view.dart';

import '../helpers/semantics_flags.dart';

void main() {
  testWidgets('loading 狀態與 TpLoadingIndicator 是 liveRegion 且帶名稱', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: TpStateView(kind: TpStateKind.loading, title: '正在載入'),
              ),
              Expanded(child: TpLoadingIndicator(label: '正在載入地圖')),
            ],
          ),
        ),
      ),
    );

    expect(tester.isLiveRegionOf(find.text('正在載入')), isTrue);
    expect(find.bySemanticsLabel('正在載入地圖'), findsOneWidget);
    expect(tester.isLiveRegionOf(find.bySemanticsLabel('正在載入地圖')), isTrue);
    handle.dispose();
  });

  testWidgets('error 狀態不自帶 liveRegion（避免與呼叫端重複朗讀）', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TpStateView(kind: TpStateKind.error, title: '載入失敗'),
        ),
      ),
    );
    expect(tester.isLiveRegionOf(find.text('載入失敗')), isFalse);
    handle.dispose();
  });

  testWidgets('最大字級填滿剩餘高度時，長說明不會超出', (tester) async {
    tester.view.physicalSize = const Size(440, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3.2)),
          child: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: TpStateView(
                    kind: TpStateKind.offline,
                    title: '需要先連線一次',
                    message: '這趟的帳本還沒下載到這台裝置。連上網路打開一次後，之後離線也能查看與記帳。',
                    actionLabel: '重試',
                    onAction: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
