import 'dart:math';

import 'package:schedule/schedule.dart'
    show LocalDate, LocalTime, PlanStatus, ZoneId;

import '../support/wall_clock.dart';

/// Модел на „според последния прием“, написан само по правилата (BR…) и К6.
///
/// Нищо от вътрешностите на пакета не се ползва и нищо не се нагажда към
/// отговора му: при разлика решава правилото. Моментите са в милисекунди.

/// Няма край.
const never = 1 << 60;

enum PlanKind { sinceLast, clock, fixedHours, elapsedHours }

enum IntakeState { waiting, snoozed, taken, skipped, noAnswer }

/// Места, на които правилата мълчат. Там моделът има отговор, но друг отговор
/// не е грешка на пакета.
enum SinceLastGap {
  nextIsAnswered(
    '„следващ“ сочи прием, отговорен предварително',
    'BR5.8 не казва дали следващият може вече да има отговор',
  ),
  waitingWhileHidden(
    'чакащ прием се мести, докато човекът е скрит',
    'BR5.7 говори за пауза, спиране и липсващ първи час, но не за скрит човек',
  ),
  waitingToBlockedHour(
    'чакащ прием се мести в час, спрян от нов интервал',
    'BR5.7 и BR3.5 не казват кое е първо',
  ),
  reasonWhileHidden(
    'първи час се иска, докато човекът е скрит',
    'BR5.6 говори само за времето след връщането',
  ),
  extendedSameDay(
    'свършил по брой курс е удължен още същия ден',
    'BR6.2 не казва дали курсът е приключил в деня на последния си прием',
  ),
  localHourOnBusyDay(
    'минаване на местния час, когато денят е зает от предварителен отговор',
    'BR6.5 и BR6.4 не казват кой ден е първият свободен',
  ),
  laterAfterPast(
    'питане отсега, когато по-ранен прием няма запис',
    'К6 казва, че той не се връща, но не и дали идва следващият след него',
  ),
  mapToPastHour(
    'картата или моделът сочи минал час',
    'правилата не казват какво носи картата, когато следващият час вече е минал',
  ),
  firstAnsweredEarly(
    'първият прием по нова основа е отговорен с час преди последния взет',
    'К6 говори за прием, записан след основата, но не и за самия първи прием',
  ),
  previewWithoutNew(
    'преглед на промяна, по която нов прием няма или чака първи час',
    'BR7.5 дава последния стар само преди първия нов',
  ),
  reasonBeforeNew(
    'курсът е свършил, а записаната смяна за по-късно иска първи час',
    'К6 го иска при новата версия, но не казва дали се чака и преди началото ѝ',
  ),
  lastOldNotGiven(
    'последният стар в прегледа е отпреди повече от 5 дни',
    'BR7.5 го иска, а заявките по К6 не го подават',
  );

  const SinceLastGap(this.label, this.silence);

  final String label;

  /// Кое правило мълчи и за какво.
  final String silence;
}

/// Една версия на плана (BR6.1).
final class ModelVersion {
  const ModelVersion({
    required this.number,
    required this.from,
    required this.recordedAt,
    int? firstRecordedAt,
    this.cancels = const {},
    required this.zone,
    required this.status,
    required this.kind,
    required this.everyMinutes,
    this.firstAt,
    this.startsBase = false,
    this.hasOwnFirst = false,
    this.times = const [],
    this.dose = 1,
    this.lastDate,
    this.count,
    this.countFrom = 0,
  }) : firstRecordedAt = firstRecordedAt ?? recordedAt;

  final int number;
  final int from;
  final int recordedAt;

  /// Кога човекът е направил промяната. Различно е от [recordedAt], когато
  /// „Пауза“ или „Продължи“ само е записала версията пак (BR5.5, BR6.8).
  final int firstRecordedAt;
  final Set<int> cancels;
  final String zone;
  final PlanStatus status;
  final PlanKind kind;
  final int everyMinutes;

  /// Първият прием; празно, докато планът чака първи час (BR5.6).
  final int? firstAt;

  /// Нов интервал, вид, местен час или въведен първи час: основата е нова, и
  /// когато часът е същият (BR5.5).
  final bool startsBase;

  /// Първият час е въведен за самата версия, а не пренесен от действащата
  /// (BR6.8).
  final bool hasOwnFirst;
  final List<LocalTime> times;
  final int dose;
  final LocalDate? lastDate;
  final int? count;
  final int countFrom;

  int get everyMs => everyMinutes * minuteMs;

