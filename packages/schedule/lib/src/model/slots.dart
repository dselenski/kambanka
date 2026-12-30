import '../local_time.dart';
import 'dose.dart';
import 'keys.dart';
import 'value.dart';

/// Дните от седмицата, от понеделник.
enum Weekday { monday, tuesday, wednesday, thursday, friday, saturday, sunday }

/// Частите от деня. Часовете им са в `DayPartHours` на човека.
enum DayPart { morning, noon, evening, bedtime }

/// Какво се прави при лепенка (случай 16).
enum SlotAction { apply, remove }

/// Какво още е записано за мястото. Не участва в смятането.
final class SlotDetails extends Value {
  SlotDetails({this.action, List<String> bodySites = const []})
    : bodySites = List.unmodifiable(bodySites);

  /// Нищо не е записано.
  const SlotDetails.none() : action = null, bodySites = const [];

  final SlotAction? action;

  /// Една стойност е винаги това място, няколко са редуване (случаи 17 и 18).
  final List<String> bodySites;

  @override
  List<Object?> get props => [action, bodySites];
}

/// Кога е приемът в деня.
sealed class SlotTime extends Value {
  const SlotTime();
}

/// В точен час.
final class ExactTime extends SlotTime {
  const ExactTime({required this.time});

  final LocalTime time;

  @override
  List<Object?> get props => [time];
}

/// В част от деня.
final class PartOfDay extends SlotTime {
  const PartOfDay({required this.part});

  final DayPart part;

  @override
  List<Object?> get props => [part];
}

/// Място при правило по часовник.
final class ClockSlot extends Value {
  ClockSlot({
    required this.id,
    required this.at,
    this.dose = const SameDose(),
    Set<Weekday>? weekdays,
    this.details = const SlotDetails.none(),
  }) : weekdays = weekdays == null ? null : Set.unmodifiable(weekdays);

  final SlotId id;
  final SlotTime at;
  final SlotDose dose;

  /// Когато мястото е само в част от дните на правилото.
  final Set<Weekday>? weekdays;
  final SlotDetails details;

  @override
  List<Object?> get props => [id, at, dose, weekdays, details];
}

/// Място с точен час.
final class TimedSlot extends Value {
  const TimedSlot({
    required this.id,
    required this.time,
    this.dose,
    this.details = const SlotDetails.none(),
  });

  final SlotId id;
  final LocalTime time;
  final Dose? dose;
  final SlotDetails details;

  @override
  List<Object?> get props => [id, time, dose, details];
}

/// Място без час: носи само дозата.
final class DoseSlot extends Value {
  const DoseSlot({
    required this.id,
    this.dose,
    this.details = const SlotDetails.none(),
  });

  final SlotId id;
  final Dose? dose;
  final SlotDetails details;

  @override
  List<Object?> get props => [id, dose, details];
}

/// Място с точен час и датите, на които важи.
final class DatedSlot extends Value {
  DatedSlot({required this.slot, required List<LocalDate> dates})
    : dates = List.unmodifiable(dates);

  final TimedSlot slot;
  final List<LocalDate> dates;

  @override
  List<Object?> get props => [slot, dates];
}
