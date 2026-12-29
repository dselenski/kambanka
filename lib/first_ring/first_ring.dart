import 'package:schedule/schedule.dart';

import '../app_ports.dart';

/// Версията на формата на `first-ring.json` (К8).
const firstRingFormat = 1;

/// Файлът е от по-нова версия на приложението и не може да се прочете.
class NewerFormatException implements Exception {
  const NewerFormatException();
}

/// Колко трае едно звънене и след колко се повтаря, за цялата карта.
///
/// Пробите ги скъсяват до секунди, за да не чакат истинските времена.
final class RingTimes {
  const RingTimes({
    this.attemptSeconds = 120,
    this.retrySeconds = 600,
    this.silenceSeconds = 300,
  });

  factory RingTimes.fromJson(Object? json) {
    final node = _Node(json);
    int positive(String name) {
      final value = node.integer(name);
      return value > 0 ? value : throw FormatException('Невъзможно $name.');
    }

    return RingTimes(
      attemptSeconds: positive('attemptSeconds'),
      retrySeconds: positive('retrySeconds'),
      silenceSeconds: positive('silenceSeconds'),
    );
  }

  static const usual = RingTimes();

  final int attemptSeconds;

  /// През толкова се повтарят опитите (BR4.2).
  final int retrySeconds;

  /// Тишината след „Спри звука“ и „Не е взето“ (BR4.5, BR5.4).
  final int silenceSeconds;

  int get retryMs => retrySeconds * 1000;
  int get silenceMs => silenceSeconds * 1000;

  JsonMap _toJson() => {
    'attemptSeconds': attemptSeconds,
    'retrySeconds': retrySeconds,
    'silenceSeconds': silenceSeconds,
  };
}

/// Временният запис на U1: имената, чакането и историята (К8).
///
/// Не се променя на място: всяка промяна дава нов запис, който отива на диска
/// цял.
final class FirstRing {
  const FirstRing({
    required this.dataSetId,
    required this.personId,
    required this.checkedUntil,
    this.lastMapVersion = 0,
    this.lastPressNumber = 0,
    this.names = const [],
    this.waits = const [],
    this.entries = const [],
    this.times = RingTimes.usual,
  });

  /// Хвърля [NewerFormatException] за по-нов формат и [FormatException], когато
  /// липсва поле или видът му е друг.
  factory FirstRing.fromJson(Object? json) {
    final node = _Node(json);
    if (node.integer('formatVersion') > firstRingFormat) {
      throw const NewerFormatException();
    }
    return FirstRing(
      dataSetId: node.text('dataSetId'),
      personId: node.text('personId'),
      checkedUntil: node.integer('checkedUntil'),
      lastMapVersion: node.integer('lastMapVersion'),
      lastPressNumber: node.integer('lastPressNumber'),
      names: node.list('names', MedicineName._fromJson),
      waits: node.list('waits', IntakeWait._fromJson),
      entries: node.list('entries', IntakeEntry._fromJson),
      times: node.has('times')
          ? RingTimes.fromJson(node.object('times'))
          : RingTimes.usual,
    );
  }

  final String dataSetId;

  /// Един за всички имена; в U3 става първият човек.
  final String personId;

  /// Докъде са проверени изтеклите приеми (BR4.11).
  final int checkedUntil;
  final int lastMapVersion;
  final int lastPressNumber;
  final List<MedicineName> names;
  final List<IntakeWait> waits;

  /// Само се добавя; за всеки прием действа последният ред (BR5.5).
  final List<IntakeEntry> entries;

  /// В записа ги има само когато не са обичайните.
  final RingTimes times;

  /// Името, въведено от човека. Пробните не се броят (BR1.3).
  MedicineName? get ownName => names.where((name) => !name.isTest).firstOrNull;

  MedicineName? nameOf(IntakeKey key) => names
      .where((name) => name.planId == key.planId && name.slotId == key.slotId)
      .firstOrNull;

