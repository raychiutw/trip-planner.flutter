import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripline/ui/tp_dialog.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/api_client.dart'
    show kTriplineOrigin, kTriplineWebOrigin;
import 'package:tripline/api/share_repository.dart';
import 'package:tripline/features/trips/share/share_screen.dart';
import 'package:tripline/models/trip_share.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/ui/tp_app_bar.dart';
import 'package:tripline/ui/tp_form.dart';
import 'package:tripline/app/app_form_page.dart';

class _MockShareRepo extends Mock implements ShareRepository {}

const _shares = [TripShare(id: 1, label: '給爸媽', viewCount: 2)];

/// `https://trip-planner-dby.pages.dev/s/tokqr`、容錯等級 M 的標準 QR 點陣（`#` 深色、`.` 淺色），
/// 以 macOS 的 CIDetector 解碼回原網址確認過。
const _tokqrModules = <String>[
  '#######..#.#.####.##..#######',
  '#.....#....#####......#.....#',
  '#.###.#..#.#..#####.#.#.###.#',
  '#.###.#..##...###.##..#.###.#',
  '#.###.#.....##.###....#.###.#',
  '#.....#.###..#.##..#..#.....#',
  '#######.#.#.#.#.#.#.#.#######',
  '..........#.#....##.#........',
  '#..#.##.#.##.####.##.#.#.....',
  '.#...#.###.#.........###.#..#',
  '##..####.#.......#.####.####.',
  '..##...###.###..#...#.....##.',
  '#.....#..###.#...#...###.#.##',
  '###..#...##..#...####........',
  '#######.....##...##.#.#.#####',
  '##..#.....##.#####.###.###.#.',
  '#.#..##..###.....#.###.....#.',
  '.....#..##.#.#..#....###.#..#',
  '#.....#..#.##.#.#.#.##.....##',
  '..#.##.###....##.#######...##',
  '#.#...#.#.#.###.#..######.#..',
  '........##.#.##.##.##...#.###',
  '#######...#.#.#..#..#.#.#..#.',
  '#.....#.#.#.###.#.#.#...#####',
  '#.###.#..##...####..#####....',
  '#.###.#.####....##..#.#.####.',
  '#.###.#...#..##..#.##...###.#',
  '#.....#...#.#.#..#####.#...#.',
  '#######.#.#..##.##..##.##..#.',
];

/// QR 四周各留幾格空白。
const _qrQuietZone = 1;

/// 把 [paint] 畫成圖，取每一格中心的像素：深色記 `#`，淺色記 `.`。
Future<List<String>> _readQrModules(
  WidgetTester tester,
  Finder paint,
  int modules,
) async {
  final size = tester.getSize(paint);
  final painter = tester.widget<CustomPaint>(paint).painter!;
  final pixels = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), size);
    final image = await recorder.endRecording().toImage(
      size.width.round(),
      size.height.round(),
    );
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!;
  });
  final cell = size.width / (modules + _qrQuietZone * 2);
  int center(int module) => ((module + _qrQuietZone + 0.5) * cell).floor();
  return [
    for (var row = 0; row < modules; row++)
      [
        for (var col = 0; col < modules; col++)
          pixels!.getUint8(
                    (center(row) * size.width.round() + center(col)) * 4,
                  ) <
                  128
              ? '#'
              : '.',
      ].join(),
  ];
}