  /// Същата версия, записана пак от действие върху състоянието (BR6.8).
  ModelVersion rerecorded(
    int number, {
    required int at,
    required int from,
    int? firstRecordedAt,
    required PlanStatus status,
    Set<int> cancels = const {},
    ({int? at})? firstAt,
    bool startsBase = false,
    bool hasOwnFirst = false,
  }) => ModelVersion(
    number: number,
    from: from,
    recordedAt: at,
    firstRecordedAt: firstRecordedAt,
    cancels: cancels,
    zone: zone,
    status: status,
    kind: kind,
    everyMinutes: everyMinutes,
    firstAt: firstAt == null ? this.firstAt : firstAt.at,
    startsBase: startsBase,
    hasOwnFirst: hasOwnFirst,
    times: times,
    dose: dose,
    lastDate: lastDate,
    count: count,
    countFrom: countFrom,
  );

  /// „През няколко часа“ не сближава два приема (BR3.5).
  bool get keepsDistance =>
      kind == PlanKind.fixedHours || kind == PlanKind.elapsedHours;
}

/// Записът за един прием. Празен [key] е „Друг прием“.
final class ModelIntake {
  const ModelIntake({
    this.key,
    this.version,
    required this.plannedAt,
    required this.state,
    this.takenAt,
    required this.recordedAt,
    this.ordinal,
  });

  final Object? key;
  final int? version;
  final int plannedAt;
  final IntakeState state;
  final int? takenAt;
  final int recordedAt;

  /// Само при ключ с номер.
  final int? ordinal;

  bool get isOpen =>
      state == IntakeState.waiting || state == IntakeState.snoozed;
  bool get isTaken => state == IntakeState.taken;

  /// Часът, от който се брои следващият (BR5.5).
  int get countedFrom => takenAt ?? plannedAt;
}

/// Сметнат прием.
final class ModelDue {
  const ModelDue(this.at, this.version, {this.open});

  final int at;
  final ModelVersion version;

  /// Записът, когато приемът вече чака или е отложен.
  final ModelIntake? open;
}

final class ModelForecast {
  /// По момент. Час в миналото е на прием без запис: който пита оттогава, го
  /// получава.
  final dues = <ModelDue>[];

  /// Чакащите, които отпадат: новият им час е след последния ден.
  final dropped = Set<ModelIntake>.identity();
  bool needsFirstTime = false;

  /// Мълчащите правила, през които е минал отговорът.
  final gaps = <SinceLastGap>{};
}

/// Поредните версии, които броят от едно и също място (BR5.5).
final class _Base {
  _Base(this.versions);

  final List<ModelVersion> versions;
  int end = never;

  ModelVersion get first => versions.first;
  int get start => first.from;
  bool get isSinceLast => first.kind == PlanKind.sinceLast;

  ModelVersion at(int moment) => versions.lastWhere(
    (one) => one.from <= moment,
    orElse: () => versions.first,
  );
}

final class SinceLastModel {
  SinceLastModel(this.zones);

  final KnownZones zones;
  final versions = <ModelVersion>[];

  /// Кога човекът е бил скрит; без [until], докато още е (BR6.10).
  final hidden = <({int from, int? until})>[];

  WallClock clock(String zone) => zones.clockOf(ZoneId(zone));

  ModelVersion version(int number) =>
      versions.firstWhere((one) => one.number == number);

  /// Неотменените версии (BR6.7).
  List<ModelVersion> get live {
    final cancelled = {for (final one in versions) ...one.cancels};
    return [
      for (final one in versions)
        if (!cancelled.contains(one.number)) one,
    ]..sort(
      (a, b) => a.from == b.from
          ? a.number.compareTo(b.number)
          : a.from.compareTo(b.from),
    );
  }

  /// Както е без предстоящите промени: „старото“ е графикът, който важи сега
  /// (К6). Отменени са от [now], затова спреният дотогава прием не се връща.
  SinceLastModel withoutUpcoming(int now) => SinceLastModel(zones)
    ..hidden.addAll(hidden)
    ..versions.addAll(versions)
    ..versions.add(
      ModelVersion(
        number: versions.length + 1,
        from: never,
        recordedAt: now,
        cancels: {for (final one in upcoming(now)) one.number},
        zone: versions.last.zone,
        status: PlanStatus.stopped,
        kind: PlanKind.clock,
        everyMinutes: 0,
      ),
    );

  ModelVersion effective(int moment) => _inForce(live, moment);