  IntakeWait? waitFor(String intakeKey) =>
      waits.where((wait) => wait.intakeKey == intakeKey).firstOrNull;

  Iterable<IntakeEntry> entriesFor(String intakeKey) =>
      entries.where((entry) => entry.intakeKey == intakeKey);

  FirstRing copyWith({
    int? checkedUntil,
    int? lastMapVersion,
    int? lastPressNumber,
    List<MedicineName>? names,
    List<IntakeWait>? waits,
    List<IntakeEntry>? entries,
    RingTimes? times,
  }) => FirstRing(
    dataSetId: dataSetId,
    personId: personId,
    checkedUntil: checkedUntil ?? this.checkedUntil,
    lastMapVersion: lastMapVersion ?? this.lastMapVersion,
    lastPressNumber: lastPressNumber ?? this.lastPressNumber,
    names: names ?? this.names,
    waits: waits ?? this.waits,
    entries: entries ?? this.entries,
    times: times ?? this.times,
  );

  JsonMap toJson() => {
    'formatVersion': firstRingFormat,
    'dataSetId': dataSetId,
    'lastMapVersion': lastMapVersion,
    'checkedUntil': checkedUntil,
    'lastPressNumber': lastPressNumber,
    'personId': personId,
    'names': [for (final name in names) name._toJson()],
    'waits': [for (final wait in waits) wait._toJson()],
    'entries': [for (final entry in entries) entry._toJson()],
    if (times != RingTimes.usual) 'times': times._toJson(),
  };
}

/// Име, за което звъни всеки ден.
final class MedicineName {
  const MedicineName({
    required this.medicineId,
    required this.planId,
    required this.slotId,
    required this.name,
    required this.createdAt,
    required this.versions,
    this.isTest = false,
  });

  factory MedicineName._fromJson(Object? json) {
    final node = _Node(json);
    final versions = node.list('versions', NameTime._fromJson);
    if (versions.isEmpty) throw const FormatException('Име без час.');
    return MedicineName(
      medicineId: node.text('medicineId'),
      planId: node.text('planId'),
      slotId: node.text('slotId'),
      name: node.text('name'),
      isTest: node.flag('isTest'),
      createdAt: node.integer('createdAt'),
      versions: versions,
    );
  }

  final String medicineId;
  final String planId;
  final String slotId;
  final String name;
  final bool isTest;
  final int createdAt;

  /// Поне една, по реда на добавяне.
  final List<NameTime> versions;

  MedicineName copyWith({String? name, List<NameTime>? versions}) =>
      MedicineName(
        medicineId: medicineId,
        planId: planId,
        slotId: slotId,
        name: name ?? this.name,
        isTest: isTest,
        createdAt: createdAt,
        versions: versions ?? this.versions,
      );

  /// Приемите на името по местния час на телефона (BR2.2).
  DailySchedule schedule(UtcOffset offsetAt) => DailySchedule(
    planId: planId,
    slotId: slotId,
    versions: [for (final version in versions) version.time],
    offsetAt: offsetAt,
  );

  JsonMap _toJson() => {
    'medicineId': medicineId,
    'planId': planId,
    'slotId': slotId,
    'name': name,
    'isTest': isTest,
    'createdAt': createdAt,
    'versions': [for (final version in versions) version._toJson()],
  };
}

/// Версия на часа (`TimeVersion` от К8) със зоната и момента на записа ѝ.
final class NameTime {
  const NameTime({
    required this.time,
    required this.zone,
    required this.createdAt,
  });

  factory NameTime._fromJson(Object? json) {
    final node = _Node(json);
    return NameTime(
      time: TimeVersion(
        planVersionId: node.text('planVersionId'),
        localTime: LocalTime.parse(node.text('localTime')),
        fromDate: LocalDate.parse(node.text('fromDate')),
      ),
      zone: node.text('zone'),
      createdAt: node.integer('createdAt'),
    );
  }

  final TimeVersion time;

  /// Зоната на телефона при записа; в U1 не участва в смятането.
  final String zone;
  final int createdAt;