void main() {
  late _MockShareRepo repo;
  setUp(() {
    repo = _MockShareRepo();
    when(() => repo.fetchShares(any())).thenAnswer((_) async => _shares);
  });

  Widget buildApp({
    ShareLinkInvoker? shareLink,
    ThemeData? theme,
    TextScaler? textScaler,
    bool reduceMotion = false,
  }) => ProviderScope(
    retry: (retryCount, error) => null,
    overrides: [shareRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: textScaler == null && !reduceMotion
          ? null
          : (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: textScaler,
                disableAnimations: reduceMotion,
              ),
              child: child!,
            ),
      home: ShareScreen(tripId: 't', shareLink: shareLink),
    ),
  );

  Future<void> openForm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('share-new')));
    await tester.pumpAndSettle();
  }

  final formScroll = find
      .descendant(
        of: find.byType(AppFormPage),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> tapRow(WidgetTester tester, Finder row) async {
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  testWidgets('渲染現有連結', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('給爸媽'), findsOneWidget);
    expect(find.textContaining('已被檢視 2 次'), findsOneWidget);
  });

  testWidgets('regular width 置中限制分享內容寬度', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final content = tester.getRect(find.byKey(const ValueKey('share-content')));
    expect(content.width, 720);
    expect(content.center.dx, 600);
  });

  testWidgets('建立失敗保留使用者輸入並提供重試', (tester) async {
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenThrow(Exception('offline'));

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), '家人');
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('share-label')))
          .controller!
          .text,
      '家人',
    );
    expect(find.text('建立失敗，請稍後再試'), findsOneWidget);
    expect(find.text('重試'), findsOneWidget);
  });

  testWidgets('載入清單失敗：不顯示空狀態，只顯示失敗與重試', (tester) async {
    var calls = 0;
    when(() => repo.fetchShares(any())).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw Exception('offline');
      return _shares;
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('share-error')), findsOneWidget);
    expect(find.textContaining('載入失敗，請稍後再試'), findsOneWidget);
    expect(find.text('使用中'), findsNothing);
    expect(find.byKey(const ValueKey('share-empty')), findsNothing);

    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-error')), findsNothing);
    expect(find.text('使用中'), findsOneWidget);
  });

  testWidgets('建立中鎖定建立表單且以 live region 宣告進度', (tester) async {
    final completed = Completer<ShareLink>();
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer((_) => completed.future);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), '處理中');
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pump();

    expect(
      tester
          .widget<AbsorbPointer>(find.byKey(const ValueKey('share-form')))
          .absorbing,
      isTrue,
    );
    final progress = tester.widget<Semantics>(
      find.descendant(
        of: find.byKey(const ValueKey('share-create')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
    );
    expect(progress.properties.liveRegion, isTrue);
    expect(progress.properties.label, '正在建立分享連結');

    await tester.tap(
      find.byKey(const ValueKey('share-section-reservations')),
      warnIfMissed: false,
    );
    await tester.tap(
      find.byKey(const ValueKey('share-create')),
      warnIfMissed: false,
    );
    await tester.pump();

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('share-label')))
          .controller!
          .text,
      '處理中',
    );
    expect(
      tester
          .widget<TpFormCheckRow>(
            find.byKey(const ValueKey('share-section-reservations')),
          )
          .checked,
      isFalse,
    );
    verify(
      () => repo.createShare(
        't',
        label: '處理中',
        visibleSections: any(named: 'visibleSections'),
        anonymous: false,
      ),
    ).called(1);

    completed.complete(
      const ShareLink(id: 13, token: 'pending', url: '/s/pending'),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('建立 → 顯示完整 URL + 複製鈕', (tester) async {
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async =>
          const ShareLink(id: 7, token: 'tok', url: '/s/tok', label: 'x'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), 'x');
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();

    final captured =
        verify(
              () => repo.createShare(
                't',
                label: 'x',
                visibleSections: captureAny(named: 'visibleSections'),
                anonymous: false,
              ),
            ).captured.single
            as List<String>;
    expect(captured, isEmpty, reason: '預設不公開任何敏感區段，由使用者勾選');
    expect(find.textContaining('/s/tok'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-copy')), findsOneWidget);
  });

  testWidgets('自訂到期日未選日期時建立停用並提示，不呼叫 create', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tapRow(tester, find.text('自訂'));
    await tester.pumpAndSettle();

    expect(find.text('請選擇到期日'), findsOneWidget);
    final create = find.byKey(const ValueKey('share-create'));
    expect(tester.widget<TpToolbarConfirmButton>(create).onPressed, isNull);
    await tester.tap(create, warnIfMissed: false);
    await tester.pumpAndSettle();

    verifyNever(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        expiresAt: any(named: 'expiresAt'),
        anonymous: any(named: 'anonymous'),
      ),
    );
  });

  testWidgets('建立成功後同一個視窗顯示一次性連結，為 liveRegion 且在可視範圍', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    when(() => repo.fetchShares(any())).thenAnswer(
      (_) async => [
        for (var i = 1; i <= 8; i++) TripShare(id: i, label: '連結$i'),
      ],
    );
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async => const ShareLink(id: 99, token: 'tk', url: '/s/tk'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    final create = find.byKey(const ValueKey('share-create'));
    await tester.tap(create);
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('share-created-card'));
    expect(card, findsOneWidget);
    final rect = tester.getRect(card);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(600));
    expect(tester.widget<Semantics>(card).properties.liveRegion, isTrue);
  });

  testWidgets('建立後顯示的分享網址用網頁 origin，不是 API origin', (tester) async {
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async => const ShareLink(id: 99, token: 'tk', url: '/s/tk'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    final create = find.byKey(const ValueKey('share-create'));
    await tester.tap(create);
    await tester.pumpAndSettle();

    expect(find.text('$kTriplineWebOrigin/s/tk'), findsOneWidget);
    expect(find.textContaining(kTriplineOrigin), findsNothing);
  });

  testWidgets('重新產生失敗：錯誤就地顯示於該列，重試重做重新產生', (tester) async {
    var calls = 0;
    when(() => repo.rotateShare(any(), any())).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw Exception('offline');
      return const RotatedShareLink(token: 'newtok', url: '/s/newtok');
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-rotate-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '重新產生'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('share-error')), findsNothing);
    final inline = find.descendant(
      of: find.byKey(const ValueKey('share-1')),
      matching: find.byKey(const ValueKey('share-row-error-1')),
    );
    expect(inline, findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-row-retry-1')));
    await tester.pumpAndSettle();

    expect(calls, 2);
    verify(() => repo.rotateShare('t', 1)).called(2);
    expect(find.textContaining('/s/newtok'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-row-error-1')), findsNothing);
  });

  testWidgets('撤銷失敗保留連結並說明', (tester) async {
    when(
      () => repo.revokeShare(any(), any()),
    ).thenAnswer((_) async => throw Exception('offline'));

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-revoke-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '撤銷'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('share-error')), findsNothing);
    expect(find.text('撤銷失敗，原連結已保留'), findsOneWidget);
  });

  testWidgets('建立失敗的重試重做建立而非只重載清單', (tester) async {
    var calls = 0;
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer((_) async {
      calls++;
      if (calls == 1) throw Exception('offline');
      return const ShareLink(id: 5, token: 't5', url: '/s/t5');
    });

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.textContaining('/s/t5'), findsOneWidget);
  });

  testWidgets('建立 → 可展開 QR code', (tester) async {
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async =>
          const ShareLink(id: 11, token: 'tokqr', url: '/s/tokqr', label: 'x'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), 'x');
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('share-qr-toggle')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('share-qr-code')), findsOneWidget);

    // 掃得到的內容與容錯等級都在點陣裡：讀實際畫出來的像素，逐格比對。
    final paint = find.descendant(
      of: find.byKey(const ValueKey('share-qr-code')),
      matching: find.byType(CustomPaint),
    );
    expect(
      await _readQrModules(tester, paint, _tokqrModules.length),
      _tokqrModules,
    );
  });

  testWidgets('建立 → 可用系統分享完整 URL，並帶出按鈕位置', (tester) async {
    final sharedUrls = <String>[];
    Rect? shareOrigin;
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async => const ShareLink(
        id: 12,
        token: 'tokshare',
        url: '/s/tokshare',
        label: 'x',
      ),
    );

    await tester.pumpWidget(
      buildApp(
        shareLink: (url, origin) async {
          sharedUrls.add(url);
          shareOrigin = origin;
        },
      ),
    );
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), 'x');
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();

    final button = tester.getRect(find.byKey(const ValueKey('share-native')));
    await tester.tap(find.byKey(const ValueKey('share-native')));
    await tester.pumpAndSettle();

    expect(
      shareOrigin,
      rectMoreOrLessEquals(button, epsilon: 0.1),
      reason: 'iPad 的分享面板要從按鈕展開',
    );
    expect(sharedUrls, hasLength(1));
    expect(sharedUrls.single, contains('/s/tokshare'));
  });

  testWidgets('匿名分享勾選項說明對方看到什麼', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('share-anonymous')),
      200,
      scrollable: formScroll,
    );
    expect(find.text('不顯示你的名字，對方只會看到「有人分享了一份行程給你」'), findsOneWidget);
  });

  testWidgets('建立選項 → 切換公開區塊與匿名設定', (tester) async {
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async =>
          const ShareLink(id: 8, token: 'tok2', url: '/s/tok2', label: 'x'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), 'x');
    await tester.tap(find.byKey(const ValueKey('share-section-reservations')));
    await tapRow(tester, find.byKey(const ValueKey('share-anonymous')));
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();

    final captured =
        verify(
              () => repo.createShare(
                't',
                label: 'x',
                visibleSections: captureAny(named: 'visibleSections'),
                anonymous: true,
              ),
            ).captured.single
            as List<String>;
    expect(captured, ['reservations']);
  });

  testWidgets('建立期限 → 7 天 preset 送 expiresAt', (tester) async {
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        expiresAt: any(named: 'expiresAt'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async =>
          const ShareLink(id: 9, token: 'tok3', url: '/s/tok3', label: 'x'),
    );

    final before = DateTime.now().millisecondsSinceEpoch;
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), 'x');
    await tapRow(tester, find.text('7 天'));
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();
    final after = DateTime.now().millisecondsSinceEpoch;

    final expiresAt =
        verify(
              () => repo.createShare(
                't',
                label: 'x',
                visibleSections: any(named: 'visibleSections'),
                expiresAt: captureAny(named: 'expiresAt'),
                anonymous: false,
              ),
            ).captured.single
            as int;
    expect(
      expiresAt,
      greaterThanOrEqualTo(
        before + const Duration(days: 7).inMilliseconds - 1000,
      ),
    );
    expect(
      expiresAt,
      lessThanOrEqualTo(after + const Duration(days: 7).inMilliseconds + 1000),
    );
  });

  testWidgets('建立期限 → 自訂日期送當日 23:59:59', (tester) async {
    when(
      () => repo.createShare(
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        expiresAt: any(named: 'expiresAt'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer(
      (_) async =>
          const ShareLink(id: 10, token: 'tok4', url: '/s/tok4', label: 'x'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);
    await tester.enterText(find.byKey(const ValueKey('share-label')), 'x');
    await tapRow(tester, find.byKey(const ValueKey('share-expiry-custom')));
    await tester.pumpAndSettle();
    await tapRow(
      tester,
      find.byKey(const ValueKey('share-custom-expiry-date')),
    );
    await tester.pumpAndSettle();
    final calendar = find.byType(CalendarDatePicker);
    expect(calendar, findsOneWidget);
    final selected = tester.widget<CalendarDatePicker>(calendar).currentDate;
    await tapRow(
      tester,
      find.descendant(of: calendar, matching: find.text('${selected.day}')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-create')));
    await tester.pumpAndSettle();

    final expiresAt =
        verify(
              () => repo.createShare(
                't',
                label: 'x',
                visibleSections: any(named: 'visibleSections'),
                expiresAt: captureAny(named: 'expiresAt'),
                anonymous: false,
              ),
            ).captured.single
            as int;
    expect(
      expiresAt,
      DateTime(
        selected.year,
        selected.month,
        selected.day,
        23,
        59,
        59,
      ).millisecondsSinceEpoch,
    );
  });

  testWidgets('選單的撤銷與刪除都以 action sheet 確認', (tester) async {
    when(() => repo.revokeShare(any(), any())).thenAnswer((_) async {});
    when(() => repo.deleteShare(any(), any())).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    for (final action in const ['share-revoke-1', 'share-delete-1']) {
      await tester.tap(find.byKey(const ValueKey('share-actions-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(action)));
      await tester.pumpAndSettle();
      expect(find.byType(TpActionSheet), findsOneWidget, reason: action);
      expect(find.byType(TpAlertDialog), findsNothing, reason: action);
      await tester.tap(
        find.widgetWithText(CupertinoActionSheetAction, '取消').last,
      );
      await tester.pumpAndSettle();
    }

    verifyNever(() => repo.revokeShare(any(), any()));
    verifyNever(() => repo.deleteShare(any(), any()));
  });

  testWidgets('撤銷 → 確認 → 呼叫 revoke', (tester) async {
    final completed = Completer<void>();
    when(
      () => repo.revokeShare(any(), any()),
    ).thenAnswer((_) => completed.future);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-revoke-1')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CupertinoActionSheetAction, '撤銷'),
    ); // action sheet 確認
    await tester.pump();

    expect(
      find.byKey(const ValueKey('irreversible-action-progress')),
      findsOneWidget,
    );
    completed.complete();
    await tester.pumpAndSettle();

    verify(() => repo.revokeShare('t', 1)).called(1);
  });

  testWidgets('刪除 → 確認 → 呼叫 delete', (tester) async {
    when(() => repo.deleteShare(any(), any())).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-delete-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '刪除'));
    await tester.pumpAndSettle();

    verify(() => repo.deleteShare('t', 1)).called(1);
  });

  testWidgets('使用中與已撤銷分組，已撤銷的只能刪除', (tester) async {
    when(() => repo.fetchShares(any())).thenAnswer(
      (_) async => const [
        TripShare(id: 1, label: '給家人', viewCount: 2),
        TripShare(
          id: 2,
          label: '給同事',
          viewCount: 3,
          revokedAt: '2026-07-01T00:00:00Z',
        ),
      ],
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('使用中').first, findsOneWidget);
    expect(find.byKey(const ValueKey('share-1')), findsOneWidget);
    expect(find.text('已撤銷'), findsOneWidget);
    expect(find.text('7/1 撤銷\n已被檢視 3 次'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-2')), findsOneWidget);
    expect(find.text('給同事'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('share-actions-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-delete-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-revoke-2')), findsNothing);
  });

  testWidgets('編輯名稱 → 儲存 → 呼叫 updateShare', (tester) async {
    when(
      () => repo.updateShare(
        any(),
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-edit-btn-1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('share-edit-label')),
      '旅伴',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('share-edit-submit')));
    await tester.pumpAndSettle();

    final sections =
        verify(
              () => repo.updateShare(
                't',
                1,
                label: '旅伴',
                visibleSections: captureAny(named: 'visibleSections'),
                anonymous: false,
              ),
            ).captured.single
            as List<String>;
    expect(sections, isEmpty);
  });

  testWidgets('編輯後取消會確認捨棄並保留 sheet 草稿', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-edit-btn-1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('share-edit-label')),
      '尚未儲存',
    );
    await tester.pump();

    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();

    expect(find.text('捨棄變更'), findsOneWidget);
    await tester.tapAt(const Offset(400, 580));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '尚未儲存'), findsOneWidget);
  });

  testWidgets('編輯內容改回初始值會恢復 clean 並可直接取消', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-edit-btn-1')));
    await tester.pumpAndSettle();

    final submit = find.byKey(const ValueKey('share-edit-submit'));
    expect(tester.widget<TpToolbarConfirmButton>(submit).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('share-edit-label')),
      '暫時名稱',
    );
    await tester.pump();
    expect(tester.widget<TpToolbarConfirmButton>(submit).onPressed, isNotNull);

    await tester.enterText(
      find.byKey(const ValueKey('share-edit-label')),
      '給爸媽',
    );
    await tester.pump();
    expect(tester.widget<TpToolbarConfirmButton>(submit).onPressed, isNull);

    await tester.tap(find.byTooltip('取消'));
    await tester.pumpAndSettle();
    expect(find.text('捨棄變更'), findsNothing);
    expect(find.byKey(const ValueKey('share-edit-label')), findsNothing);
  });

  testWidgets('編輯儲存失敗保留全部輸入並留在 sheet', (tester) async {
    when(
      () => repo.updateShare(
        any(),
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenThrow(Exception('offline'));

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-edit-btn-1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('share-edit-label')),
      '離線草稿',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('share-edit-submit')));
    await tester.pumpAndSettle();

    expect(find.text('儲存失敗，輸入內容已保留，請重試。'), findsOneWidget);
    expect(find.widgetWithText(TextField, '離線草稿'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-edit-submit')), findsOneWidget);
  });

  testWidgets('編輯設定 → 公開區塊與匿名一起更新', (tester) async {
    when(() => repo.fetchShares(any())).thenAnswer(
      (_) async => const [
        TripShare(
          id: 1,
          label: '給爸媽',
          visibleSections: ['flights', 'lodgings'],
          anonymous: false,
        ),
      ],
    );
    when(
      () => repo.updateShare(
        any(),
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-edit-btn-1')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('share-edit-section-reservations')),
    );
    await tapRow(tester, find.byKey(const ValueKey('share-edit-anonymous')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('share-edit-submit')));
    await tester.pumpAndSettle();

    final sections =
        verify(
              () => repo.updateShare(
                't',
                1,
                label: '給爸媽',
                visibleSections: captureAny(named: 'visibleSections'),
                anonymous: true,
              ),
            ).captured.single
            as List<String>;
    expect(sections, ['flights', 'lodgings', 'reservations']);
  });

  testWidgets('編輯期限 → 7 天 preset 送 expiresAt', (tester) async {
    when(
      () => repo.updateShare(
        any(),
        any(),
        label: any(named: 'label'),
        visibleSections: any(named: 'visibleSections'),
        expiresAt: any(named: 'expiresAt'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer((_) async {});

    final before = DateTime.now().millisecondsSinceEpoch;
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-edit-btn-1')));
    await tester.pumpAndSettle();
    await tapRow(tester, find.text('7 天'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('share-edit-submit')));
    await tester.pumpAndSettle();
    final after = DateTime.now().millisecondsSinceEpoch;

    final expiresAt =
        verify(
              () => repo.updateShare(
                't',
                1,
                label: '給爸媽',
                visibleSections: any(named: 'visibleSections'),
                expiresAt: captureAny(named: 'expiresAt'),
                anonymous: false,
              ),
            ).captured.single
            as int;
    expect(
      expiresAt,
      greaterThanOrEqualTo(
        before + const Duration(days: 7).inMilliseconds - 1000,
      ),
    );
    expect(
      expiresAt,
      lessThanOrEqualTo(after + const Duration(days: 7).inMilliseconds + 1000),
    );
  });

  testWidgets('重新產生連結 → 顯示新的完整 URL', (tester) async {
    when(() => repo.rotateShare(any(), any())).thenAnswer(
      (_) async => const RotatedShareLink(token: 'newtok', url: '/s/newtok'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-rotate-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CupertinoActionSheetAction, '重新產生'));
    await tester.pumpAndSettle();

    verify(() => repo.rotateShare('t', 1)).called(1);
    expect(find.textContaining('/s/newtok'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-copy')), findsOneWidget);
  });

  testWidgets('重新產生前先確認舊連結會失效，取消不呼叫 API', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-rotate-1')));
    await tester.pumpAndSettle();

    expect(find.byType(TpActionSheet), findsOneWidget);
    expect(find.textContaining('舊連結'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(CupertinoActionSheetAction, '取消').last,
    );
    await tester.pumpAndSettle();

    verifyNever(() => repo.rotateShare(any(), any()));
  });

  testWidgets('新建分享表單預設不勾選任何公開區塊', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openForm(tester);

    for (final s in [
      'flights',
      'lodgings',
      'reservations',
      'pretrip',
      'emergency',
    ]) {
      expect(
        tester
            .widget<TpFormCheckRow>(find.byKey(ValueKey('share-section-$s')))
            .checked,
        isFalse,
        reason: s,
      );
    }
  });

  testWidgets('非 write 權限(403)→ 提示', (tester) async {
    when(() => repo.fetchShares(any())).thenAnswer(
      (_) async =>
          throw const ApiError(status: 403, code: 'PERM', message: 'no'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('只有可編輯'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-new')), findsNothing);
  });

  testWidgets('最大 Dynamic Type 下 row 只保留 44pt 動作選單且不溢位', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildApp(theme: AppTheme.dark(), textScaler: const TextScaler.linear(2)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(const ValueKey('share-actions-1'))),
      const Size(44, 44),
    );
    expect(find.byKey(const ValueKey('share-edit-btn-1')), findsNothing);
  });

  testWidgets('分享連結列上的「⋯」不疊玻璃，動作配 Cupertino 字符且刪除獨立成組', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    final more = find.byKey(const ValueKey('share-actions-1'));
    expect(
      find.descendant(of: more, matching: find.byType(GlassButton)),
      findsNothing,
      reason: '內容列上的入口不疊玻璃',
    );
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('分享連結動作').first)
          .getSemanticsData()
          .flagsCollection
          .isButton,
      isTrue,
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    for (final entry in {
      'share-edit-btn-1': CupertinoIcons.pencil,
      'share-rotate-1': CupertinoIcons.refresh,
      'share-delete-1': CupertinoIcons.delete,
    }.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(entry.key)),
          matching: find.byIcon(entry.value),
        ),
        findsOneWidget,
        reason: entry.key,
      );
    }
    semantics.dispose();
  });

  testWidgets('2.0 倍字級:有效期限五個選項都可見,名稱欄提示不被截斷', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      buildApp(theme: AppTheme.dark(), textScaler: const TextScaler.linear(2)),
    );
    await tester.pumpAndSettle();
    await openForm(tester);
    final hint = find.textContaining('給爸媽（選填）');
    expect(hint, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(hint).didExceedMaxLines,
      isFalse,
      reason: '提示文字要換行完整顯示',
    );
    final scrollable = formScroll;
    for (final label in ['永久', '24 小時', '7 天', '30 天', '自訂']) {
      final finder = find.text(label);
      await tester.scrollUntilVisible(finder, 200, scrollable: scrollable);
      expect(
        tester.getRect(finder).right,
        lessThanOrEqualTo(393),
        reason: label,
      );
    }
    expect(tester.takeException(), isNull);
  });
}
