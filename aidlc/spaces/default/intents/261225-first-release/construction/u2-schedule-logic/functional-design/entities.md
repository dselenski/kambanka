# Логика на графика: данни

Източник са `unit-of-work.md` (U2), `components.md` (Schedule), `requirements.md` и договорът К6 в `contract-summary.md`. Правилата `BR…` са в [rules.md](rules.md), а редът на действията във [functional-spec.md](functional-spec.md).

- **Момент** е цяло число милисекунди в UTC. **Дата**, **час** и **ден от седмицата** са без зона и се четат по зоната на версията.
- **Пази се** значи, че данните отиват в базата (U3). **Не се пази** значи, че се смята всеки път.
- Идентификаторите са случайни, глобални и без значение. Всеки пазен запис има и `recordedAt` и `author` (FR18.4); в списъка не се повтарят.

```yaml
entities:
  # Пазят се
  - entity: Plan
    description: Едно назначение на един човек. Всичко, което се сменя, е във версиите му.
    attributes:
      - { name: planId, type: id, required: true, unique: true }
      - { name: personId, type: id, required: true, references: Person }
      - { name: subjectKind, type: enum, required: true, allowed: [medicine, activity] }
      - { name: medicineId, type: id, required: false, references: Medicine, constraints: "само при medicine" }
      - { name: activityId, type: id, required: false, references: Activity, constraints: "само при activity" }
    constraints:
      - "Точно едно от medicineId и activityId е попълнено."
      - "Има поне една версия."
    relationships:
      - { to: PlanVersion, cardinality: "1 към 1..*", direction: съдържа }
      - { to: Activity, cardinality: "0..* към 0..1", direction: сочи }

  - entity: Activity
    description: Упражнение, терапия или измерване. Само структура, без екран.
    attributes:
      - { name: activityId, type: id, required: true, unique: true }
      - { name: personId, type: id, required: true, references: Person }
      - { name: kind, type: enum, required: true, allowed: [exercise, therapy, measurement] }
      - { name: name, type: text, required: true }
      - { name: instructions, type: text, required: false }

  - entity: PlanVersion
    description: Графикът от даден момент нататък. Само се добавя (BR6.1).
    attributes:
      - { name: planVersionId, type: id, required: true, unique: true }
      - { name: planId, type: id, required: true, references: Plan }
      - { name: changeNumber, type: integer, required: true, min: 1, constraints: "расте с всяка промяна в плана; версиите от една промяна имат един номер" }
      - { name: effectiveFrom, type: moment, required: true, constraints: "смята се по BR6.2 до BR6.6" }
      - { name: cancelsVersionIds, type: "списък от id", required: true, default: празен, constraints: "предстоящите версии, които тази промяна отменя (BR6.7)" }
      - { name: zone, type: "име на часова зона", required: true, constraints: "например Europe/Sofia; не е отместване" }
      - { name: status, type: enum, required: true, allowed: [active, paused, stopped] }
      - { name: mealNote, type: enum, required: true, default: none, allowed: [none, before, during, after] }
      - { name: sequenceId, type: id, required: false }
      - { name: sequencePosition, type: integer, required: false, min: 1 }
      - { name: phases, type: "списък от Phase", required: true, constraints: "празен значи „Засега без график“" }
      - { name: repeatPhases, type: boolean, required: true, default: false, constraints: "цикъл, например 21 дни прием и 7 дни почивка" }
      - { name: constraints, type: "списък от PlanConstraint", required: true, default: празен }
    constraints:
      - "sequenceId и sequencePosition са попълнени заедно или празни заедно."
      - "За един план има най-много една предстояща версия, която не е отменена (BR6.7)."
      - "Името на лекарството и формата не са тук; смяната им не прави версия (FR6.5)."
    relationships:
      - { to: Phase, cardinality: "1 към 0..*", direction: съдържа }
      - { to: PlanConstraint, cardinality: "1 към 0..*", direction: съдържа }

  - entity: Phase
    description: Част от назначението с начало, край и едно правило за времето.
    attributes:
      - { name: startDate, type: date, required: true, constraints: "ден 1 на фазата по BR4.1; при следваща фаза е денят след края на предишната" }
      - { name: end, type: PhaseEnd, required: true, default: none }
      - { name: rule, type: TimeRule, required: true }
      - { name: isRest, type: boolean, required: true, default: false, constraints: "почивка: дните се броят, приеми няма" }
    constraints:
      - "Точно едно правило за времето."
      - "Само последната фаза може да е без край."

  - entity: PhaseEnd
    description: Край на фаза.
    attributes:
      - { name: kind, type: enum, required: true, allowed: [none, days, date, count, packageEmpty] }
      - { name: days, type: integer, required: false, min: 1, constraints: "както е въведено; пази се за показване" }
      - { name: lastDate, type: date, required: false, constraints: "последният ден, включително; при days се смята по BR4.1 и BR4.2 и се записва" }
      - { name: count, type: integer, required: false, min: 1 }
      - { name: countFrom, type: moment, required: false, constraints: "при count: откога се броят приемите; празно значи от началото на фазата (BR4.2, BR4.3)" }

  - entity: TimeRule
    description: Кога са приемите във фазата.
    attributes:
      - { name: kind, type: enum, required: true, allowed: [clock, everyHours, sinceLast, afterPrevious, event, asNeeded, dates] }
      - { name: days, type: DayPattern, required: false, constraints: "при clock" }
      - { name: slots, type: "списък от Slot", required: false, constraints: "поне едно при всеки вид, освен почивка; носи дозата. При everyHours се създават по BR3.1 до BR3.3. При sinceLast, asNeeded, event, afterPrevious и интервал с изминало време е точно едно, без час" }
      - { name: everyMinutes, type: integer, required: false, min: 60, max: 4320, constraints: "при everyHours и sinceLast; цели часове, от 1 до 72" }
      - { name: firstTime, type: "час и минута", required: false, constraints: "при everyHours" }
      - { name: countFrom, type: moment, required: false, constraints: "при everyHours е началото на броенето (BR3.2, BR3.3); при sinceLast е моментът на първия прием; празно при sinceLast значи, че се чака първи час (BR5.6)" }
      - { name: startOrdinal, type: integer, required: false, min: 1, constraints: "номерът на приема в countFrom; само при everyHours с изминало време (BR3.7)" }
      - { name: waitMinutes, type: integer, required: false, min: 1, constraints: "при afterPrevious: изчакването след предишното участващо в повторението; не се гледа, когато самото то е първо (BR5.9)" }
      - { name: event, type: enum, required: false, allowed: [otherIntake, wakeUp, meal, bedtime, firstUnlock], constraints: "при event" }
      - { name: meal, type: enum, required: false, allowed: [breakfast, lunch, dinner], constraints: "задължително при event meal, иначе празно" }
      - { name: eventPlanId, type: id, required: false, references: Plan, constraints: "задължително при event otherIntake, иначе празно; план на същия човек" }
      - { name: eventOffsetMinutes, type: integer, required: false, constraints: "при event; минус значи преди събитието" }
      - { name: windowStart, type: "час и минута", required: false, constraints: "при event" }
      - { name: windowEnd, type: "час и минута", required: false, constraints: "при event" }
      - { name: exactTimes, type: "списък от дата и slotId", required: false, constraints: "при dates; часът е в мястото" }

  - entity: DayPattern
    description: Дните на правило по часовник.
    attributes:
      - { name: kind, type: enum, required: true, allowed: [everyDay, weekdays, everyNDays, everyNWeeks, everyNMonths] }
      - { name: weekdays, type: "множество от дни", required: false, constraints: "поне един при weekdays и everyNWeeks" }
      - { name: every, type: integer, required: false, min: 1, constraints: "при everyNDays, everyNWeeks и everyNMonths; през 1 ден е everyDay" }
      - { name: anchorDate, type: date, required: false, constraints: "първият ден, от който се брои; при everyNWeeks се броят седмици от понеделник, но преди него прием няма; при everyNMonths дава и числото на месеца" }

  - entity: Slot
    description: Едно място в деня.
    attributes:
      - { name: slotId, type: id, required: true, unique: true, constraints: "постоянен, влиза в ключа (BR1.1)" }
      - { name: dayPart, type: enum, required: false, allowed: [morning, noon, evening, bedtime] }
      - { name: time, type: "час и минута", required: false }
      - { name: dose, type: Dose, required: false, constraints: "празна значи, че не е въведена (BR8.4)" }
      - { name: doseByDay, type: "списък от Dose", required: false, constraints: "редуване: една доза за всеки пореден ден от правилото (случай 12)" }
      - { name: action, type: enum, required: false, allowed: [apply, remove], constraints: "лепенка (случай 16)" }
      - { name: weekdays, type: "множество от дни", required: false, constraints: "когато мястото е само в част от дните на правилото" }
      - { name: bodySites, type: "списък от текст", required: false, constraints: "една стойност значи винаги това място; няколко стойности значат редуване (случаи 17 и 18)" }
    constraints:
      - "При clock точно едно от dayPart и time е попълнено. При dates и при everyHours с дата в ключа е попълнено само time. При останалите видове няма нито едно: мястото носи само дозата."

  - entity: Dose
    description: Количество, въведено от човека.
    attributes:
      - { name: kind, type: enum, required: true, allowed: [amount, atIntake], constraints: "atIntake: решава се при приема (случай 19)" }
      - { name: amount, type: "точно дробно число", required: false, constraints: "над 0; ½ и ¼ се пазят точно" }
      - { name: unit, type: text, required: false, constraints: "мярката от лекарството при записа" }

  - entity: PlanConstraint
    description: Граница, въведена от човека по указание на лекаря или листовката. Само се пази и не мести приеми.
    attributes:
      - { name: kind, type: enum, required: true, allowed: [distanceFromPlan, maxPerDay, minBetween, onTimeWindow] }
      - { name: otherPlanId, type: id, required: false, references: Plan }
      - { name: minutes, type: integer, required: false, min: 1 }
      - { name: count, type: integer, required: false, min: 1 }

  - entity: PersonStop
    description: Скриване и връщане на човек. Спира плановете му, без да пипа версиите им.
    attributes:
      - { name: personStopId, type: id, required: true, unique: true }
      - { name: personId, type: id, required: true, references: Person }
      - { name: stoppedFrom, type: moment, required: true }
      - { name: resumedFrom, type: moment, required: false, constraints: "след stoppedFrom; празно, докато е скрит" }
    constraints:
      - "Един човек има най-много едно спиране без край."
      - "Връщането попълва само resumedFrom, а записаното вече не се сменя."

  - entity: DayPartHours
    description: Часовете за частите от деня на един човек от даден момент. Само се добавя.
    attributes:
      - { name: dayPartHoursId, type: id, required: true, unique: true }
      - { name: personId, type: id, required: true, references: Person }
      - { name: changeNumber, type: integer, required: true, min: 1, constraints: "расте за човека" }
      - { name: effectiveFrom, type: moment, required: true }
      - { name: workdayHours, type: "четири часа", required: true, default: "8:00, 13:00, 20:00, 22:00" }
      - { name: restDayHours, type: "четири часа", required: true, default: "както в делник" }
      - { name: restDays, type: "множество от дни", required: true, default: "събота и неделя" }

  # Не се пазят
  - entity: PlanSet
    description: Всичко, по което се смята за един човек или за всички.
    attributes:
      - { name: plans, type: "списък от Plan с версиите", required: true }
      - { name: hours, type: "списък от DayPartHours", required: true }
      - { name: stops, type: "списък от PersonStop", required: true }

  - entity: LastIntake
    description: Какво знае историята за един прием. Дава го Intakes; Schedule само го чете.
    attributes:
      - { name: planId, type: id, required: true }
      - { name: intakeKey, type: key, required: false, constraints: "празно при „Друг прием“" }
      - { name: planVersionId, type: id, required: false }
      - { name: state, type: enum, required: true, allowed: [waiting, snoozed, taken, skipped, noAnswer] }
      - { name: plannedAt, type: moment, required: false }
      - { name: takenAt, type: moment, required: false, constraints: "действителният час, само при taken" }
      - { name: recordedAt, type: moment, required: true }
      - { name: late, type: boolean, required: true, default: false, constraints: "само при noAnswer: записан е на по-късна дата от границата на приема, по часовника на телефона, защото той е бил изключен (К2, BR5.4). Решава се веднъж, при записа" }
      - { name: countFrom, type: moment, required: false, constraints: "при sinceLast: откога се брои следващият след пропуснат или без отговор, когато заради преместен часовник е различно от plannedAt (countFrom от К1); празно значи plannedAt. Пази се и след отговора" }
    constraints:
      - "По едно действащо състояние за ключ. „Отмени“ и поправка вече са приложени."
      - "Подават се всички записани приеми за дните, за които се смята, всички чакащи и отложени. Колкото и да са стари, се подават и: при sinceLast последният взет и последният затворен по часа, от който се брои (BR5.5); при план, който има или е имал ключове с номер, приемът с най-голям номер, какъвто и да е сегашният вид; при поредица всички приеми от последното започнало повторение и от всяко по-старо, в което има запис, но някой прием още няма състояние; при sinceLast с край по брой всички приеми от началото на броенето."
      - "Заявките, с които Intakes ги събира, са в договора К6. Повече приеми от нужните не променят отговора: това се проверява с тест, който подава всички."

  - entity: PlanDraft
    description: Въведеното, преди да стане версия. Може да е непълно.
    attributes:
      - { name: planId, type: id, required: false, constraints: "празно при нов план" }
      - { name: personId, type: id, required: true }
      - { name: subjectKind, type: enum, required: false, allowed: [medicine, activity], constraints: "при нов план" }
      - { name: medicineId, type: id, required: false, constraints: "при нов план за лекарство" }
      - { name: activityId, type: id, required: false, constraints: "при нов план за дейност" }
      - { name: zone, type: "име на часова зона", required: true, constraints: "зоната на телефона" }
      - { name: startDate, type: date, required: false, constraints: "първият ден, когато го избира човекът" }
      - { name: content, type: "полетата на PlanVersion без номер, начало и състояние", required: true, constraints: "slotId се подава празен; дава го change (BR6.13)" }
      - { name: chosen, type: "множество от [kind, times, count, interval, end]", required: true, default: празно, constraints: "какво е избрал човекът на екрана, и когато стойността е същата като досега: вид, час или част от деня, брой пъти, интервал, край. По него решават BR4.2, BR6.2, BR6.5 и BR6.6. При нов план не се гледа" }

  - entity: PlanChange
    description: Едно действие на човека върху план, поредица или часове.
    attributes:
      - { name: kind, type: enum, required: true, allowed: [create, edit, pause, resume, stop, editSequence, leaveSequence, setFirstTime, newPerson, dayPartHours, hidePerson, showPerson] }
      - { name: planId, type: id, required: false, constraints: "целта при edit, pause, resume, stop, editSequence, leaveSequence и setFirstTime; в поредица сочи кое да е нейно лекарство, при editSequence и план, който с тази промяна влиза в поредица, а при leaveSequence онова, което излиза" }
      - { name: personId, type: id, required: false, constraints: "целта при newPerson, dayPartHours, hidePerson и showPerson" }
      - { name: hours, type: "набор от DayPartHours: делник, почивен ден, кои дни са почивни", required: false, constraints: "при dayPartHours" }
      - { name: drafts, type: "списък от PlanDraft", required: true, default: празен }
      - { name: from, type: enum, required: false, allowed: [today, tomorrow, date] }
      - { name: fromDate, type: date, required: false, constraints: "при date; не преди днес (BR7.2)" }
      - { name: firstAt, type: moment, required: false, constraints: "първият прием при sinceLast" }
      - { name: phoneZone, type: "име на часова зона", required: true }
    constraints:
      - "Кое действие какво носи и какво записва, е в таблицата „Промените“ по-долу."

  - entity: ChangeOutcome
    description: Какво ще се запише и какво трябва да се каже преди това.
    attributes:
      - { name: records, type: "списък от записи", required: true, constraints: "всички се записват наведнъж или нито един" }
      - { name: problems, type: "списък от ScheduleProblem", required: true, constraints: "ако не е празен, records е празен; effectiveFrom, movedToNextDay и suggestedFirstAt се връщат и тогава, за да се каже причината" }
      - { name: effectiveFrom, type: moment, required: false }
      - { name: suggestedFirstAt, type: moment, required: false, constraints: "при sinceLast с нов интервал или минаване на местния час: насроченият прием по досегашната версия, ако не е преди effectiveFrom; иначе празно (BR5.6)" }
      - { name: affectedPlanIds, type: "списък от id", required: true, default: празен, constraints: "плановете, чиито приеми се местят" }
      - { name: movedToNextDay, type: boolean, required: true, default: false }
      - { name: cancelsUpcomingFrom, type: moment, required: false, constraints: "откога беше предстоящата промяна, която отпада" }
      - { name: sequenceFinishesOld, type: boolean, required: true, default: false }

  - entity: DueIntake
    description: Един сметнат прием.
    attributes:
      - { name: intakeKey, type: key, required: true, unique: true }
      - { name: planVersionId, type: id, required: true }
      - { name: slotId, type: id, required: false, constraints: "празно при ключ с номер; дозата е в полето dose и идва от мястото във фазата на приема" }
      - { name: plannedAt, type: moment, required: true }
      - { name: planDate, type: date, required: false, constraints: "денят по плана (BR2.3)" }
      - { name: setTime, type: "час и минута", required: false, constraints: "зададеният час; празен, когато се брои изминало време" }
      - { name: zone, type: "име на часова зона", required: true }
      - { name: dose, type: Dose, required: false }
      - { name: nextIntakeAt, type: moment, required: false, constraints: "следващият прием по същия план (BR5.8)" }
      - { name: startedBy, type: key, required: false, constraints: "приемът, от чийто отговор е сметнат часът (BR5.1, BR5.5); при равни часове по-късният по ред. Празно при прием по часовник, при първи час и когато се брои от „Друг прием“" }
      - { name: followRule, type: FollowRule, required: false }

  - entity: FollowRule
    description: Как се насрочва следващият след отговор. Носи го картата (К1).
    attributes:
      - { name: kind, type: enum, required: true, allowed: [sequence, interval] }
      - { name: startsAfter, type: key, required: true, constraints: "приемът, който носи правилото" }
      - { name: steps, type: "списък от FollowStep", required: false, constraints: "при sequence: всички неотговорени след него, по ред" }
      - { name: endsBefore, type: moment, required: false, constraints: "при sequence е новото ѝ начало (BR5.4)" }
      - { name: planVersionId, type: id, required: false, constraints: "при interval: версията на следващия прием, а при нова основа нейната" }
      - { name: everyMinutes, type: integer, required: false, constraints: "при interval; от версията в planVersionId" }
      - { name: baseFrom, type: moment, required: false, constraints: "при interval, когато plannedAt на приема, който носи правилото, е преди началото на новата основа, по която е следващият (BR5.5), и когато тя вече е започнала: началото ѝ" }
      - { name: notBefore, type: moment, required: false, constraints: "заедно с baseFrom: въведеният първи час на новата основа. Когато отправният час е преди baseFrom, следващият е при взето по-късното от notBefore и takenAt плюс everyMinutes, а при пропуснато и без отговор е notBefore" }
      - { name: laterFrom, type: moment, required: false, constraints: "при interval, когато след plannedAt на приема, който носи правилото, започва друга неотменена версия със същата основа: началото ѝ" }
      - { name: laterPlanVersionId, type: id, required: false, constraints: "заедно с laterFrom: IF часът на следващия не е преди laterFrom THEN той е по тази версия, ELSE по planVersionId" }
      - { name: endsAt, type: moment, required: false, constraints: "при interval: след него приеми няма" }
      - { name: remaining, type: integer, required: false, constraints: "при interval с край по брой" }

  - entity: FollowStep
    description: Едно следващо лекарство в поредица. Полетата са като в К1.
    attributes:
      - { name: intakeKey, type: key, required: true }
      - { name: slotId, type: id, required: true }
      - { name: planId, type: id, required: true, constraints: "оттам Reminders знае лекарството и човека" }
      - { name: planVersionId, type: id, required: true }
      - { name: dose, type: Dose, required: false }
      - { name: afterTakenMinutes, type: integer, required: true, constraints: "waitMinutes на това лекарство" }
      - { name: afterMissedMinutes, type: integer, required: true, constraints: "същото число, броено от записа" }
      - { name: nextIntakeAt, type: moment, required: false, constraints: "BR5.8" }

  - entity: IntakeForecast
    description: Отговорът на смятането за период.
    attributes:
      - { name: intakes, type: "списък от DueIntake", required: true, constraints: "по момент, после по план" }
      - { name: expired, type: "списък от DueIntake", required: true, default: празен, constraints: "приеми от свършило повторение, които няма да звънят и нямат отговор (BR5.4), без FollowRule; plannedAt е новото начало, а при late е recordedAt на онзи запис" }
      - { name: notComputed, type: "списък от план и причина", required: true, constraints: "причини: needsFirstTime, eventRule, packageEmpty, unknownZone, zoneRangeMissing" }

  - entity: ScheduleProblem
    description: Какво пречи на записа.
    attributes:
      - { name: code, type: enum, required: true, allowed: [noDays, noTimes, noInterval, noFirstTime, noWait, noEnd, noFirstDay, firstDayPassed, endBeforeStart, noIntakes, sameTime, sequenceTooLong, sequenceTooShort, sequenceFirstNotClock, changeDatePassed, zoneFromToday, unknownZone, zoneRangeMissing], constraints: "последните две не са за човека: приложението взима нова таблица и опитва пак" }
      - { name: field, type: text, required: true, constraints: "името на полето, което екранът посочва" }
      - { name: planIds, type: "списък от id", required: true, default: празен, constraints: "засегнатите планове при sameTime от смяна на часовете" }
      - { name: slotIds, type: "списък от id", required: true, default: празен, constraints: "двете места при sameTime от нови часове за частите от деня" }
      - { name: draftSlots, type: "списък от цели числа", required: true, default: празен, constraints: "двете места при sameTime в чернова: поредните им номера в slots, от 0, защото там още няма slotId" }

  - entity: ZoneChanges
    description: Разликата с UTC на една зона и моментите, в които се сменя. Идва от телефона през ZoneSource.
    attributes:
      - { name: zone, type: "име на часова зона", required: true, unique: true }
      - { name: offsets, type: "списък от момент и отместване", required: true, constraints: "подредени по момент; първото е за coversFrom" }
      - { name: coversFrom, type: moment, required: true }
      - { name: coversUntil, type: moment, required: true, constraints: "извън двете граници не се смята (BR2.7)" }
```

