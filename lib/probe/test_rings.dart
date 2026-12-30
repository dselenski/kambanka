import 'package:schedule/schedule.dart' hide IdSource;

import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import '../reminders/intakes.dart';

const _minute = 60 * 1000;

/// Пробните имена във временния запис: чисто смятане (BR9.2, BR9.3).
final class TestRings {
  const TestRings({required this.offsetAt, required this.ids});

  final UtcOffset offsetAt;
  final IdSource ids;

  /// Дали първият прием на някое пробно име е напред или още чака отговор.
  bool isWaiting(FirstRing record, int now) {
    final intakes = Intakes(record, offsetAt);
    return record.names.where((name) => name.isTest).any((name) {
      final first = _firstOf(intakes, name);
      return first != null &&
          first.limitAt > now &&
          !intakes.isAnswered(first, now);
    });
  }

  /// Записът с [count] имена в повече и първите им приеми, по ред.
  ({FirstRing record, List<PlannedIntake> intakes}) add(
    FirstRing? record, {
    required int count,
    required int everyMinutes,
    required int firstAfterMinutes,
    required int now,
    required String zone,
    RingTimes times = RingTimes.usual,
  }) {
    final base =
        record ??
        FirstRing(
          dataSetId: ids.newId(),
          personId: ids.newId(),
          checkedUntil: now,
        );
    final used = base.names.where((name) => name.isTest).length;
    // Часът в графика е цяла минута: закръгля се нагоре.
    final first =
        (now / _minute).ceil() * _minute + firstAfterMinutes * _minute;
    final added = [
      for (var i = 0; i < count; i++)
        _name(
          used + i + 1,
          at: first + i * everyMinutes * _minute,
          now: now,
          zone: zone,
        ),
    ];
    final changed = base.copyWith(
      names: [...base.names, ...added],
      times: times,
    );
    final intakes = Intakes(changed, offsetAt);
    return (
      record: changed,
      intakes: [for (final name in added) _firstOf(intakes, name)!],
    );
  }

  /// Записът без пробните имена, чакането и историята им, и колко са били.
  ({FirstRing record, int removed}) remove(FirstRing record) {
    final names = record.names.where((name) => !name.isTest).toList();
    bool isOwn(String intakeKey) {
      final key = IntakeKey.tryParse(intakeKey);
      return key == null || !(record.nameOf(key)?.isTest ?? false);
    }

    return (
      record: record.copyWith(
        names: names,
        // Кратките времена са само за пробата и не остават за истинските имена.
        times: RingTimes.usual,
        waits: [
          for (final wait in record.waits)
            if (isOwn(wait.intakeKey)) wait,
        ],
        entries: [
          for (final entry in record.entries)
            if (isOwn(entry.intakeKey)) entry,
        ],
      ),
      removed: record.names.length - names.length,
    );
  }

  PlannedIntake? _firstOf(Intakes intakes, MedicineName name) =>
      intakes.intakeOn(name, name.versions.first.time.fromDate);

  MedicineName _name(
    int number, {
    required int at,
    required int now,
    required String zone,
  }) {
    final local = DateTime.fromMillisecondsSinceEpoch(
      at + offsetAt(at) * 1000,
      isUtc: true,
    );
    return MedicineName(
      medicineId: ids.newId(),
      planId: ids.newId(),
      slotId: ids.newId(),
      name: 'проба $number',
      isTest: true,
      createdAt: now,
      versions: [
        NameTime(
          time: TimeVersion(
            planVersionId: ids.newId(),
            localTime: LocalTime(local.hour, local.minute),
            fromDate: LocalDate.at(at, offsetAt),
          ),
          zone: zone,
          createdAt: now,
        ),
      ],
    );
  }
}
