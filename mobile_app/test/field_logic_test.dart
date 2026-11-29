import 'package:flutter_test/flutter_test.dart';
import 'package:project4/field_logic.dart';

void main() {
  final today = DateTime(2026, 11, 29, 16);

  test('distance uses metres, decimal kilometres, then whole kilometres', () {
    expect(formatDistance(350.2), '350 m away');
    expect(formatDistance(1000), '1.0 km away');
    expect(formatDistance(1200), '1.2 km away');
    expect(formatDistance(9900), '9.9 km away');
    expect(formatDistance(10000), '10 km away');
    expect(formatDistance(12600), '13 km away');
  });

  test('farms sort by distance, then missing coordinates sort by name', () {
    final farms = <Map<String, Object?>>[
      {'name': 'A missing'},
      {'name': 'B far', 'latitude': '0.2', 'longitude': '0'},
      {'name': 'C near', 'latitude': 0.01, 'longitude': 0},
      {'name': 'D missing', 'latitude': 'NaN', 'longitude': 0},
    ];
    final sorted = farmsByDistance(
      farms.reversed,
      position: (latitude: 0, longitude: 0),
      coordinatesOf: farmCoordinates,
      nameOf: (farm) => farm['name'] as String,
    );
    expect(sorted.map((row) => row.farm['name']), [
      'C near',
      'B far',
      'A missing',
      'D missing',
    ]);
    expect(sorted.first.distance, closeTo(1113, 1));
    expect(sorted.last.distance, isNull);

    final unsorted = farmsByDistance(
      farms,
      position: null,
      coordinatesOf: farmCoordinates,
      nameOf: (farm) => farm['name'] as String,
    );
    expect(unsorted.map((row) => row.farm), farms);
    expect(unsorted.map((row) => row.distance), everyElement(isNull));
  });

  test('visit is due without an observation in the past 14 days', () {
    expect(isVisitDue(['2026-11-16'], today), isFalse);
    expect(isVisitDue(['2026-11-15'], today), isFalse);
    expect(isVisitDue(['2026-11-14'], today), isTrue);
    expect(isVisitDue([], today), isTrue);
    expect(isVisitDue(['2026-11-30', null], today), isTrue);
  });

  test('harvest window includes today through seven days from today', () {
    expect(daysUntilHarvest(['2026-11-29'], today), 0);
    expect(daysUntilHarvest(['2026-12-06'], today), 7);
    expect(daysUntilHarvest(['2026-12-07'], today), isNull);
    expect(daysUntilHarvest(['2026-11-28'], today), isNull);
    expect(daysUntilHarvest(['2026-12-06', '2026-12-02'], today), 3);
  });

  test('only GPS accuracy worse than 30 metres is low', () {
    expect(isLowGpsAccuracy(null), isFalse);
    expect(isLowGpsAccuracy(12), isFalse);
    expect(isLowGpsAccuracy(30), isFalse);
    expect(isLowGpsAccuracy(30.1), isTrue);
  });

  Map<String, Object?> harvest(Object crop, Object quantity, String unit) => {
    'activity_type': 'harvest',
    'crop_record': crop,
    'quantity': quantity,
    'unit': unit,
  };

  test('crop yield sums kilograms across harvests and keeps sacks separate', () {
    final totals = harvestTotalsByCrop([
      harvest('rice', '1840', 'kg'),
      harvest('rice', 5000, 'kg'),
      harvest('rice', 12, 'sacks'),
      harvest('rice', '8', 'sacks'),
      harvest('corn', 700, 'kg'),
      harvest('beans', 4, 'sacks'),
      {...harvest('rice', 100, 'kg'), 'activity_type': 'planting'},
    ]);
    expect(totals['rice'], (kilograms: 6840.0, sacks: 20.0));
    expect(kilogramsPerHectare(totals['rice'], '2.0'), 3420);
    expect(kilogramsPerHectare(totals['corn'], 2), 350);
    expect(kilogramsPerHectare(totals['beans'], 2), isNull);
  });

  test('crop yield is omitted for missing or zero farm area', () {
    const harvest = (kilograms: 800.0, sacks: 3.0);
    expect(kilogramsPerHectare(harvest, null), isNull);
    expect(kilogramsPerHectare(harvest, ''), isNull);
    expect(kilogramsPerHectare(harvest, 0), isNull);
  });

  test('last sync uses today, yesterday or the calendar date', () {
    final now = DateTime(2026, 11, 29, 19);
    expect(
      formatLastSynced(DateTime(2026, 11, 29, 16, 40).toUtc(), now),
      'Last synced today, 16:40',
    );
    expect(
      formatLastSynced(DateTime(2026, 11, 28, 16, 40), now),
      'Last synced yesterday, 16:40',
    );
    expect(
      formatLastSynced(DateTime(2026, 11, 12, 6, 4), now),
      'Last synced 12 Nov, 06:04',
    );
  });

  test('last sync becomes yesterday at local midnight', () {
    final syncedAt = DateTime(2026, 12, 31, 23, 59).toUtc();
    expect(
      formatLastSynced(syncedAt, DateTime(2026, 12, 31, 23, 59, 59)),
      'Last synced today, 23:59',
    );
    expect(
      formatLastSynced(syncedAt, DateTime(2027)),
      'Last synced yesterday, 23:59',
    );
  });
}
