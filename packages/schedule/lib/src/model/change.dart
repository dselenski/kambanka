import '../local_time.dart';
import 'draft.dart';
import 'keys.dart';
import 'records.dart';
import 'value.dart';

/// Едно действие на човека върху план, поредица, часове или човек.
sealed class PlanChange extends Value {
  const PlanChange({required this.phoneZone});

  /// Зоната на телефона в момента на действието.
  final ZoneId phoneZone;
}

/// Нов план, а при поредица по една чернова за всяко лекарство, по ред.
final class CreatePlans extends PlanChange {
  CreatePlans({
    required List<PlanDraft> drafts,
    this.firstAt,
    required super.phoneZone,
  }) : drafts = List.unmodifiable(drafts);

  final List<PlanDraft> drafts;

  /// Първият прием при „според последния прием“.
  final Moment? firstAt;

  @override
  List<Object?> get props => [drafts, firstAt, phoneZone];
}

final class EditPlan extends PlanChange {
  const EditPlan({
    required this.plan,
    required this.draft,
    required this.from,
    this.firstAt,
    required super.phoneZone,
  });

  final PlanId plan;
  final PlanDraft draft;
  final StartFrom from;

  /// Първият прием при „според последния прием“.
  final Moment? firstAt;

  @override
  List<Object?> get props => [plan, draft, from, firstAt, phoneZone];
}

/// Нов ред, изчакване или състав на поредица. Чернова без номер на план е за
/// ново лекарство.
final class EditSequence extends PlanChange {
  EditSequence({
    required this.plan,
    required List<PlanDraft> drafts,
    required this.from,
    required super.phoneZone,
  }) : drafts = List.unmodifiable(drafts);

  /// Кое да е лекарство от поредицата или план, който влиза в нея.
  final PlanId plan;
  final List<PlanDraft> drafts;
  final StartFrom from;

  @override
  List<Object?> get props => [plan, drafts, from, phoneZone];
}

/// Лекарство излиза от поредица.
final class LeaveSequence extends PlanChange {
  const LeaveSequence({
    required this.plan,
    this.draft,
    required this.from,
    this.firstAt,
    required super.phoneZone,
  });

  final PlanId plan;

  /// Новият му график; празно, когато ще се изтрива.
  final PlanDraft? draft;
  final StartFrom from;

  /// Първият прием, когато новият график е „според последния прием“.
  final Moment? firstAt;

  @override
  List<Object?> get props => [plan, draft, from, firstAt, phoneZone];
}

final class PausePlan extends PlanChange {
  const PausePlan({required this.plan, required super.phoneZone});

  final PlanId plan;

  @override
  List<Object?> get props => [plan, phoneZone];
}

final class ResumePlan extends PlanChange {
  const ResumePlan({
    required this.plan,
    this.firstAt,
    required super.phoneZone,
  });

  final PlanId plan;

  /// По избор, при „според последния прием“.
  final Moment? firstAt;

  @override
  List<Object?> get props => [plan, firstAt, phoneZone];
}

final class StopPlan extends PlanChange {
  const StopPlan({required this.plan, required super.phoneZone});

  final PlanId plan;

  @override
  List<Object?> get props => [plan, phoneZone];
}

/// Първи час на план „според последния прием“, който го чака.
final class SetFirstTime extends PlanChange {
  const SetFirstTime({
    required this.plan,
    required this.firstAt,
    required super.phoneZone,
  });

  final PlanId plan;
  final Moment firstAt;

  @override
  List<Object?> get props => [plan, firstAt, phoneZone];
}

/// Началните часове за частите от деня на нов човек.
final class NewPerson extends PlanChange {
  const NewPerson({required this.person, required super.phoneZone});

  final PersonId person;

  @override
  List<Object?> get props => [person, phoneZone];
}

final class ChangeHours extends PlanChange {
  const ChangeHours({
    required this.person,
    required this.hours,
    required super.phoneZone,
  });

  final PersonId person;
  final HoursSet hours;

  @override
  List<Object?> get props => [person, hours, phoneZone];
}

final class HidePerson extends PlanChange {
  const HidePerson({required this.person, required super.phoneZone});

  final PersonId person;

  @override
  List<Object?> get props => [person, phoneZone];
}

final class ShowPerson extends PlanChange {
  const ShowPerson({required this.person, required super.phoneZone});

  final PersonId person;

  @override
  List<Object?> get props => [person, phoneZone];
}

/// Откога важи смяната.
sealed class StartFrom extends Value {
  const StartFrom();
}

final class FromToday extends StartFrom {
  const FromToday();

  @override
  List<Object?> get props => const [];
}

final class FromTomorrow extends StartFrom {
  const FromTomorrow();

  @override
  List<Object?> get props => const [];
}

final class FromDate extends StartFrom {
  const FromDate({required this.date});

  final LocalDate date;

  @override
  List<Object?> get props => [date];
}
