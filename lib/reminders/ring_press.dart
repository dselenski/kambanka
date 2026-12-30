import 'package:schedule/schedule.dart';

import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import 'intakes.dart';

/// Какво е натиснато. Останалите действия от К2 идват с U7.
enum PressAction { taken, silence, noAnswer, undo }

/// Прием в едно натискане.
typedef PressedIntake = ({
  String intakeKey,
  String planVersionId,
  int plannedAt,
});

/// Натискане или настъпила граница, записани от Ringer (К2).
final class RingPress {
  const RingPress({
    required this.pressNumber,
    required this.dataSetId,
    required this.action,
    required this.intakes,
    required this.pressedAt,
    this.elapsedMs,
    this.takenAt,
    this.undoesPressNumber,
  });

  factory RingPress.fromJson(JsonMap json) => switch (json) {
    {
      'pressNumber': final int pressNumber,
      'dataSetId': final String dataSetId,
      'action': final String action,
      'intakes': final List<Object?> intakes,
      'pressedAt': final int pressedAt,
    } =>
      RingPress(
        pressNumber: pressNumber,
        dataSetId: dataSetId,
        action: PressAction.values.asNameMap()[action],
        intakes: [for (final intake in intakes) _intake(intake)],
        pressedAt: pressedAt,
        elapsedMs: json['elapsedMs'] as int?,
        takenAt: json['takenAt'] as int?,
        undoesPressNumber: json['undoesPressNumber'] as int?,
      ),
    _ => throw const FormatException('Сгрешено натискане.'),
  };

  static PressedIntake _intake(Object? json) => switch (json) {
    {
      'intakeKey': final String intakeKey,
      'planVersionId': final String planVersionId,
      'plannedAt': final int plannedAt,
    } =>
      (
        intakeKey: intakeKey,
        planVersionId: planVersionId,
        plannedAt: plannedAt,
      ),
    _ => throw const FormatException('Сгрешен прием в натискане.'),
  };

  final int pressNumber;
  final String dataSetId;

  /// null за действие, което тази версия не познава.
  final PressAction? action;
  final List<PressedIntake> intakes;
  final int pressedAt;

  /// Времето от пускането на телефона до натискането.
  final int? elapsedMs;
  final int? takenAt;
  final int? undoesPressNumber;
}

/// Прилага натисканията по ред: редовете, чакането и номера на последното
/// (BR5.3). Връща и броя на натиснатите приеми, чието име вече го няма.
({FirstRing record, int unknown}) applyPresses(
  FirstRing record,
  List<RingPress> presses, {
  required String zone,
  required UtcOffset offsetAt,
}) {
  var unknown = 0;
  for (final press in presses) {
    if (press.dataSetId != record.dataSetId ||
        press.pressNumber <= record.lastPressNumber) {
      continue;
    }
    for (final pressed in press.intakes) {
      final intakes = Intakes(record, offsetAt);
      final key = IntakeKey.tryParse(pressed.intakeKey);
      final intake = key == null ? null : intakes.intakeFor(key);
      if (intake == null) {
        unknown++;
        continue;
      }
      record = _apply(intakes, intake, press, pressed, zone);
    }
    record = record.copyWith(lastPressNumber: press.pressNumber);
  }
  return (record: record, unknown: unknown);
}

FirstRing _apply(
  Intakes intakes,
  PlannedIntake intake,
  RingPress press,
  PressedIntake pressed,
  String zone,
) {
  final record = intakes.record;
  // Решава действащият ред към момента на натискането, а не към сега.
  final active = intakes.activeEntry(intake, press.pressedAt);
  final isTaken = active?.state == IntakeState.taken;

  FirstRing withEntry(IntakeState state, {int? takenAt}) => record.copyWith(
    entries: [
      ...record.entries,
      IntakeEntry(
        intakeKey: pressed.intakeKey,
        planVersionId: pressed.planVersionId,
        state: state,
        plannedAt: pressed.plannedAt,
        takenAt: takenAt,
        zone: zone,
        recordedAt: press.pressedAt,
        pressNumber: press.pressNumber,
      ),
    ],
  );

  switch (press.action) {
    case PressAction.taken when !isTaken:
      return withEntry(
        IntakeState.taken,
        takenAt: press.takenAt ?? press.pressedAt,
      );
    case PressAction.noAnswer
        when !isTaken && !_isSameMiss(active, press, pressed):
      return withEntry(IntakeState.noAnswer);
    case PressAction.undo
        when isTaken && active!.pressNumber == press.undoesPressNumber:
      final undone = withEntry(IntakeState.waiting);
      // Прием, чийто нов час още предстои, не е в тишина.
      return pressed.plannedAt > press.pressedAt
          ? undone
          : _silenced(undone, press, pressed);
    case PressAction.silence when !intakes.isAnswered(intake, press.pressedAt):
      return _silenced(record, press, pressed);
    case _:
      return record;
  }
}

/// Второ „няма отговор“ за същия час не прави ред, освен когато първото е
/// записано при избързал часовник.
bool _isSameMiss(IntakeEntry? active, RingPress press, PressedIntake pressed) =>
    active?.state == IntakeState.noAnswer &&
    active!.plannedAt == pressed.plannedAt &&
    active.recordedAt <= press.pressedAt + clockToleranceMs;

/// Приемът чака и пак звъни след тишината, по подразбиране 5 минути.
FirstRing _silenced(FirstRing record, RingPress press, PressedIntake pressed) =>
    record.copyWith(
      waits: [
        for (final wait in record.waits)
          if (wait.intakeKey != pressed.intakeKey) wait,
        IntakeWait(
          intakeKey: pressed.intakeKey,
          planVersionId: pressed.planVersionId,
          plannedAt: pressed.plannedAt,
          windowStart: pressed.plannedAt,
          attemptsFrom: press.pressedAt + record.times.silenceMs,
        ),
      ],
    );
