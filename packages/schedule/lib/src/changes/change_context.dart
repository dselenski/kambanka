import '../local_time.dart';
import '../model/draft.dart';
import '../model/keys.dart';
import '../model/outcome.dart';
import '../model/plan_set.dart';
import '../model/records.dart';
import '../model/zones.dart';
import '../rules/schedule_rules.dart';
import '../time/dates.dart';
import '../time/zone_clock.dart';
import 'date_limits.dart';

/// Записаното, правилата и моментът на едно действие.
final class ChangeContext {
  ChangeContext({
    required this.plans,
    required this.rules,
    required this.zones,
    required this.ids,
    required this.now,
    required this.phoneZone,
  });

  final PlanSet plans;
  final ScheduleRules rules;
  final ZoneSource zones;
  final IdSource ids;
  final Moment now;
  final ZoneId phoneZone;

  /// Пита за зоната чак когато трябва: „Пауза“ и „Спри“ минават и без нея.
  late final ZoneClock phone = clockOf(phoneZone);

  late final _plans = {for (final one in plans.plans) one.head.id: one};
  late final _versions = {
    for (final id in _plans.keys) id: rules.versionsAt(id, now),
  };

  ZoneClock clockOf(ZoneId zone) => ZoneClock.of(zones, zone);

  /// План, който го няма, е грешка на извикващия.
  Plan planOf(PlanId id) =>
      _plans[id] ?? (throw ArgumentError('Планът не е между записаните.'));

  /// Действащата версия, от която тръгва всяка смяна. Без първото си лекарство
  /// поредицата няма нито час, нито дни: тогава е предстоящата на останалите,
  /// в която второто ги е поело (BR6.11).
  PlanVersion currentOf(PlanId id) =>
      _current[id] ??= isWithoutFirst(id) ? upcomingOf(id).first : actingOf(id);
  final _current = <PlanId, PlanVersion>{};

  /// Версията, която важи сега. Лекарство, което само чака предстояща поредица,
  /// още няма нито поредица, нито график: така изглежда и версията му тук.
  PlanVersion actingOf(PlanId id) {
    planOf(id);
    return _acting[id] ??= isWaiting(id)
        ? withoutSchedule(_versions[id]!.current)
        : _versions[id]!.current;
  }

  final _acting = <PlanId, PlanVersion>{};

  /// Дали първото в действащата поредица на [id] е излязло от по-късен ден и
  /// вече е изтрито.
  bool isWithoutFirst(PlanId id) {
    final sequence = actingOf(id).sequence?.id;
    return sequence != null &&
        upcomingOf(id).isNotEmpty &&
        !_plans.keys.any(
          (one) => switch (actingOf(one).sequence) {
            final place? => place.id == sequence && place.position == 1,
            null => false,
          },
        );
  }

  /// Дали лекарството е ново и само чака предстояща поредица, която още не е
  /// негова (решение на архитекта, 30.12.2026).
  ///
  /// При върнат часовник и цялата поредица може още да не е започнала. Тогава
  /// нейни са лекарствата от най-ранното ѝ начало, а чакат само влизащите
  /// по-късно.
  bool isWaiting(PlanId id) => _waiting[id] ??= () {
    planOf(id);
    final own = _versions[id]!.current;
    final sequence = own.sequence?.id;
    if (sequence == null || !upcomingOf(id).contains(own)) return false;
    return _versions.values.any((other) {
      final (:current, :upcoming) = other;
      final hasStarted = !upcoming.contains(current);
      return hasStarted
          ? [current, ...upcoming].any((one) => one.sequence?.id == sequence)
          : current.sequence?.id == sequence &&
                current.effectiveFrom.ms < own.effectiveFrom.ms;
    });
  }();
  final _waiting = <PlanId, bool>{};

  List<PlanVersion> upcomingOf(PlanId id) {
    planOf(id);
    return _versions[id]!.upcoming;
  }

  int nextNumberOf(PlanId id) =>
      1 +
      planOf(id).versions.fold(
        0,
        (highest, one) =>
            one.changeNumber > highest ? one.changeNumber : highest,
      );