## Промените

| `kind` | Цел | Носи | Записи, които връща |
|---|---|---|---|
| `create` | – | един `draft`, при поредица по един за всяко лекарство в ред; `firstAt` при `sinceLast` | Plan и PlanVersion за всеки |
| `edit` | `planId` | един `draft`, `from`, `firstAt` при `sinceLast` | PlanVersion; при план в поредица за всички в нея (BR6.11), а предстоящите им версии се отменят заедно |
| `editSequence` | `planId` | `drafts` за всички лекарства в новия ред, `from`; `draft` без `planId` е за ново лекарство | PlanVersion за всяко, а за ново лекарство и Plan |
| `leaveSequence` | `planId` | `draft` с новия график на излизащото, `from`; без `draft`, когато ще се изтрива | PlanVersion за всички; излизащото без `draft` е `stopped` |
| `pause`, `resume`, `stop` | `planId` | `firstAt` по избор при `resume` на `sinceLast` | PlanVersion за плана или за цялата поредица. При `pause` и `resume` с предстояща промяна: по BR6.8. При `stop` предстоящата само се отменя (BR6.9) |
| `setFirstTime` | `planId` | `firstAt` | PlanVersion; при предстояща промяна още една |
| `newPerson` | `personId` | нищо | DayPartHours с началните часове |
| `dayPartHours` | `personId` | `hours` | DayPartHours |
| `hidePerson` | `personId` | нищо | PersonStop |
| `showPerson` | `personId` | нищо | същият PersonStop с попълнено `resumedFrom` |