  JsonMap _toJson() => {
    'planVersionId': time.planVersionId,
    'localTime': '${time.localTime}',
    'zone': zone,
    'fromDate': '${time.fromDate}',
    'createdAt': createdAt,
  };
}

/// Прием, чийто час е дошъл и няма отговор.
final class IntakeWait {
  const IntakeWait({
    required this.intakeKey,
    required this.planVersionId,
    required this.plannedAt,
    required this.windowStart,
    required this.attemptsFrom,
  });

  factory IntakeWait._fromJson(Object? json) {
    final node = _Node(json);
    return IntakeWait(
      intakeKey: node.text('intakeKey'),
      planVersionId: node.text('planVersionId'),
      plannedAt: node.integer('plannedAt'),
      windowStart: node.integer('windowStart'),
      attemptsFrom: node.integer('attemptsFrom'),
    );
  }

  final String intakeKey;
  final String planVersionId;
  final int plannedAt;
  final int windowStart;

  /// Откога се броят опитите: часът или 5 минути след „Спри звука“ и „Не е
  /// взето“.
  final int attemptsFrom;

  JsonMap _toJson() => {
    'intakeKey': intakeKey,
    'planVersionId': planVersionId,
    'plannedAt': plannedAt,
    'windowStart': windowStart,
    'attemptsFrom': attemptsFrom,
  };
}

/// Състоянието, което един ред записва. `waiting` е „Не е взето“.
enum IntakeState { taken, noAnswer, waiting }

/// Ред в историята на един прием.
final class IntakeEntry {
  const IntakeEntry({
    required this.intakeKey,
    required this.planVersionId,
    required this.state,
    required this.plannedAt,
    required this.zone,
    required this.recordedAt,
    required this.pressNumber,
    this.takenAt,
  });

  factory IntakeEntry._fromJson(Object? json) {
    final node = _Node(json);
    final state = IntakeState.values.asNameMap()[node.text('state')];
    if (state == null) throw const FormatException('Непознато състояние.');
    return IntakeEntry(
      intakeKey: node.text('intakeKey'),
      planVersionId: node.text('planVersionId'),
      state: state,
      plannedAt: node.integer('plannedAt'),
      takenAt: node.integerOrNull('takenAt'),
      zone: node.text('zone'),
      recordedAt: node.integer('recordedAt'),
      pressNumber: node.integer('pressNumber'),
    );
  }

  final String intakeKey;
  final String planVersionId;
  final IntakeState state;
  final int plannedAt;

  /// Има го само при `taken`.
  final int? takenAt;
  final String zone;

  /// Моментът на натискането, а не на обработката.
  final int recordedAt;
  final int pressNumber;

  JsonMap _toJson() => {
    'intakeKey': intakeKey,
    'planVersionId': planVersionId,
    'state': state.name,
    'plannedAt': plannedAt,
    'takenAt': ?takenAt,
    'zone': zone,
    'recordedAt': recordedAt,
    'pressNumber': pressNumber,
  };
}

/// Обект от JSON с проверка на полетата. Съобщенията носят само името на
/// полето, никога стойността му.
extension type _Node._(JsonMap _map) {
  factory _Node(Object? json) => json is JsonMap
      ? _Node._(json)
      : throw const FormatException('Очаква се обект.');

  T _field<T extends Object>(String name) => switch (_map[name]) {
    final T value => value,
    _ => throw FormatException('Липсва или е сгрешено поле $name.'),
  };

  bool has(String name) => _map.containsKey(name);
  Object? object(String name) => _map[name];
  int integer(String name) => _field(name);
  bool flag(String name) => _field(name);

  String text(String name) {
    final text = _field<String>(name);
    return text.isEmpty ? throw FormatException('Празно поле $name.') : text;
  }

  int? integerOrNull(String name) => _map[name] == null ? null : integer(name);

  List<T> list<T>(String name, T Function(Object?) read) => [
    for (final item in _field<List<Object?>>(name)) read(item),
  ];
}