  static ModelVersion _inForce(List<ModelVersion> live, int moment) =>
      live.lastWhere((one) => one.from <= moment, orElse: () => live.first);

  List<ModelVersion> upcoming(int now) => [
    for (final one in live)
      if (one.from > now) one,
  ];

  bool isHidden(int moment) =>
      hidden.any((one) => one.from <= moment && moment < (one.until ?? never));

  bool get isStillHidden => hidden.any((one) => one.until == null);

  /// BR5.5: друго име на зоната, друга доза, край или състояние не сменят
  /// основата.
  List<_Base> get _bases {
    final bases = <_Base>[];
    for (final one in live) {
      final previous = bases.lastOrNull?.versions.last;
      final continues =
          previous != null &&
          previous.kind == PlanKind.sinceLast &&
          one.kind == PlanKind.sinceLast &&
          !one.startsBase &&
          one.firstAt == previous.firstAt &&
          one.everyMinutes == previous.everyMinutes;
      if (continues) {
        bases.last.versions.add(one);
      } else {
        bases.lastOrNull?.end = one.from;
        bases.add(_Base([one]));
      }
    }
    return bases;
  }

  /// Следващият час по основата (BR5.5); празно, когато чака първи час.
  int? _nextOf(_Base base, List<ModelIntake> history) {
    final firstAt = base.first.firstAt;
    if (firstAt == null) return null;
    final every = base.first.everyMs;
    final closed = history.where((one) => !one.isOpen);
    final counted = [
      for (final one in closed)
        if (one.countedFrom >= base.start) one.countedFrom,
    ];
    var next = firstAt;
    if (counted.isNotEmpty) {
      next = counted.reduce(max) + every;
    } else {
      // Последният взет отпреди основата мести първия само когато е записан
      // след нея; по-стар вписан не мести нищо.
      ModelIntake? last;
      for (final one in closed.where((one) => one.isTaken)) {
        if (last == null || one.countedFrom >= last.countedFrom) last = one;
      }
      if (last != null && last.recordedAt > base.first.firstRecordedAt) {
        next = max(next, last.countedFrom + every);
      }
    }
    // Прием, спрян от отменена после промяна, не се връща, а броенето
    // продължава, все едно е бил в часа си (К6, решение от 30.12.2026).
    while (_wasBlocked(next, base.first.number)) {
      next += every;
    }
    return next;
  }

  /// Първият прием по [base] е отговорен след записа ѝ, но като взет преди
  /// друг, по-късен прием отпреди нея.
  bool _isFirstEarly(_Base base, List<ModelIntake> history) {
    final closed = history.where((one) => !one.isOpen);
    if (closed.any((one) => one.countedFrom >= base.start)) return false;
    return closed.any(
      (one) =>
          one.isTaken &&
          one.key != null &&
          one.plannedAt == base.first.firstAt &&
          closed.any(
            (other) => other.isTaken && other.countedFrom > one.countedFrom,
          ),
    );
  }

  /// BR6.7: часът е между записа на промяната и записа на онази, която я е
  /// отменила.
  bool _wasBlocked(int moment, int number) => versions.any(
    (one) =>
        one.keepsDistance &&
        one.number > number &&
        moment > one.recordedAt &&
        _isTooClose(moment, one) &&
        versions.any(
          (other) =>
              other.cancels.contains(one.number) && moment < other.recordedAt,
        ),
  );

  /// BR3.5: стар прием на по-малко от новия интервал преди новото начало.
  bool _isTooClose(int moment, ModelVersion next) =>
      moment < next.from && distance(moment, next.from, next) < next.everyMs;

  /// При часове, които се повтарят, се мери по часовника, иначе изминалото
  /// време (BR3.5).
  int distance(int from, int to, ModelVersion version) {
    if (version.kind == PlanKind.elapsedHours) return to - from;
    final wall = clock(version.zone);
    return wall.wallAt(to) - wall.wallAt(from);
  }

  bool _isBlocked(int moment, ModelVersion owner) => live.any(
    (one) =>
        one.keepsDistance &&
        one.number > owner.number &&
        moment > one.recordedAt &&
        _isTooClose(moment, one),
  );

  /// BR4.3: след последния ден или последния преброен прием няма друг.
  bool _isPastEnd(ModelVersion version, int moment, List<ModelIntake> history) {
    if (_isPastLastDay(version, moment)) return true;
    final count = version.count;
    return count != null && countedIn(version, history).length >= count;
  }

