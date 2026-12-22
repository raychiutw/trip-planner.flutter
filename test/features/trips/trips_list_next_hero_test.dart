import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tripline/app/my_trips.dart';
import 'package:tripline/app/clock.dart';
import 'package:tripline/features/trips/trip_card.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/theme/app_theme.dart';
import 'package:tripline/theme/tokens.dart';
import 'package:tripline/ui/tp_brand_hero.dart';

const _okinawa = TripSummary(
  tripId: 'okinawa-2026',
  name: 'okinawa-2026',
  title: '2026 沖繩自駕五日遊',
  countries: 'JP',
  totalDays: 5,
  memberCount: 4,
  startDate: '2026-07-01',
  endDate: '2026-07-05',
);
const _seoul = TripSummary(
  tripId: 'seoul-food',
  name: 'seoul-food',
  title: '首爾美食三日',
  countries: 'KR',
  totalDays: 3,
  startDate: '2026-09-12',
  endDate: '2026-09-14',
);
const _kyotoPast = TripSummary(
  tripId: 'kyoto-spring',
  name: 'kyoto-spring',
  title: '京都賞櫻',
  countries: 'JP',
  totalDays: 4,
  startDate: '2026-03-28',
  endDate: '2026-03-31',
);

final _now = DateTime.utc(2026, 6, 19, 3);

