@Tags(['u1'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

const _minute = 60 * 1000;
const _hour = 60 * _minute;

/// 12.01.2027, 9:00 в София.
const _nine = 1799737200000;

/// 28.03.2027, 3:00 местно време става 4:00.
const _spring = 1806195600000;

/// 31.10.2027, 4:00 местно време става 3:00.
const _autumn = 1824944400000;

int _sofia(int moment) =>
    moment >= _spring && moment < _autumn ? 3 * 3600 : 2 * 3600;

final _today = LocalDate(2027, 1, 12);
final _tomorrow = LocalDate(2027, 1, 13);

TimeVersion _version(String id, String time, LocalDate from) => TimeVersion(
  planVersionId: id,
  localTime: LocalTime.parse(time),
  fromDate: from,
);

DailySchedule _schedule(
  List<TimeVersion> versions, {
  UtcOffset offsetAt = _sofia,
}) => DailySchedule(
  planId: 'plan-1',
  slotId: 'slot-1',
  versions: versions,
  offsetAt: offsetAt,
);

/// Малки тестове за графика. Писани са преди кода му.
void main() {
  group('приеми за дата', () {
    test('всяка дата има един прием с ключ, който не зависи от часа', () {
      final before = _schedule([_version('v1', '09:00', _today)])
          .intakeOn(_today)!;
      final after = _schedule([
        _version('v1', '09:00', _today),
        _version('v2', '09:40', _today),
      ]).intakeOn(_today)!;

      expect(before.plannedAt, _nine);
      expect(after.plannedAt, _nine + 40 * _minute);
      expect(before.intakeKey, 'plan-1|2027-01-12|slot-1');
      expect(after.intakeKey, before.intakeKey);
    });

    test('преди първата дата няма прием', () {
      final schedule = _schedule([_version('v1', '09:00', _today)]);
      expect(schedule.intakeOn(_today.addDays(-1)), isNull);
      expect(
        schedule.intakesBetween(_today.addDays(-3), _tomorrow),
        hasLength(2),
      );
    });

    test('датата минава през края на месец, година и високосен февруари', () {
      expect('${LocalDate(2026, 12, 31).addDays(1)}', '2027-01-01');
      expect('${LocalDate(2028, 2, 28).addDays(1)}', '2028-02-29');
      expect('${LocalDate(2027, 3, 1).addDays(-1)}', '2027-02-28');
    });
  });

  group('версии на часа', () {
    test('важи последната добавена, а не тази с най-късна дата', () {
      final schedule = _schedule([
        _version('v1', '09:00', _today.addDays(-5)),
        _version('v2', '08:00', _tomorrow),
        _version('v3', '09:40', _today),
      ]);
      expect(schedule.intakeOn(_today.addDays(-1))!.planVersionId, 'v1');
      expect(schedule.intakeOn(_today)!.planVersionId, 'v3');
      expect(schedule.intakeOn(_tomorrow)!.planVersionId, 'v3');
    });
  });

  group('смяна на времето в София', () {
    final from = LocalDate(2027, 1, 1);

    test('липсващ час: приемът е в първата съществуваща минута след него', () {
      for (final time in ['03:00', '03:30', '03:59']) {
        final intake = _schedule([_version('v1', time, from)])
            .intakeOn(LocalDate(2027, 3, 28))!;
        expect(intake.plannedAt, _spring, reason: time);
      }
      // Съседните часове съществуват и не се местят.
      final schedule = _schedule([_version('v1', '02:59', from)]);
      expect(
        schedule.intakeOn(LocalDate(2027, 3, 28))!.plannedAt,
        _spring - _minute,
      );
    });

    test('повторен час: приемът е веднъж, при първото му идване', () {
      final intake = _schedule([_version('v1', '03:30', from)])
          .intakeOn(LocalDate(2027, 10, 31))!;
      expect(intake.plannedAt, _autumn - 30 * _minute);
      expect(intake.nextIntakeAt, _autumn + 24 * _hour + 30 * _minute);
    });

    test('9:00 остава 9:00 през двете смени', () {
      final schedule = _schedule([_version('v1', '09:00', from)]);
      for (final date in [LocalDate(2027, 3, 28), LocalDate(2027, 10, 31)]) {
        final moment = schedule.intakeOn(date)!.plannedAt;
        expect('${LocalTime.at(moment, _sofia)}', '09:00');
        expect(LocalDate.at(moment, _sofia), date);
      }
    });

    test('същият час е по зоната, подадена отвън', () {
      final schedule = _schedule([
        _version('v1', '09:00', _today),
      ], offsetAt: (_) => -5 * 3600);
      expect(schedule.intakeOn(_today)!.plannedAt, _nine + 7 * _hour);
    });
  });

  group('граница', () {
    test('е 60 минути след часа', () {
      final intake = _schedule([_version('v1', '09:00', _today)])
          .intakeOn(_today)!;
      expect(intake.limitAt, _nine + 60 * _minute);
    });

    test('е следващият прием, когато той е по-рано', () {
      final intake = _schedule([
        _version('v1', '23:30', _today),
        _version('v2', '00:10', _tomorrow),
      ]).intakeOn(_today)!;
      expect(intake.nextIntakeAt, intake.plannedAt + 40 * _minute);
      expect(intake.limitAt, intake.nextIntakeAt);
    });
  });

  test('първата дата е днес само когато часът още не е минал', () {
    LocalDate first(String time) =>
        firstDate(LocalTime.parse(time), now: _nine, offsetAt: _sofia);
    expect(first('09:01'), _today);
    expect(first('09:00'), _tomorrow, reason: 'точно сега вече е минал');
    expect(first('08:59'), _tomorrow);
  });

  group('смяна на часа', () {
    /// Датата, от която важи новият час, или null, когато не се сменя нищо.
    LocalDate? change(
      List<TimeVersion> versions,
      String time, {
      required int now,
      bool todayAnswered = false,
    }) => _schedule(
      versions,
    ).changeDate(LocalTime.parse(time), now: now, todayAnswered: todayAnswered);
    final since = [_version('v1', '09:00', _today.addDays(-5))];

    test('седемте реда от таблицата в W3', () {
      expect(change(since, '09:40', now: _nine - 30 * _minute), _today);
      expect(change(since, '08:00', now: _nine - 30 * _minute), _tomorrow);
      expect(change(since, '09:40', now: _nine + 20 * _minute), _today);
      expect(change(since, '09:10', now: _nine + 20 * _minute), _tomorrow);
      expect(
        change(since, '09:40', now: _nine + 20 * _minute, todayAnswered: true),
        _tomorrow,
      );
      expect(
        change(since, '11:00', now: _nine + 90 * _minute, todayAnswered: true),
        _tomorrow,
      );
      expect(
        change(
          [_version('v1', '09:00', _tomorrow)],
          '15:00',
          now: _nine + 5 * _hour,
        ),
        _today,
      );
    });

    test('същият час не прави нова версия', () {
      expect(change(since, '09:00', now: _nine - _minute), isNull);
      expect(
        change(since, '09:00', now: _nine + _minute, todayAnswered: true),
        isNull,
      );
    });

    test('същият час поправя начало от избързала дата', () {
      final ahead = [_version('v1', '09:00', _today.addDays(2))];
      expect(change(ahead, '09:00', now: _nine - _hour), _today);
      expect(change(ahead, '09:00', now: _nine + _hour), _tomorrow);
      // Утре е правилното начало: няма какво да се поправя.
      final tomorrow = [_version('v1', '09:00', _tomorrow)];
      expect(change(tomorrow, '09:00', now: _nine + _hour), isNull);
    });

    test('„Запази“ без промяна мести върнатия прием на часа от екрана', () {
      final versions = [...since, _version('v2', '09:40', _tomorrow)];
      // Днешният прием е взет: екранът показва 9:40 и нищо не се мести.
      expect(
        change(
          versions,
          '09:40',
          now: _nine + 20 * _minute,
          todayAnswered: true,
        ),
        isNull,
      );
      // Върнат е с „Не е взето“ и 9:40 още не е минал.
      expect(change(versions, '09:40', now: _nine + 20 * _minute), _today);
      // 9:40 е минал: резултатът е същата версия от утре, затова няма нова.
      expect(change(versions, '09:40', now: _nine + 45 * _minute), isNull);
    });
  });

  test('невъзможен час, дата и ключ се отказват', () {
    for (final text in ['24:00', '09:60', '9:00', '', '09:00:00']) {
      expect(() => LocalTime.parse(text), throwsFormatException, reason: text);
    }
    for (final text in ['2027-02-30', '2027-1-2', 'днес']) {
      expect(() => LocalDate.parse(text), throwsFormatException, reason: text);
    }
    expect(IntakeKey.tryParse('plan-1|2027-01-12'), isNull);
    expect(IntakeKey.tryParse('plan-1|2027-02-30|slot-1'), isNull);
    final key = IntakeKey.tryParse('plan-1|2027-01-12|slot-1')!;
    expect((key.planId, key.date, key.slotId), ('plan-1', _today, 'slot-1'));
  });
}