  /// Последният ден е включително и е по зоната на плана.
  bool _isPastLastDay(ModelVersion version, int moment) {
    final lastDate = version.lastDate;
    return lastDate != null &&
        clock(version.zone).dateAt(moment).isAfter(lastDate);
  }

  /// Часовете на преброените приеми, всеки ключ веднъж (BR4.3).
  List<int> countedIn(ModelVersion version, List<ModelIntake> history) => [
    for (final one in history)
      if (one.key != null && one.plannedAt >= version.countFrom) one.plannedAt,
  ]..sort();

  /// Какво звъни от [now] до [to] (BR1.4, BR5.5 до BR5.7).
  ModelForecast forecast(List<ModelIntake> history, int now, int to) {
    final forecast = ModelForecast();
    final bases = _bases;
    final byOrdinal = [
      for (final one in history)
        if (one.isOpen &&
            one.ordinal != null &&
            version(one.version!).kind == PlanKind.sinceLast)
          one,
    ]..sort((a, b) => a.ordinal!.compareTo(b.ordinal!));
    // Мести се последният номер. Чийто нов час е след последния ден, отпада:
    // „както при всеки план след края му“ (К6, решение от 31.12.2026).
    // Докато прием чака, следващ няма (BR5.7): има ли отговорен след него, той е
    // отпаднал преди това и не се връща.
    final answered = [
      for (final one in history)
        if (!one.isOpen &&
            one.ordinal != null &&
            version(one.version!).kind == PlanKind.sinceLast)
          one.ordinal!,
    ].fold(0, max);
    forecast.dropped.addAll(byOrdinal.where((one) => one.ordinal! < answered));
    byOrdinal.removeWhere(forecast.dropped.contains);
    ModelIntake? waiting;
    while (waiting == null && byOrdinal.isNotEmpty) {
      final last = byOrdinal.removeLast();
      final due = _waiting(last, history, bases, now, forecast.gaps);
      if (due.at != last.plannedAt && _isPastLastDay(due.version, due.at)) {
        forecast.dropped.add(last);
      } else {
        waiting = last;
        forecast.dues.add(due);
      }
    }
    for (final one in history.where((one) => one.isOpen)) {
      if (identical(one, waiting) || forecast.dropped.contains(one)) continue;
      forecast.dues.add(
        ModelDue(one.plannedAt, version(one.version!), open: one),
      );
    }
    // Докато прием чака, следващ няма (BR5.7). Един прием наведнъж е и когато
    // часът му е минал без запис: той е първият, който питащият трябва да
    // получи.
    var hasNext = waiting != null;
    for (final base in bases) {
      if (!base.isSinceLast) {
        forecast.dues.addAll(_byHours(base, history, now, to));
      } else if (!hasNext) {
        final due = _sinceLast(base, history, now, forecast);
        if (due != null) {
          forecast.dues.add(due);
          hasNext = true;
        }
      }
    }
    forecast.dues
      ..removeWhere((one) => one.open == null && one.at >= to)
      ..sort((a, b) => a.at.compareTo(b.at));
    return forecast;
  }

  ModelDue? _sinceLast(
    _Base base,
    List<ModelIntake> history,
    int now,
    ModelForecast forecast,
  ) {
    if (_isFirstEarly(base, history)) {
      forecast.gaps.add(SinceLastGap.firstAnsweredEarly);
    }
    final isCurrent = base.start <= now && now < base.end;
    final next = _nextOf(base, history);
    if (next == null) {
      // Свършил курс не чака нищо (BR1.4).
      final version = base.at(now);
      if (isCurrent &&
          version.status == PlanStatus.active &&
          !_isPastEnd(version, now, history)) {
        forecast.needsFirstTime = true;
      }
      return null;
    }
    if (next >= base.end) return null;
    final version = base.at(next);
    if (version.status != PlanStatus.active) return null;
    if (_isPastEnd(version, next, history)) {
      _askAfterEnd(base, version, history, now, forecast);
      return null;
    }
    if (isHidden(next)) {
      // След връщането се чака нов първи час (BR5.6).
      if (isCurrent &&
          base.at(now).status == PlanStatus.active &&
          !_isPastEnd(base.at(now), now, history)) {
        forecast.needsFirstTime = true;
      }
      return null;
    }
    if (_isBlocked(next, version)) return null;
    return ModelDue(next, version);
  }