  /// Плановете в действащата поредица на [id], по ред; сам, когато няма.
  List<PlanId> groupOf(PlanId id) {
    final sequence = currentOf(id).sequence?.id;
    if (sequence == null) return [id];
    return [
      for (final plan in _plans.keys)
        if (currentOf(plan).sequence?.id == sequence) plan,
    ]..sort(
      (a, b) =>
          currentOf(a).sequence!.position
              .compareTo(currentOf(b).sequence!.position),
    );
  }

  /// Други планове, чиято предстояща промяна отпада заедно с тази на [group]
  /// (решение на архитекта, 30.12.2026).
  ///
  /// Предстоящата поредица отпада за всички лекарства в нея. Което от тях сега
  /// е в друга поредица, остава в нея, затова отпада и предстоящото за нея.
  List<PlanId> companionsOf(Iterable<PlanId> group) {
    final found = {...group};
    final open = [...group];
    while (open.isNotEmpty) {
      final plan = open.removeLast();
      final sequences = {for (final one in upcomingOf(plan)) ?one.sequence?.id};
      if (upcomingOf(plan).isEmpty) continue;
      for (final other in _plans.keys) {
        final isTogether =
            upcomingOf(other)
                .any((one) => sequences.contains(one.sequence?.id)) ||
            upcomingOf(other).isNotEmpty && groupOf(plan).contains(other);
        if (isTogether && found.add(other)) open.add(other);
      }
    }
    return [
      for (final plan in _plans.keys)
        if (found.contains(plan) && !group.contains(plan)) plan,
    ];
  }

  /// Без предстоящото за [plans], и това се записва в плана на всяко.
  ///
  /// Номерът на отменена версия стои при плана ѝ: приемите му се смятат по
  /// неговите версии, а другият план може после да се изтрие. Затова всяко
  /// получава копие на действащата си версия от сега: със същите места, часове
  /// и броене, тоест без нито един преместен прием. Ново лекарство, което само
  /// чакаше поредицата, остава без график.
  List<PlanVersion> dropUpcoming(Iterable<PlanId> plans) => [
    for (final plan in plans)
      if (upcomingOf(plan).isNotEmpty) withoutUpcoming(plan),
  ];

  /// Действащата версия на [plan] пак, без предстоящите. Когато тя сама е
  /// предстояща заради върнат часовник, началото ѝ остава.
  PlanVersion withoutUpcoming(PlanId plan, {PlanStatus? status}) {
    final current = currentOf(plan);
    final upcoming = upcomingOf(plan);
    return again(
      current,
      from: upcoming.contains(current) ? current.effectiveFrom : now,
      status: status,
      cancels: [for (final one in upcoming) one.id],
    );
  }

  PlanVersionId newVersionId() => PlanVersionId(ids.newId());

  /// Същата версия без поредица и без график.
  static PlanVersion withoutSchedule(PlanVersion version) => PlanVersion(
    id: version.id,
    plan: version.plan,
    changeNumber: version.changeNumber,
    effectiveFrom: version.effectiveFrom,
    cancels: version.cancels,
    zone: version.zone,
    status: version.status,
    mealNote: version.mealNote,
    constraints: version.constraints,
    recordedAt: version.recordedAt,
  );

  /// Същата версия, записана пак.
  PlanVersion again(
    PlanVersion version, {
    required Moment from,
    List<PlanVersionId> cancels = const [],
    PlanStatus? status,
  }) => PlanVersion(
    id: newVersionId(),
    plan: version.plan,
    changeNumber: nextNumberOf(version.plan),
    effectiveFrom: from,
    cancels: cancels,
    zone: version.zone,
    status: status ?? version.status,
    mealNote: version.mealNote,
    sequence: version.sequence,
    timetable: version.timetable,
    constraints: version.constraints,
    recordedAt: now,
  );

