import 'package:geolocator/geolocator.dart';

const visitDueDays = 14;
const harvestSoonDays = 7;
const gpsAccuracyLimitM = 30;

typedef Coordinates = ({double latitude, double longitude});

Coordinates? farmCoordinates(Map<String, Object?> farm) {
  final latitude = double.tryParse('${farm['latitude']}');
  final longitude = double.tryParse('${farm['longitude']}');
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude.abs() > 90 ||
      longitude.abs() > 180) {
    return null;
  }
  return (latitude: latitude, longitude: longitude);
}

String formatDistance(double metres) {
  if (metres < 1000) return '${metres.round()} m away';
  return '${(metres / 1000).toStringAsFixed(metres < 10000 ? 1 : 0)} km away';
}

/// With no device position, the input stays in its original name order.
List<({T farm, double? distance})> farmsByDistance<T>(
  Iterable<T> farms, {
  required Coordinates? position,
  required Coordinates? Function(T) coordinatesOf,
  required String Function(T) nameOf,
}) {
  final rows = farms.map((farm) {
    final coordinates = position == null ? null : coordinatesOf(farm);
    final distance = coordinates == null
        ? null
        : Geolocator.distanceBetween(
            position!.latitude,
            position.longitude,
            coordinates.latitude,
            coordinates.longitude,
          );
    return (farm: farm, distance: distance);
  }).toList();
  if (position != null) {
    rows.sort((a, b) {
      final distanceOrder = (a.distance ?? double.infinity).compareTo(
        b.distance ?? double.infinity,
      );
      return distanceOrder != 0
          ? distanceOrder
          : nameOf(a.farm).compareTo(nameOf(b.farm));
    });
  }
  return rows;
}

// Compare calendar dates as UTC midnights to avoid DST changing the day count.
DateTime _calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

bool isVisitDue(Iterable<Object?> observedOn, DateTime today) {
  final day = _calendarDay(today);
  return !observedOn.any((value) {
    final date = DateTime.tryParse('$value');
    if (date == null) return false;
    final age = day.difference(_calendarDay(date)).inDays;
    return age >= 0 && age <= visitDueDays;
  });
}

int? daysUntilHarvest(Iterable<Object?> expectedDates, DateTime today) {
  final day = _calendarDay(today);
  int? soonest;
  for (final value in expectedDates) {
    final date = DateTime.tryParse('$value');
    if (date == null) continue;
    final days = _calendarDay(date).difference(day).inDays;
    if (days >= 0 &&
        days <= harvestSoonDays &&
        (soonest == null || days < soonest)) {
      soonest = days;
    }
  }
  return soonest;
}

typedef HarvestTotals = ({double kilograms, double sacks});

Map<Object, HarvestTotals> harvestTotalsByCrop(
  Iterable<Map<String, Object?>> activities,
) {
  final totals = <Object, HarvestTotals>{};
  for (final activity in activities) {
    final crop = activity['crop_record'];
    if (activity['activity_type'] != 'harvest' || crop == null) continue;
    final quantity = double.tryParse('${activity['quantity']}');
    if (quantity == null || !quantity.isFinite || quantity <= 0) continue;
    final previous = totals[crop] ?? (kilograms: 0.0, sacks: 0.0);
    switch (activity['unit']) {
      case 'kg':
        totals[crop] = (
          kilograms: previous.kilograms + quantity,
          sacks: previous.sacks,
        );
      case 'sacks':
        totals[crop] = (
          kilograms: previous.kilograms,
          sacks: previous.sacks + quantity,
        );
    }
  }
  return totals;
}

double? kilogramsPerHectare(HarvestTotals? harvest, Object? area) {
  final hectares = double.tryParse('$area');
  if (harvest == null ||
      harvest.kilograms <= 0 ||
      hectares == null ||
      !hectares.isFinite ||
      hectares <= 0) {
    return null;
  }
  final perHectare = harvest.kilograms / hectares;
  return perHectare.isFinite ? perHectare : null;
}

String formatLastSynced(DateTime syncedAt, DateTime now) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = syncedAt.toLocal();
  final age = _calendarDay(now.toLocal()).difference(_calendarDay(local)).inDays;
  final day = switch (age) {
    0 => 'today',
    1 => 'yesterday',
    _ => '${local.day} ${months[local.month - 1]}',
  };
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return 'Last synced $day, $hour:$minute';
}

bool isLowGpsAccuracy(double? metres) =>
    metres != null && metres > gpsAccuracyLimitM;