  /// Версия, която започва след края на курса, е като нов план и чака първи час
  /// (К6).
  void _askAfterEnd(
    _Base base,
    ModelVersion ended,
    List<ModelIntake> history,
    int now,
    ModelForecast forecast,
  ) {
    for (final one in base.versions) {
      if (one.from <= ended.from || one.status != PlanStatus.active) continue;
      if (_isPastEnd(one, max(now, one.from), history)) continue;
      if (one.from > now) {
        forecast.gaps.add(SinceLastGap.reasonBeforeNew);
      } else if (now < base.end && base.at(now).status == PlanStatus.active) {
        forecast.needsFirstTime = true;
      }
      return;
    }
  }

  /// Чакащият и отложеният прием (BR5.7).
  ModelDue _waiting(
    ModelIntake one,
    List<ModelIntake> history,
    List<_Base> bases,
    int now,
    Set<SinceLastGap> gaps,
  ) {
    final own = version(one.version!);
    final stays = ModelDue(one.plannedAt, own, open: one);
    final base = bases.where((base) => base.versions.contains(own)).firstOrNull;
    if (base == null) return stays;
    final others = [
      for (final other in history)
        if (!identical(other, one)) other,
    ];
    final next = _nextOf(base, others);
    if (next == null || next == one.plannedAt) return stays;
    final current = effective(now);
    if (current.status != PlanStatus.active) return stays;
    if (current.kind == PlanKind.sinceLast && current.firstAt == null) {
      return stays;
    }
    if (isStillHidden) {
      gaps.add(SinceLastGap.waitingWhileHidden);
      return stays;
    }
    // Прием с час, докато човекът е бил скрит, не се дава, а чакащият остава до
    // границата си (BR6.10): в такъв час той не се мести.
    if (isHidden(next)) return stays;
    var moved = ModelDue(next, own, open: one);
    var by = base;
    var later = effective(next);
    // „Като незвънял по нея“: и новият час може да е по още по-късна версия,
    // която тогава решава часа и дозата (BR5.7).
    while (later.number > moved.version.number &&
        later.from > moved.version.from) {
      if (later.kind != PlanKind.sinceLast ||
          later.status != PlanStatus.active) {
        return stays;
      }
      if (by.versions.contains(later)) {
        moved = ModelDue(moved.at, later, open: one);
        break;
      }
      by = bases.firstWhere((base) => base.versions.contains(later));
      final first = _nextOf(by, others);
      if (first == null) return stays;
      moved = ModelDue(first, later, open: one);
      later = effective(first);
    }
    if (_isBlocked(moved.at, moved.version)) {
      gaps.add(SinceLastGap.waitingToBlockedHour);
      return stays;
    }
    return moved;
  }

  /// Приемите на график по часовник и „през няколко часа“ (BR2.1, BR3.1 до
  /// BR3.3).
  Iterable<ModelDue> _byHours(
    _Base base,
    List<ModelIntake> history,
    int from,
    int to,
  ) sync* {
    final version = base.first;
    if (version.status != PlanStatus.active) return;
    final answered = {
      for (final one in history)
        if (one.key != null &&
            this.version(one.version!).kind != PlanKind.sinceLast)
          one.plannedAt,
    };
    for (final at in _hours(
      version,
      max(from, base.start),
      min(to, base.end),
    )) {
      if (isHidden(at) || _isBlocked(at, version) || answered.contains(at)) {
        continue;
      }
      yield ModelDue(at, version);
    }
  }

  Iterable<int> _hours(ModelVersion version, int from, int to) sync* {
    if (version.kind == PlanKind.elapsedHours) {
      for (var at = version.firstAt!; at < to; at += version.everyMs) {
        if (at >= from) yield at;
      }
      return;
    }
    final wall = clock(version.zone);
    // При 48 и 72 часа: през 2 или 3 дни от деня на първия (BR3.2).
    final step = max(1, version.everyMinutes ~/ Duration.minutesPerDay);
    final first = version.kind == PlanKind.fixedHours
        ? wall.dateAt(version.firstAt!)
        : null;
    for (
      var day = wall.dateAt(from).addDays(-1);
      wall.momentOf(day, const LocalTime(0, 0)) < to;
      day = day.addDays(1)
    ) {
      if (first != null && step > 1) {
        final days = daysBetween(first, day);
        if (days < 0 || days % step != 0) continue;
      }
      final moments = {
        for (final one in version.times) wall.momentOf(day, one),
      };
      yield* moments.where((at) => at >= from && at < to).toList()..sort();
    }
  }
}
