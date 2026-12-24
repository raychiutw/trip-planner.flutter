import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/api_error.dart';
import 'package:tripline/api/poi_repository.dart';
import 'package:tripline/features/favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;
import 'package:tripline/features/trips/widgets/destination_picker.dart';
import 'package:tripline/models/poi_search_result.dart';
import 'package:tripline/theme/app_theme.dart';

class _MockPoiRepo extends Mock implements PoiRepository {}

void main() {
  late _MockPoiRepo poiRepo;

  setUp(() => poiRepo = _MockPoiRepo());

  void stubSearch(Future<List<PoiSearchResult>> Function() answer) {
    when(
      () => poiRepo.searchPois(
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        region: any(named: 'region'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).thenAnswer((_) => answer());
  }

  Future<void> search(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [poiRepositoryProvider.overrideWithValue(poiRepo)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: DestinationPicker(
            destinations: const [],
            onAdd: (_) {},
            onRemove: (_) {},
            onReorder: (_, _) {},
          ),
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('dest-poi-search')), '東京');
    await tester.showKeyboard(find.byKey(const ValueKey('dest-poi-search')));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  testWidgets('大字級下搜尋提示縮短，不被截斷', (tester) async {
    Future<void> pump(double scale) => tester.pumpWidget(
      ProviderScope(
        overrides: [poiRepositoryProvider.overrideWithValue(poiRepo)],
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: DestinationPicker(
            destinations: const [],
            onAdd: (_) {},
            onRemove: (_) {},
            onReorder: (_, _) {},
          ),
        ),
      ),
    );

    await pump(1.0);
    expect(find.text('搜尋城市或景點'), findsOneWidget);
    await pump(2.0);
    expect(find.text('搜尋城市或景點'), findsNothing);
    expect(find.text('搜尋地點'), findsOneWidget);
  });

  testWidgets('搜尋失敗顯示人話文案（liveRegion），不外洩例外字串', (tester) async {
    stubSearch(() async => throw Exception('SECRET-trace'));
    await search(tester);

    expect(find.text('搜尋失敗，請稍後再試'), findsOneWidget);
    expect(find.textContaining('SECRET-trace'), findsNothing);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('dest-search-status')))
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  });

  testWidgets('地圖查詢額度用完時顯示額度訊息與恢復日期', (tester) async {
    stubSearch(
      () async => throw ApiError.fromResponse(503, {
        'error': {
          'code': 'MAPS_QUOTA_EXHAUSTED',
          'message': '本月查詢額度已用完',
          'reason': 'monthly_limit',
          'resumeAt': '2027-01-01T08:00:00.000Z',
          'resumeDate': '2027-01-01',
        },
      }),
    );
    await search(tester);

    expect(find.text('本月查詢額度已用完，1 月 1 日恢復'), findsOneWidget);
    expect(find.text('搜尋失敗，請稍後再試'), findsNothing);
  });

  testWidgets('查無結果顯示空狀態文案；再次搜尋有結果後文案消失', (tester) async {
    var empty = true;
    stubSearch(
      () async => empty
          ? const <PoiSearchResult>[]
          : const [PoiSearchResult(placeId: 'p1', name: '東京')],
    );
    await search(tester);
    expect(find.text('找不到符合的地點'), findsOneWidget);

    empty = false;
    await tester.showKeyboard(find.byKey(const ValueKey('dest-poi-search')));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('找不到符合的地點'), findsNothing);
    expect(find.byKey(const ValueKey('poi-result-p1')), findsOneWidget);
  });

  testWidgets('用鍵盤送出，沒有搜尋按鈕；清除文字後結果一起收起', (tester) async {
    stubSearch(() async => const [PoiSearchResult(placeId: 'p1', name: '東京')]);
    await search(tester);
    expect(find.byKey(const ValueKey('poi-result-p1')), findsOneWidget);
    expect(find.widgetWithText(ButtonStyleButton, '搜尋'), findsNothing);
    expect(find.byTooltip('搜尋'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('dest-poi-search')), '');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('poi-result-p1')), findsNothing);
  });

  testWidgets('離開搜尋後才回來的結果不顯示', (tester) async {
    final answer = Completer<List<PoiSearchResult>>();
    stubSearch(() => answer.future);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [poiRepositoryProvider.overrideWithValue(poiRepo)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: DestinationPicker(
            destinations: const [],
            onAdd: (_) {},
            onRemove: (_) {},
            onReorder: (_, _) {},
          ),
        ),
      ),
    );
    final field = find.byKey(const ValueKey('dest-poi-search'));
    await tester.tap(field);
    await tester.enterText(field, '東京');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.bySemanticsLabel('搜尋中'), findsOneWidget);

    await tester.tap(field);
    await tester.pump();
    await tester.tap(find.byTooltip('結束搜尋'));
    await tester.pump();
    expect(find.bySemanticsLabel('搜尋中'), findsNothing);

    answer.complete(const [PoiSearchResult(placeId: 'p1', name: '東京')]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('poi-result-p1')), findsNothing);
  });
}
