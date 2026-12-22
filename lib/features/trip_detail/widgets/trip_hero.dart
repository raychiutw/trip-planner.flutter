import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/day.dart';
import '../../../models/display_format.dart';
import '../../../models/expense_draft.dart' show formatMoney;
import '../../../models/expense_settlement.dart' show totalSpend;
import '../../../models/trip.dart';
import '../../../models/trip_countdown.dart';
import '../../../models/trip_countries.dart';
import '../../../ui/tp_brand_hero.dart';
import '../../expense/expense_providers.dart';
import '../trip_providers.dart';

class TripHero extends ConsumerWidget {
  const TripHero({
    super.key,
    required this.tripId,
    required this.title,
    required this.trip,
    required this.days,
    this.titleTrailing,
  });

  final String tripId;
  final String title;
  final Trip? trip;
  final List<TripDay> days;
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = this.trip;
    final now = ref.watch(tripClockProvider)();
    final countdown = tripCountdown(
      startDate: trip?.startDate,
      endDate: trip?.endDate,
      today: tripLocalToday(
        now,
        timeZone: tripTimeZone(tripId: tripId, countries: trip?.countries),
      ),
    );
    final countdownStat = countdown == null
        ? null
        : tripCountdownStat(countdown);
    final currencies = ref.watch(expenseCurrenciesProvider);
    final spent = ref
        .watch(expenseLedgerProvider(tripId))
        .when(
          data: (ledger) {
            final totals = totalSpend(ledger);
            if (totals.isEmpty) {
              return formatMoney(0, ledger.settings.homeCurrency, currencies);
            }
            final first = formatMoney(
              totals.first.amount,
              totals.first.currency,
              currencies,
            );
            return totals.length == 1 ? first : '$first 等';
          },
          loading: () => '—',
          error: (_, _) => '—',
        );
    return TpBrandHero(
      eyebrowIcon: CupertinoIcons.location_solid,
      eyebrow: _eyebrow(trip),
      title: title,
      titleTrailing: titleTrailing,
      subtitle: _subtitle(trip),
      stats: [
        TpBrandHeroStat(
          label: '停留點',
          value: '${days.fold(0, (sum, day) => sum + day.timeline.length)}',
        ),
        TpBrandHeroStat(label: '已記帳', value: spent),
        if (countdownStat != null)
          TpBrandHeroStat(
            label: countdownStat.label,
            value: countdownStat.value,
            emphasized: true,
          ),
      ],
    );
  }

  static String? _eyebrow(Trip? trip) {
    if (trip == null) return null;
    final parts = [
      ...{
        for (final d in trip.destinations)
          if (d.name.trim().isNotEmpty) d.name.trim(),
      }.take(2),
      ...parseTripCountries(trip.countries).map(countryName),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static String? _subtitle(Trip? trip) {
    if (trip == null) return null;
    final dates = formatTripDateRange(trip.startDate, trip.endDate);
    final members = trip.memberCount;
    final company = members != null && members > 0 ? '$members 位旅伴' : null;
    if (dates == null) return company;
    return company == null ? dates : '$dates· $company';
  }
}