Widget _app(List<TripSummary> trips, {ThemeData? theme}) {
  final router = GoRouter(
    initialLocation: '/trips',
    routes: [
      GoRoute(
        path: '/trips',
        builder: (context, state) => const TripsListScreen(),
      ),
      GoRoute(
        path: '/trips/:tripId',
        builder: (context, state) =>
            Scaffold(body: Text('detail:${state.pathParameters['tripId']}')),
      ),
      GoRoute(
        path: '/new-trip',
        builder: (context, state) => const Scaffold(body: Text('new-trip')),
      ),
    ],
  );
  addTearDown(router.dispose);
  return ProviderScope(
    overrides: [
      myTripsProvider.overrideWith((ref) => Stream.value(trips)),
      clockProvider.overrideWithValue(() => _now),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.light(),
      routerConfig: router,
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  List<TripSummary> trips, {
  ThemeData? theme,
  Size size = const Size(390, 1600),
  double textScale = 1,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(_app(trips, theme: theme));
  await tester.pumpAndSettle();
}

final _hero = find.byKey(const ValueKey('trips-next-hero'));

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return la > lb ? (la + .05) / (lb + .05) : (lb + .05) / (la + .05);
}

void main() {
  group('下一趟 hero', () {
    testWidgets('最近一趟即將出發的行程以品牌 hero 呈現，倒數是唯一實心格', (tester) async {
      await _pump(tester, const [_seoul, _kyotoPast, _okinawa]);

      expect(_hero, findsOneWidget);
      final brandHero = tester.widget<TpBrandHero>(
        find.descendant(of: _hero, matching: find.byType(TpBrandHero)),
      );
      expect(brandHero.title, '2026 沖繩自駕五日遊');
      expect(brandHero.eyebrow, '下一趟 · 日本');
      expect(brandHero.subtitle, '7/1（三）– 7/5（日）· 4 位旅伴');
      expect(brandHero.stats.map((s) => '${s.label} ${s.value}'), [
        '天數 5 天',
        '旅伴 4 人',
        '出發倒數 12 天',
      ]);
      expect(brandHero.stats.where((s) => s.emphasized).map((s) => s.label), [
        '出發倒數',
      ]);

      expect(find.byType(TripCard), findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byType(TripCard),
          matching: find.text('2026 沖繩自駕五日遊'),
        ),
        findsNothing,
      );
      expect(find.text('其他行程'), findsOneWidget);
      expect(
        tester.getRect(_hero).bottom,
        lessThan(tester.getTopLeft(find.text('其他行程')).dy),
      );
      expect(
        tester.getTopLeft(find.text('其他行程')).dy,
        lessThan(tester.getTopLeft(find.byType(TripCard).first).dy),
      );
    });

    testWidgets('320pt 與最大字級時統計格各佔一列，標籤與數值同一行', (tester) async {
      await _pump(
        tester,
        const [_seoul, _okinawa],
        size: const Size(320, 568),
        textScale: 3.2,
      );
      expect(tester.takeException(), isNull);
      final hero = tester.getRect(_hero);
      Rect? previous;
      for (final label in ['天數', '旅伴', '出發倒數']) {
        final cell = tester.getRect(
          find.byKey(ValueKey('tp-brand-hero-stat-$label')),
        );
        expect(cell.left, closeTo(hero.left + 20, 0.1), reason: label);
        expect(cell.right, closeTo(hero.right - 20, 0.1), reason: label);
        if (previous != null) {
          expect(cell.top - previous.bottom, closeTo(8, 0.1), reason: label);
        }
        previous = cell;
      }
    });

    testWidgets('一般字級時統計格仍並排', (tester) async {
      await _pump(tester, const [_seoul, _okinawa]);
      final tops = {
        for (final label in ['天數', '旅伴', '出發倒數'])
          tester.getRect(find.byKey(ValueKey('tp-brand-hero-stat-$label'))).top,
      };
      expect(tops, hasLength(1));
    });

    testWidgets('點 hero 進入該行程', (tester) async {
      await _pump(tester, const [_seoul, _okinawa]);

      await tester.tap(find.text('2026 沖繩自駕五日遊'));
      await tester.pumpAndSettle();

      expect(find.text('detail:okinawa-2026'), findsOneWidget);
    });

    testWidgets('hero 讀成一顆按鈕，有行程選項', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, const [_seoul, _okinawa]);

      expect(
        tester.getSemantics(find.byKey(const ValueKey('trips-next-hero-open'))),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasLongPressAction: true,
          label: '下一趟：2026 沖繩自駕五日遊，7/1（三）– 7/5（日）· 4 位旅伴，出發倒數 12 天',
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('trip-card-more-okinawa-2026')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('trip-menu-share-okinawa-2026')),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('都已結束或沒日期 → 沒有 hero，也沒有「其他行程」小標', (tester) async {
      await _pump(tester, const [
        _kyotoPast,
        TripSummary(tripId: 'undated', name: 'undated', title: '還沒排日期'),
      ]);

      expect(_hero, findsNothing);
      expect(find.text('其他行程'), findsNothing);
      expect(find.byType(TripCard), findsNWidgets(2));
    });

    testWidgets('只有一趟行程且是下一趟 → 只有 hero，沒有「其他行程」小標', (tester) async {
      await _pump(tester, const [_okinawa]);

      expect(_hero, findsOneWidget);
      expect(find.byType(TripCard), findsNothing);
      expect(find.text('其他行程'), findsNothing);
    });

    testWidgets('已歸檔分頁不顯示 hero', (tester) async {
      await _pump(tester, const [
        _okinawa,
        TripSummary(
          tripId: 'old',
          name: 'old',
          title: '舊行程',
          startDate: '2026-07-02',
          archivedAt: '2026-06-01T00:00:00Z',
        ),
      ]);
      await tester.tap(find.text('已歸檔'));
      await tester.pumpAndSettle();

      expect(_hero, findsNothing);
      expect(find.byType(TripCard), findsOneWidget);
    });

    testWidgets('搜尋排除原本的下一趟時，hero 改從搜尋結果挑', (tester) async {
      await _pump(tester, const [_seoul, _okinawa]);

      await tester.enterText(
        find.byKey(const ValueKey('trips-search-field')),
        '首爾',
      );
      await tester.pumpAndSettle();

      expect(find.text('2026 沖繩自駕五日遊'), findsNothing);
      expect(find.byType(TripCard), findsNothing);
      expect(
        find.descendant(of: _hero, matching: find.text('首爾美食三日')),
        findsOneWidget,
      );
    });
  });

  group('色帶卡', () {
    testWidgets('其他行程上方是目的地色帶：品牌漸層與國家名', (tester) async {
      await _pump(tester, const [_okinawa, _seoul]);

      final band = find.byKey(const ValueKey('trip-card-band-seoul-food'));
      expect(band, findsOneWidget);
      expect(
        find.descendant(of: band, matching: find.text('韓國 · 3 天')),
        findsOneWidget,
      );
      final context = tester.element(band);
      final scheme = Theme.of(context).colorScheme;
      final decoration =
          tester.widget<DecoratedBox>(band).decoration as BoxDecoration;
      expect(decoration.gradient?.colors, [
        scheme.primaryContainer,
        scheme.tintSubtle,
      ]);
      expect(find.text('9/12（六）– 9/14（一）'), findsOneWidget);
    });

    testWidgets('已結束行程的色帶改中性底並寫「已結束」，即將出發的不寫', (tester) async {
      await _pump(tester, const [_okinawa, _seoul, _kyotoPast]);

      final ended = find.byKey(const ValueKey('trip-card-band-kyoto-spring'));
      final upcoming = find.byKey(const ValueKey('trip-card-band-seoul-food'));
      expect(
        find.descendant(of: ended, matching: find.text('已結束')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: upcoming, matching: find.text('已結束')),
        findsNothing,
      );
      final decoration =
          tester.widget<DecoratedBox>(ended).decoration as BoxDecoration;
      expect(decoration.gradient, isNull);
    });

    for (final entry in {
      '淺色': AppTheme.light(),
      '深色': AppTheme.dark(),
      '淺色＋提高對比': AppTheme.light(highContrast: true),
      '深色＋提高對比': AppTheme.dark(highContrast: true),
    }.entries) {
      testWidgets('${entry.key}：色帶文字對比 ≥4.5', (tester) async {
        await _pump(tester, const [
          _okinawa,
          _seoul,
          _kyotoPast,
        ], theme: entry.value);

        final scheme = entry.value.colorScheme;
        for (final id in ['seoul-food', 'kyoto-spring']) {
          final band = find.byKey(ValueKey('trip-card-band-$id'));
          final decoration =
              tester.widget<DecoratedBox>(band).decoration as BoxDecoration;
          final backgrounds =
              decoration.gradient?.colors
                  .map((c) => Color.alphaBlend(c, scheme.surface))
                  .toList() ??
              [decoration.color!];
          final texts = tester.widgetList<Text>(
            find.descendant(of: band, matching: find.byType(Text)),
          );
          expect(texts, isNotEmpty);
          for (final text in texts) {
            final pill = find.ancestor(
              of: find.byWidget(text),
              matching: find.byKey(ValueKey('trip-card-status-$id')),
            );
            final behind = pill.evaluate().isEmpty
                ? backgrounds
                : [
                    ((tester.widget<DecoratedBox>(pill).decoration
                            as BoxDecoration)
                        .color!),
                  ];
            for (final bg in behind) {
              expect(
                _contrast(Color.alphaBlend(text.style!.color!, bg), bg),
                greaterThanOrEqualTo(4.5),
                reason: '$id「${text.data}」',
              );
            }
          }
        }
      });
    }
  });

  group('空狀態', () {
    testWidgets('柔褐插圖＋唯一一顆實心「建立行程」', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, const []);

      final empty = find.byKey(const ValueKey('trips-empty-state'));
      expect(empty, findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        find.descendant(of: empty, matching: find.byType(FilledButton)),
        findsOneWidget,
      );
      expect(find.text('建立行程'), findsOneWidget);
      final art = find.byKey(const ValueKey('trips-empty-art'));
      expect(art, findsOneWidget);
      expect(
        find.ancestor(of: art, matching: find.byType(ExcludeSemantics)),
        findsWidgets,
      );
      expect(
        tester.getSemantics(find.text('尚無行程')),
        matchesSemantics(isHeader: true, label: '尚無行程'),
      );
      semantics.dispose();

      await tester.tap(find.byKey(const ValueKey('trips-empty-create')));
      await tester.pumpAndSettle();
      expect(find.text('new-trip'), findsOneWidget);
    });
  });
}
