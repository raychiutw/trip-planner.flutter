import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/api/trip_repository.dart';
import 'package:tripline/features/trips/edit/edit_trip_controller.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/destination_input.dart';
import 'package:tripline/models/trip.dart';

class _MockTripRepo extends Mock implements TripRepository {}

const _trip = Trip(
  id: 'okinawa',
  name: 'Okinawa',
  title: '原標題',
  description: '原描述',
  lang: 'zh-TW',
  published: true,
  destinations: [TripDestination(name: '那霸', lat: 26.2, lng: 127.6)],
);

const _days = [
  TripDay(id: 11, dayNum: 1, date: '2026-04-23', title: '抵達日', version: 1),
  TripDay(id: 12, dayNum: 2, date: '2026-04-24', title: '北部', version: 1),
];

Future<void> _flush() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(() => registerFallbackValue(<DestinationInput>[]));

  late _MockTripRepo repo;
  setUp(() => repo = _MockTripRepo());

  ProviderContainer makeC([Trip trip = _trip]) {
    // 表單種子走一次性 fetchTrip(非 SWR stream)。
    when(() => repo.fetchTrip(any())).thenAnswer((_) async => trip);
    when(() => repo.fetchDaySummaries(any())).thenAnswer((_) async => _days);
    final c = ProviderContainer(
      overrides: [tripRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<EditTripController> loaded(ProviderContainer c) async {
    // 持續 listener 讓 autoDispose controller 撐過 async _load。
    c.listen(editTripControllerProvider('okinawa'), (_, _) {});
    final ctrl = c.read(editTripControllerProvider('okinawa').notifier);
    await _flush();
    return ctrl;
  }

  test('build 帶入初值', () async {
    final c = makeC();
    await loaded(c);
    final s = c.read(editTripControllerProvider('okinawa'));
    expect(s.loading, isFalse);
    expect(s.title, '原標題');
    expect(s.description, '原描述');
    expect(s.published, isTrue);
    expect(s.destinations.single.name, '那霸');
    expect(s.days.map((d) => d.displayTitle), ['2026-04-23', '2026-04-24']);
  });

  test('改 title → save 送 diff(只 title)', () async {
    when(
      () => repo.updateTrip(
        any(),
        name: any(named: 'name'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        published: any(named: 'published'),
        dataSource: any(named: 'dataSource'),
        lang: any(named: 'lang'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((_) async {});

    final c = makeC();
    final ctrl = await loaded(c);
    ctrl.setTitle('新標題');
    await ctrl.save();

    expect(c.read(editTripControllerProvider('okinawa')).saved, isTrue);
    verify(
      () => repo.updateTrip(
        'okinawa',
        title: '新標題',
        description: null, // 未改 → 不送(diff-only)
        lang: null,
        published: null,
        destinations: null,
      ),
    ).called(1);
  });

  test('標題清空 → state.titleBlank 為 true（觸發重建），還原後回 false', () async {
    final c = makeC();
    final ctrl = await loaded(c);
    expect(c.read(editTripControllerProvider('okinawa')).titleBlank, isFalse);

    ctrl.setTitle('  ');
    expect(c.read(editTripControllerProvider('okinawa')).titleBlank, isTrue);

    ctrl.restoreTitle();
    expect(c.read(editTripControllerProvider('okinawa')).titleBlank, isFalse);
  });

  test('改回原值 → hasChanges false、save 不打 API', () async {
    final c = makeC();
    final ctrl = await loaded(c);
    ctrl.setTitle('改了');
    ctrl.setTitle('原標題'); // 改回原值
    await ctrl.save();
    expect(c.read(editTripControllerProvider('okinawa')).saved, isTrue);
    verifyNever(
      () => repo.updateTrip(
        any(),
        name: any(named: 'name'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        published: any(named: 'published'),
        dataSource: any(named: 'dataSource'),
        lang: any(named: 'lang'),
        destinations: any(named: 'destinations'),
      ),
    );
  });

  test('destinations 改 → save 送 destinations', () async {
    when(
      () => repo.updateTrip(
        any(),
        name: any(named: 'name'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        published: any(named: 'published'),
        dataSource: any(named: 'dataSource'),
        lang: any(named: 'lang'),
        destinations: any(named: 'destinations'),
      ),
    ).thenAnswer((_) async {});

    final c = makeC();
    final ctrl = await loaded(c);
    ctrl.addDestination(const DestinationInput(name: '石垣島'));
    await ctrl.save();

    verify(
      () => repo.updateTrip(
        'okinawa',
        title: any(named: 'title'),
        description: any(named: 'description'),
        lang: any(named: 'lang'),
        published: any(named: 'published'),
        destinations: any(named: 'destinations'),
      ),
    ).called(1);
  });

  test('無變更 → save 不打 API,直接 saved', () async {
    final c = makeC();
    final ctrl = await loaded(c);
    await ctrl.save();

    expect(c.read(editTripControllerProvider('okinawa')).saved, isTrue);
    verifyNever(
      () => repo.updateTrip(
        any(),
        name: any(named: 'name'),
        title: any(named: 'title'),
        description: any(named: 'description'),
        countries: any(named: 'countries'),
        destinationCountries: any(named: 'destinationCountries'),
        published: any(named: 'published'),
        dataSource: any(named: 'dataSource'),
        lang: any(named: 'lang'),
        destinations: any(named: 'destinations'),
      ),
    );
  });

  group('國家（#1838）', () {
    const jpTrip = Trip(
      id: 'okinawa',
      name: 'Okinawa',
      title: '原標題',
      description: '原描述',
      lang: 'zh-TW',
      published: true,
      countries: 'JP',
      destinations: [TripDestination(name: '那霸', lat: 26.2, lng: 127.6)],
    );

    void stubUpdate() {
      when(
        () => repo.updateTrip(
          any(),
          name: any(named: 'name'),
          title: any(named: 'title'),
          description: any(named: 'description'),
          countries: any(named: 'countries'),
          destinationCountries: any(named: 'destinationCountries'),
          published: any(named: 'published'),
          dataSource: any(named: 'dataSource'),
          lang: any(named: 'lang'),
          destinations: any(named: 'destinations'),
        ),
      ).thenAnswer((_) async {});
    }

    String? sentCountries() =>
        verify(
              () => repo.updateTrip(
                any(),
                name: any(named: 'name'),
                title: any(named: 'title'),
                description: any(named: 'description'),
                countries: captureAny(named: 'countries'),
                destinationCountries: any(named: 'destinationCountries'),
                published: any(named: 'published'),
                dataSource: any(named: 'dataSource'),
                lang: any(named: 'lang'),
                destinations: any(named: 'destinations'),
              ),
            ).captured.single
            as String?;

    test('帶入既有國家；沒改國家就不送 countries', () async {
      stubUpdate();
      final c = makeC(jpTrip);
      final ctrl = await loaded(c);
      expect(c.read(editTripControllerProvider('okinawa')).countries, ['JP']);
      ctrl.setTitle('新標題');
      await ctrl.save();
      expect(sentCountries(), isNull);
    });

    test('從常去國家加一個 → 送出合併後的國家', () async {
      stubUpdate();
      final c = makeC(jpTrip);
      final ctrl = await loaded(c);
      ctrl.addCountry('TH');
      expect(ctrl.unsentFields, contains(EditField.countries));
      await ctrl.save();
      expect(sentCountries(), 'JP,TH');
      expect(c.read(editTripControllerProvider('okinawa')).saved, isTrue);
    });

    test('新增目的地時重新建議國家，保留手動選的', () async {
      stubUpdate();
      final c = makeC(jpTrip);
      final ctrl = await loaded(c);
      ctrl.addCountry('TH');
      ctrl.addDestination(const DestinationInput(name: '首爾', country: 'KR'));
      expect(c.read(editTripControllerProvider('okinawa')).countries, [
        'JP',
        'KR',
        'TH',
      ]);
    });

    test('手動移除的國家，再加同國目的地也不會加回來', () async {
      final c = makeC(jpTrip);
      final ctrl = await loaded(c);
      ctrl.removeCountry('JP');
      ctrl.addDestination(const DestinationInput(name: '大阪', country: 'JP'));
      expect(c.read(editTripControllerProvider('okinawa')).countries, isEmpty);
    });

    test('移除所有國家 → 送空字串清空', () async {
      stubUpdate();
      final c = makeC(jpTrip);
      final ctrl = await loaded(c);
      ctrl.removeCountry('JP');
      await ctrl.save();
      expect(sentCountries(), '');
    });

    test('既有國家不在清單內：不動它，除非使用者改國家', () async {
      stubUpdate();
      final c = makeC(
        const Trip(
          id: 'okinawa',
          name: 'Okinawa',
          title: '原標題',
          countries: 'Japan',
          destinations: [],
        ),
      );
      final ctrl = await loaded(c);
      expect(c.read(editTripControllerProvider('okinawa')).countries, isEmpty);
      ctrl.setTitle('新標題');
      await ctrl.save();
      expect(sentCountries(), isNull);
    });
  });

  group('重開後移除目的地，國家跟著移除（trip-planner#1891）', () {
    const kyoto = TripDestination(name: '京都', country: 'JP');
    const nara = TripDestination(name: '奈良', country: 'JP');
    const busan = TripDestination(name: '釜山', country: 'KR');
    const unknown = TripDestination(name: '某地');

    Trip trip(
      String countries,
      String? destinationCountries,
      List<TripDestination> destinations,
    ) => Trip(
      id: 'okinawa',
      name: 'Okinawa',
      title: '原標題',
      countries: countries,
      destinationCountries: destinationCountries,
      destinations: destinations,
    );

    setUp(() {
      when(
        () => repo.updateTrip(
          any(),
          title: any(named: 'title'),
          countries: any(named: 'countries'),
          destinationCountries: any(named: 'destinationCountries'),
          destinations: any(named: 'destinations'),
        ),
      ).thenAnswer((_) async {});
    });

    List<Object?> sent() => verify(
      () => repo.updateTrip(
        any(),
        title: any(named: 'title'),
        countries: captureAny(named: 'countries'),
        destinationCountries: captureAny(named: 'destinationCountries'),
        destinations: any(named: 'destinations'),
      ),
    ).captured;

    Future<(EditTripController, EditTripState Function())> open(Trip t) async {
      final c = makeC(t);
      final ctrl = await loaded(c);
      return (ctrl, () => c.read(editTripControllerProvider('okinawa')));
    }

    test('移除某國唯一的目的地：該國從行程國家移除並送出', () async {
      final (ctrl, state) = await open(trip('JP,KR', 'JP,KR', [kyoto, busan]));
      ctrl.removeDestination(1);
      expect(state().countries, ['JP']);
      expect(state().suggestedCountries, ['JP']);
      await ctrl.save();
      expect(sent(), ['JP', 'JP']);
      expect(state().destinations.single.country, 'JP');
    });

    test('同國還有其他目的地：保留', () async {
      final (ctrl, state) = await open(trip('JP', 'JP', [kyoto, nara]));
      ctrl.removeDestination(0);
      expect(state().countries, ['JP']);
      await ctrl.save();
      expect(sent(), [null, null]);
    });

    test('使用者手動加的國家：不會被自動移除', () async {
      final (ctrl, state) = await open(trip('JP,KR', 'JP', [kyoto, busan]));
      ctrl.removeDestination(1);
      expect(state().countries, ['JP', 'KR']);
      await ctrl.save();
      expect(sent(), [null, null]);
    });

    test('舊 api 沒有國家欄位：照舊只增不減', () async {
      final (ctrl, state) = await open(
        trip('JP,KR', null, const [
          TripDestination(name: '京都'),
          TripDestination(name: '釜山'),
        ]),
      );
      ctrl.removeDestination(1);
      ctrl.removeDestination(0);
      expect(state().countries, ['JP', 'KR']);
      await ctrl.save();
      expect(sent(), [null, null]);
    });

    test('剩下的目的地沒有國家資料：不確定是否同國，保留', () async {
      final (ctrl, state) = await open(trip('JP', 'JP', [kyoto, unknown]));
      ctrl.removeDestination(0);
      expect(state().countries, ['JP']);
    });

    test('只是打開表單：國家沒有對應的目的地也不移除、不算變更', () async {
      final (ctrl, state) = await open(trip('KR,JP', 'JP,KR', [kyoto]));
      expect(state().countries, ['KR', 'JP']);
      expect(ctrl.hasChanges, isFalse);
    });

    test('使用者拿掉過的國家：重開後不會由既有目的地加回來', () async {
      final (ctrl, state) = await open(trip('JP', 'JP', [kyoto, busan]));
      expect(state().countries, ['JP']);
      expect(ctrl.hasChanges, isFalse);
    });

    test('新目的地帶入的國家記為由目的地帶入，手動加的不記', () async {
      final (ctrl, _) = await open(trip('JP', 'JP', [kyoto]));
      ctrl.addCountry('TH');
      ctrl.addDestination(const DestinationInput(name: '首爾', country: 'KR'));
      await ctrl.save();
      expect(sent(), ['JP,KR,TH', 'JP,KR']);
    });

    test('來源不明的既有國家，加同國目的地後仍不算由目的地帶入', () async {
      final (ctrl, _) = await open(trip('JP', null, const []));
      ctrl.addDestination(const DestinationInput(name: '大阪', country: 'JP'));
      ctrl.addCountry('TH');
      await ctrl.save();
      expect(sent(), ['JP,TH', '']);
    });

    test('拿掉再手動加回的國家改算手動，國家沒變也要存', () async {
      final (ctrl, state) = await open(trip('JP', 'JP', [kyoto]));
      ctrl.removeCountry('JP');
      ctrl.addCountry('JP');
      expect(ctrl.unsentFields, contains(EditField.countries));
      await ctrl.save();
      expect(sent(), ['JP', '']);
      ctrl.removeDestination(0);
      expect(state().countries, ['JP']);
    });
  });
}
