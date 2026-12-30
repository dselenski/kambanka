@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/world.dart';

FourHours _morning(String time) => fourHours(time, '13:00', '20:00', '22:00');

/// „Сутрин“ е 7:00 в делник и 12:00 в почивен ден: от неделя до понеделник има
/// 19 часа.
final _lateWeekend = hoursSet(_morning('7:00'), restDay: _morning('12:00'));

/// Поредица от две лекарства, която започва в [first] и трае [minutes].
Future<List<PlanId>> _lasting(
  World world,
  int minutes, {
  String first = 'сутрин',
  DraftDaysOf days = const DraftEveryDay(),
}) => world.createAll([
  draft(clock([first], days: days)),
  draft(afterPrevious(minutes)),
]);

void main() {
  group('П48 нови часове за частите от деня', () {
    test('П48.1 засегнати са само плановете, на които се мести „сутрин“, и '
        'предстоящите', () async {
      final world = World('4.01 0:30');
      await world.newPerson();
      await world.newPerson(otherPerson);
      final active = await world.create(draft(clock(['сутрин'])));
      final paused = await world.create(draft(clock(['сутрин', '15:00'])));
      await world.create(draft(clock(['8:00'])));
      final stopped = await world.create(draft(clock(['сутрин'])));
      await world.create(draft(clock(['сутрин']), owner: otherPerson));
      await world.create(
        draft(clock(['сутрин']), end: const DraftDays(days: 1)),
      );
      final upcoming = await world.create(draft(clock(['10:00'])));
      final cancelled = await world.create(draft(clock(['8:00'])));
      // Часът му не се мести, макар че и той е по част от деня.
      await world.create(draft(clock(['вечер'])));
      world.moveTo('5.01 7:00');
      await world.takeAllFrom('4.01 0:30');
      await world.pause(paused);
      await world.stop(stopped);
      await world.edit(
        upcoming,
        draft(clock(['сутрин'])),
        from: FromDate(date: day('10.01')),
      );
      // Предстоящата „сутрин“ е отменена, преди да започне (BR6.7).
      await world.edit(
        cancelled,
        draft(clock(['сутрин'])),
        from: FromDate(date: day('10.01')),
      );
      final replaced = await world.edit(
        cancelled,
        draft(clock(['8:00'], dose: pills(2))),
      );
      expect(replaced.cancelsUpcomingFrom, at('10.01 0:00'));

      final outcome = await world.hours(hoursSet(_morning('9:00')));
      expect(
        outcome.affectedPlans,
        unorderedEquals([active, paused, upcoming]),
      );
      final record = outcome.records.single as DayPartHours;
      expect(record.person, person);
      expect(record.effectiveFrom, at('5.01 7:00'));
      expect(record.hours, hoursSet(_morning('9:00')));
    });

    test('П48.2 „сутрин“ става 9:00, а планът има и точен час 9:00: '
        'отказ', () async {
      final world = World('4.01 0:30');
      await world.newPerson();
      final plan = await world.create(draft(clock(['сутрин', '9:00'])));
      final rule =
          ((await world.newest(plan)).timetable!.phases.single as IntakePhase)
                  .rule
              as ClockRule;

      // Само в делник, за да е съвпадението едно.
      final problems = await world.refuse(
        ChangeHours(
          person: person,
          hours: hoursSet(_morning('9:00'), restDay: _morning('8:00')),
          phoneZone: world.phoneZone,
        ),
      );
      final problem = problems.single;
      expect(problem.code, ProblemCode.sameTime);
      expect(problem.plans, [plan]);
      expect(
        problem.slots,
        unorderedEquals([for (final one in rule.slots) one.id]),
      );
    });

    test('П48.3 „сутрин“, взета в 8:00, не звъни пак в 9:00', () async {
      final world = World('5.01 0:30');
      await world.newPerson();
      final plan = await world.create(draft(clock(['сутрин'])));
      world.moveTo('5.01 8:30');
      await world.take(plan, '5.01 8:00');
      await world.hours(hoursSet(_morning('9:00')));

      expect(await world.ringsOn('5.01'), isEmpty);
      expect(await world.ringsOn('6.01'), ['6.01 9:00, доза 1']);
    });

    test('П48.4 в 8:30 „сутрин“ става от 9:00 на 8:00: днес в 9:00, утре в '
        '8:00', () async {
      final world = World('5.01 0:30');
      await world.newPerson();
      await world.hours(hoursSet(_morning('9:00')));
      await world.create(draft(clock(['сутрин'])));
      world.moveTo('5.01 8:30');
      await world.hours(hoursSet(_morning('8:00')));

      expect(await world.ringsOn('5.01'), ['5.01 9:00, доза 1']);
      expect(await world.ringsOn('6.01'), ['6.01 8:00, доза 1']);
    });

    test('П48.5 с новите часове поредица не свършва преди следващото си '
        'начало: отказ с нейните планове', () async {
      // 20 часа не се събират в 19; границата е 19 часа без един (BR7.4).
      for (final minutes in [1200, 1080]) {
        final world = World('5.01 0:30');
        await world.newPerson();
        final plans = await _lasting(world, minutes);
        // Тези не пречат: без поредица и поредица в точен час.
        await world.create(draft(clock(['сутрин'])));
        await _lasting(world, minutes, first: '9:00');

        final problem = (await world.refuse(
          ChangeHours(
            person: person,
            hours: _lateWeekend,
            phoneZone: world.phoneZone,
          ),
        )).single;
        expect(problem.code, ProblemCode.sequenceTooLong);
        expect(problem.plans, unorderedEquals(plans), reason: '$minutes');
      }
    });

    test('П48.6 със същите часове поредица, която се събира, се мести с '
        '„сутрин“', () async {
      final world = World('5.01 0:30');
      await world.newPerson();
      final [everyDay, _] = await _lasting(world, 1079);
      // Само в делник между две начала има 24 часа.
      final [workday, _] = await _lasting(
        world,
        1200,
        days: onDays(Weekday.values.toSet().difference(weekend)),
      );
      await world.hours(_lateWeekend);

      expect(await world.rings('8.01 0:00', '12.01 0:00', plan: everyDay), [
        '8.01 7:00, доза 1',
        '9.01 12:00, доза 1',
        '10.01 12:00, доза 1',
        '11.01 7:00, доза 1',
      ]);
      expect(
        await world.rings('8.01 0:00', '12.01 0:00', plan: workday),
        daily(['8.01', '11.01'], ['7:00']),
      );
    });
  });

  test('П51 нов човек започва с 8:00, 13:00, 20:00 и 22:00', () async {
    final world = World('8.01 0:30');
    final outcome = await world.newPerson();
    final record = outcome.records.single as DayPartHours;
    expect(record.person, person);
    expect(record.hours, startHours);
    expect((await world.store.load(person)).hours, [record]);

    await world.create(
      draft(clock(['сутрин', 'обед', 'вечер', 'преди лягане'])),
    );
    // Петък и събота: в почивния ден часовете са същите.
    expect(
      await world.rings('8.01 0:30', '10.01 0:00'),
      daily(['8.01', '9.01'], ['8:00', '13:00', '20:00', '22:00']),
    );
  });

  test('П52 „сутрин“ е 7:00 в делник и 9:00 в почивен ден', () async {
    final world = World('4.01 0:30');
    await world.newPerson();
    await world.hours(hoursSet(_morning('7:00'), restDay: _morning('9:00')));
    await world.create(draft(clock(['сутрин'])));

    expect(await world.rings('4.01 0:30', '11.01 0:00'), [
      ...daily(dates('4.01', 5), ['7:00']),
      ...daily(['9.01', '10.01'], ['9:00']),
    ]);
  });
}
