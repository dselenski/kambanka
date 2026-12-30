import 'checks.dart';
import 'defect.dart';
import 'keys.dart';
import 'value.dart';

/// Какво знае историята за един прием. Подава го приложението.
final class LastIntake extends Value {
  const LastIntake({
    required this.plan,
    this.key,
    this.version,
    this.plannedAt,
    required this.state,
    required this.recordedAt,
    this.countFrom,
  });

  final PlanId plan;

  /// Празно при „Друг прием“.
  final DueKey? key;
  final PlanVersionId? version;
  final Moment? plannedAt;
  final LastIntakeState state;
  final Moment recordedAt;

  /// При „според последния прием“: откога се брои следващият, когато заради
  /// преместен часовник е различно от [plannedAt].
  final Moment? countFrom;

  @override
  List<Object?> get props => [
    plan,
    key,
    version,
    plannedAt,
    state,
    recordedAt,
    countFrom,
  ];
}

/// Действащото състояние на приема; „Отмени“ и поправките са приложени.
sealed class LastIntakeState extends Value {
  const LastIntakeState();
}

final class Waiting extends LastIntakeState {
  const Waiting();

  @override
  List<Object?> get props => const [];
}

final class Snoozed extends LastIntakeState {
  const Snoozed();

  @override
  List<Object?> get props => const [];
}

final class Taken extends LastIntakeState {
  const Taken({required this.takenAt});

  /// Действителният час.
  final Moment takenAt;

  @override
  List<Object?> get props => [takenAt];
}

final class Skipped extends LastIntakeState {
  const Skipped();

  @override
  List<Object?> get props => const [];
}

final class NoAnswer extends LastIntakeState {
  const NoAnswer({this.late = false});

  /// Записано е чак на по-късна дата, защото телефонът е бил изключен (BR5.4).
  final bool late;

  @override
  List<Object?> get props => [late];
}

/// Приемите, нужни за едно смятане. Повече от нужните не променят отговора.
///
/// Един прием може да е подаден два пъти, но с едно и също състояние, и с
/// часа му.
final class LastIntakes extends Value {
  LastIntakes({required List<LastIntake> intakes})
    : intakes = List.unmodifiable(intakes) {
    final states = <DueKey, LastIntakeState>{};
    for (final LastIntake(:key, :state) in intakes) {
      if (key == null) continue;
      checkFact(
        states.putIfAbsent(key, () => state) == state,
        DefectCode.twoStatesForKey,
        'intakes.state',
      );
    }
  }

  final List<LastIntake> intakes;

  @override
  List<Object?> get props => [intakes];
}
