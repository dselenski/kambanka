import '../local_time.dart';
import '../model/dose.dart';
import '../model/keys.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import '../time/zone_clock.dart';
import '../time/zone_gap.dart';
import 'course.dart';
import 'days.dart';
import 'remembered.dart';

/// Версия на план с всичко, което не зависи от деня.
final class VersionInfo {
  VersionInfo({
    required this.version,
    required this.previous,
    required this._clock,
    required this._counts,
    required this._counted,
  });

  final PlanVersion version;

  /// Предишната неотменена версия.
  final VersionInfo? previous;

  /// Следващата неотменена версия: началото ѝ е краят на тази.
  VersionInfo? next;

  final ZoneClock Function() _clock;
  final RunningCounts _counts;
  final CountedIntakes Function(VersionInfo info, PhaseSpan span) _counted;

  Moment get start => version.effectiveFrom;
  Moment? get end => next?.start;

  /// Хвърля `ZoneGap.unknownZone`.
  late final ZoneClock clock = _clock();

  /// Дали за зоната има таблица (BR2.7).
  late final bool isZoneKnown = () {
    try {
      clock;
      return true;
    } on ZoneGap {
      return false;
    }
  }();

  late final Course? course = switch (version.timetable) {
    null => null,
    final timetable => Course(
      timetable,
      _counts,
      (span) => _counted(this, span),
    ),
  };

  /// Първият ден на графика, а без график няма такъв.
  late final int? firstDay = switch (version.timetable) {
    null => null,
    final timetable => firstDayOf(timetable),
  };

  late final List<TimeRule> rules = [
    for (final phase in version.timetable?.phases ?? const <Phase>[])
      if (phase is IntakePhase) phase.rule,
  ];

  late final Set<SlotId> slots = {for (final one in rules) ...slotsOf(one)};

  late final bool hasElapsed = rules.any((one) => one is ElapsedHoursRule);
  late final bool hasDates = rules.any(
    (one) => one is ClockRule || one is FixedHoursRule || one is DatesRule,
  );

  /// Дали участва във всяко следващо повторение: последна версия с една фаза без
  /// край.
  bool get isEndless =>
      next == null &&
      switch (version.timetable?.phases) {
        [IntakePhase(end: NoEnd() || PackageEmptyEnd())] => true,
        _ => false,
      };

  /// Първото в поредица: дните и часът му са началата ѝ.
  late final bool isLeading = version.sequence?.position == 1 && hasDates;

  late final SinceLastRule? sinceLast = rules
      .whereType<SinceLastRule>()
      .firstOrNull;

  bool sharesSlotsWith(VersionInfo other) => slots.any(other.slots.contains);
}

/// Номерата на местата в правилото.
Iterable<SlotId> slotsOf(TimeRule rule) => switch (rule) {
  ClockRule(:final slots) => slots.map((one) => one.id),
  FixedHoursRule(:final slots) => slots.map((one) => one.id),
  DatesRule(:final slots) => slots.map((one) => one.slot.id),
  ElapsedHoursRule(:final slot) ||
  SinceLastRule(:final slot) ||
  AfterPreviousRule(:final slot) ||
  EventRule(:final slot) ||
  AsNeededRule(:final slot) => [slot.id],
};

/// От кога важи нещо ново: версия или нови часове за частите от деня. Прилагат
/// се една след друга (BR6.3).
final class Stage {
  const Stage({
    required this.start,
    required this.info,
    required this.hours,
    required this.isNewVersion,
  });

  final Moment start;
  final VersionInfo info;
  final HoursSet? hours;
  final bool isNewVersion;
}

/// Един прием по план, преди да се гледат отговорите и паузите.
final class Planned {
  const Planned({
    required this.key,
    required this.moment,
    required this.authority,
    required this.day,
    this.setTime,
    this.slot,
    this.dose,
    required this.info,
    this.isShifted = false,
    this.isCovered = true,
    this.isInCourse = true,
  });

  final DueKey key;
  final Moment moment;

  /// Меродавният момент: по него се решава стара или нова версия (BR6.3).
  final Moment authority;

  /// Денят на приема (BR2.3).
  final int day;
  final LocalTime? setTime;
  final SlotId? slot;
  final Dose? dose;
  final VersionInfo info;

  /// Часът липсва в този ден и е минал на смяната (BR2.2).
  final bool isShifted;

  /// Извън таблицата за зоната моментът е само за подредба (BR2.7).
  final bool isCovered;

  /// Курсът на първото в поредица е свършил, но часът му остава начало на
  /// повторението (BR5.9).
  final bool isInCourse;

  /// Старият час с дозата и версията на [fresh] (BR6.3).
  Planned withNew(Planned fresh) =>
      _copy(dose: fresh.dose, info: fresh.info, isInCourse: fresh.isInCourse);

  /// Само начало на повторението (BR5.9).
  Planned afterCourse() => _copy(dose: dose, info: info, isInCourse: false);

  Planned _copy({
    required Dose? dose,
    required VersionInfo info,
    required bool isInCourse,
  }) => Planned(
    key: key,
    moment: moment,
    authority: authority,
    day: day,
    setTime: setTime,
    slot: slot,
    dose: dose,
    info: info,
    isShifted: isShifted,
    isCovered: isCovered,
    isInCourse: isInCourse,
  );
}