  /// Какво не е наред с въведен първи час в [zone]: трябва да е след сега и не
  /// преди [notBefore] (BR5.6), и както всяка начална дата, най-късно след
  /// 10 години.
  ScheduleProblem? firstAtProblem(
    Moment? firstAt, {
    required ZoneId zone,
    Moment? notBefore,
    int? draft,
  }) {
    if (firstAt == null ||
        firstAt.ms <= now.ms ||
        notBefore != null && firstAt.ms < notBefore.ms) {
      return ScheduleProblem(
        code: ProblemCode.noFirstTime,
        field: 'firstAt',
        draft: draft,
      );
    }
    final range = enteredDates(phone.dateAt(now));
    // Далечният час може да е извън таблицата за зоната.
    final day = dateOfDay(clockOf(zone).nearDayAt(firstAt));
    return day.isAfter(range.max)
        ? ScheduleProblem(
            code: ProblemCode.outOfRange,
            field: 'firstAt',
            draft: draft,
            range: range,
          )
        : null;
  }

  /// Предстоящите версии на [plan], които отпадат при смяна от [start]. Поредица
  /// без първото си лекарство дотогава върви по своята (BR6.11).
  List<PlanVersion> droppedFrom(PlanId plan, Moment start) => [
    for (final one in upcomingOf(plan))
      if (!isWithoutFirst(plan) ||
          one != currentOf(plan) ||
          one.effectiveFrom.ms >= start.ms)
        one,
  ];

  /// Най-ранното начало на предстоящото за [plans]; при смяна от [start] само
  /// на онова, което отпада.
  Moment? firstUpcomingOf(Iterable<PlanId> plans, {Moment? start}) {
    Moment? first;
    for (final one in plans.expand(
      (plan) => start == null ? upcomingOf(plan) : droppedFrom(plan, start),
    )) {
      if (first == null || one.effectiveFrom.ms < first.ms) {
        first = one.effectiveFrom;
      }
    }
    return first;
  }
}

/// Предложена промяна, преди да е проверено дали е възможна.
final class Proposal {
  const Proposal({
    this.records = const [],
    this.unchanged = const {},
    this.problems = const [],
    this.schedules = const [],
    this.rules,
    this.effectiveFrom,
    this.suggestedFirstAt,
    this.affectedPlans = const [],
    this.movedToNextDay = false,
    this.cancelsUpcomingFrom,
    this.sequenceFinishesOld = false,
  });

  /// Отказ, преди нещо да е сметнато.
  Proposal.refused(ProblemCode code, String field, {int? draft})
    : this(
        problems: [ScheduleProblem(code: code, field: field, draft: draft)],
      );

  final List<PlanRecord> records;

  /// Онези от [records], които само махат предстоящото на друго лекарство.
  final Set<PlanVersionId> unchanged;
  final List<ScheduleProblem> problems;

  /// Новите графици, които още трябва да се проверят.
  final List<ProposedSchedule> schedules;

  /// Правилата с вече добавени [records] и без отменените версии.
  final ScheduleRules? rules;
  final Moment? effectiveFrom;
  final Moment? suggestedFirstAt;
  final List<PlanId> affectedPlans;
  final bool movedToNextDay;
  final Moment? cancelsUpcomingFrom;
  final bool sequenceFinishesOld;
}

/// Нова версия и как е въведена.
final class ProposedSchedule {
  const ProposedSchedule({
    required this.version,
    required this.person,
    required this.was,
    required this.index,
    required this.isNew,
    required this.isKeptCourse,
    required this.staysFinished,
    required this.knownAnchors,
    required this.isLaterDay,
    required this.hasOtherRule,
    required this.loses,
  });

  final PlanVersion version;
  final PersonId person;

  /// Досегашният график; празен при нов план.
  final PlanDraft? was;

  /// Номерът на черновата; празен, когато лекарството само е в поредицата.
  final int? index;

  /// Смята се като нов: нов план или спрян, приключил или без график (BR6.2).
  final bool isNew;

  /// Приключил план, на който е сменен само краят.
  final bool isKeptCourse;

  /// Свършило лекарство в поредица, която продължава без него (BR5.9).
  final bool staysFinished;

  /// Първите дни, от които поредицата вече брои: не са избрани сега.
  final Set<LocalDate> knownAnchors;

  /// Човекът е избрал смяната да е от по-късен ден.
  final bool isLaterDay;

  /// Сменени са правилото или фазите, а не само краят, дозата, указанията или
  /// бележката за храненето (К6).
  final bool hasOtherRule;

  /// По досегашния график с новия край още щеше да има прием, а по новия няма
  /// (К6). Попълва се само в поредица с друго правило.
  final bool loses;
}
