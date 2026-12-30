@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import '../../tool/measure_schedule.dart';
import 'support/stored.dart';

Duration _ms(int count) => Duration(milliseconds: count);

/// Присъдата на измерването; самите времена се мерят с `dart run`.
void main() {
  List<String> judged({
    int median = 100,
    int intakes = leastIntakes,
    bool isSame = true,
    List<PlanId> silent = const [],
  }) => judge(
    [(name: 'смяна', median: _ms(median), limit: _ms(100))],
    intakes: intakes,
    isSame: isSame,
    silent: silent,
  );

  test('точно на границите измерването минава', () {
    expect(judged(), isEmpty);
  });

  test('превишено време, малко приеми и друг отговор са провал', () {
    expect(judged(median: 101).single, contains('смяна: 101.0 мс'));
    expect(judged(intakes: leastIntakes - 1).single, contains('11999'));
    expect(judged(isSame: false).single, contains('цялата история'));
    expect(judged(silent: const [PlanId('a')]).single, contains('План a'));
  });

  test('медианата е средата, а не средното', () {
    expect(medianOf([_ms(900), _ms(1), _ms(2)]), _ms(2));
    expect(medianOf([_ms(900), _ms(1), _ms(2), _ms(4)]), _ms(3));
  });

  test('план без прием в периода се намира', () {
    final table = timetable('1.01', storedClock([slotAt('9:00')]));
    final plan = storedPlan('plan', [storedVersion(1, '1.01 0:00', table)]);
    final forecast = IntakeForecast(intakes: const [], notComputed: const []);
    expect(silentPlans(storedSet([plan]), forecast), [plan.head.id]);
  });
}
