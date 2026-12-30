import 'package:schedule/schedule.dart' hide IdSource;

import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import 'intakes.dart';

/// „Запази“ на екран 10: ново име или смяна на името и часа (W2, W3).
final class NameChange {
  const NameChange({
    required this.name,
    required this.time,
    required this.zone,
    required this.now,
    required this.offsetAt,
    required this.ids,
  });

  final String name;
  final LocalTime time;
  final String zone;
  final int now;
  final UtcOffset offsetAt;
  final IdSource ids;

  /// Новият запис, цял. [record] е null, когато това е първото име.
  FirstRing applyTo(FirstRing? record) {
    final base =
        record ??
        FirstRing(
          dataSetId: ids.newId(),
          personId: ids.newId(),
          checkedUntil: now,
        );
    final own = base.ownName;
    final names = own == null
        ? [...base.names, _newName()]
        : [
            for (final one in base.names)
              identical(one, own) ? _changed(base, own) : one,
          ];
    final changed = base.copyWith(names: names);
    // Приемът с нов час вече не чака по стария (BR2.5).
    return changed.copyWith(waits: Intakes(changed, offsetAt).waitsAt(now));
  }

  MedicineName _newName() => MedicineName(
    medicineId: ids.newId(),
    planId: ids.newId(),
    slotId: ids.newId(),
    name: name,
    createdAt: now,
    versions: [_version(firstDate(time, now: now, offsetAt: offsetAt))],
  );

  MedicineName _changed(FirstRing record, MedicineName own) {
    final intakes = Intakes(record, offsetAt);
    final today = intakes.intakeOn(own, LocalDate.at(now, offsetAt));
    final from = own
        .schedule(offsetAt)
        .changeDate(
          time,
          now: now,
          todayAnswered: today != null && intakes.isAnswered(today, now),
        );
    return own.copyWith(
      name: name,
      versions: from == null ? null : [...own.versions, _version(from)],
    );
  }

  NameTime _version(LocalDate from) => NameTime(
    time: TimeVersion(
      planVersionId: ids.newId(),
      localTime: time,
      fromDate: from,
    ),
    zone: zone,
    createdAt: now,
  );
}