Други видове записи няма. Новите идентификатори идват отвън, от източник, който приложението подава; в тестовете е предвидим (BR1.3).

## Накратко

- **Пазят се** планът, версиите му с фазите, дейностите, часовете за частите от деня и скриването на човек. Всички само се добавят; единствено `resumedFrom` се попълва по-късно.
- **Не се пазят** приемите, прегледът и проблемите. Смятат се от горните, от последните отговори и от зададен момент.
- **Нови полета спрямо `components.md`:** `changeNumber`, `cancelsVersionIds` и `repeatPhases` в PlanVersion и `changeNumber` в DayPartHours. Първите две пазят реда на промените и отменената предстояща версия, без нищо да се трие. Третото описва случай 9. В правилото за времето и края са добавени `meal`, `eventPlanId` и `countFrom` на края, за да не се губи въведено.

## 26-те случая

| № | Къде се записва | Смята ли се |
|---|---|---|
| 1 | `clock`, `everyDay`, едно място в 9:00 | да |
| 2 | `clock`, `weekdays`, две места с различна доза | да |
| 3 | `end` с 14 дни | да |
| 4 | версии `paused` и `active` | да |
| 5 | `asNeeded` с едно място за дозата | приеми по план няма |
| 6 | три плана с един `sequenceId`; Б и В са `afterPrevious` | да |
| 7 | три плана с един и същ час | да |
| 8 | `sinceLast`, 480 минути, едно място без час за дозата | да |
| 9 | две фази, втората `isRest`, `repeatPhases` | да |
| 10 | `everyNDays` 2; `everyNMonths` 1 и 6 | да |
| 11 | три фази по 5 дни | да |
| 12 | `clock`, `everyDay`, едно място с `doseByDay` от две дози | да |
| 13 | `event` meal, `meal` breakfast, минус 30 минути | не: `eventRule` |
| 14 | `distanceFromPlan`, 120 минути | часовете да; границата само се пази |
| 15 | `asNeeded` с едно място, `maxPerDay` 3 и `minBetween` 360 минути | приеми по план няма; границите само се пазят |
| 16 | две места с `action` и различни `weekdays` | да |
| 17 | `everyNWeeks` или `weekdays`, `bodySites` | да; мястото на тялото избира човекът |
| 18 | места с по една стойност в `bodySites`; когато двете очи са в един и същ час, мястото е едно, със стойност „ляво и дясно“ | да |
| 19 | `Dose` с `atIntake` | да, с доза за вписване |
| 20 | `end` packageEmpty | часовете да; краят не: `packageEmpty` |
| 21 | `zone` във версията; `clock` и `everyHours` с 5 часа | да |
| 22 | `ZoneChanges` | да |
| 23 | нова версия от утре | да |
| 24 | ново лекарство и нов план; старият е `stopped` | да |
| 25 | `Activity`, `weekdays` | да |
| 26 | `event` firstUnlock с `windowStart` 6:00 и `windowEnd` 10:00 | не: `eventRule` |
