# Логика на графика: план за кода

## Summary

- Builds: пакета, който смята кога е всеки прием, проверява въведен график и прави новите му версии; без екран, база и звънене
- Touches: `packages/schedule/`, `test/schedule/`, `test/acceptance/schedule/`, `tool/`, `.github/workflows/checks.yml`; в приложението само дневника за грешки (`ring_traces.dart`, `ring_press.dart` и `reminders_engine.dart` в `lib/reminders/`) и по един ред `import` в `lib/reminders/name_change.dart` и `lib/probe/test_rings.dart`; договора К6
- Tests: около 260 приемни, описани в `unit-test-instructions.md`, около 130 малки и 1000 случайни графика
- Adds: 1 поле, което никое изискване не назовава: `ScheduleProblem.draft`; see Assumptions

## Какво одобряваш с този план

1. **Приемните тестове** от [unit-test-instructions.md](unit-test-instructions.md). Пишат се точно по таблиците, преди кода. Списъкът с одобрените файлове в `contracts/approved.txt` се допълва с тях.
2. **Пет уточнения, които решават кога звъни.** Първите две са твоите отговори, следващите две следват от одобрени правила, а **петото е мое предложение** за случай, който правилата не решават:

| Какво | Пример |
|---|---|
| Поредица, в която лекарство след първото има почивка, не се записва. Почивката на първото остава: в тези дни повторение няма. | А, Б и В; Б е 21 дни прием и 7 почивка: отказ |
| Прием, който има отговор, чака или е отложен, се брои към „след 10 приема“ и когато после денят му е махнат. | от 1 януари, избрани са всичките седем дни; на 5 януари е взет, после остава само петък: последният е на 5 февруари |
| Когато има предстояща промяна и направиш нова, тя се сравнява с графика, който важи днес, а не с отпадащия. | днес 8:00 и 20:00, от 10 януари три часа; „7:00 и 20:00 от утре“ е смяна само на час |
| „Няма отговор“, записано при часовник напред, не пречи на приема, след като часовникът се върне. | връщаш часовника в 8:00: в 9:00 звъни |
| Курс с няколко фази или повтарящ се цикъл не се мести, когато пак избереш същите дни. При курс с една фаза остава одобреното: дните се броят от деня на смяната. В първото издание няма екран за няколко фази. | 3 таблетки за 5 дни, после 2, после 1; на седмия ден пак „5 дни“: продължава с 2 таблетки, както е започнал |

3. **Дефектите от част 1, оставени за тази част:**
   - сменена зона при рестарт, докато прием чака, и „Няма отговор“ без звънене при пътуване на изток: логиката ги решава тук, с приемни тестове, но **от телефона изчезват с част 3**, когато приложението мине на нея;
   - дневникът не различава изключен телефон от спряно напомняне: поправя се тук (стъпка 14).
4. **Нищо друго за решаване няма:** нови библиотеки, разходи и проби на телефона не трябват, а видимото в приложението не се променя.

Решенията, които взех без въпрос, са в „Решено без въпрос“ по-долу.

## Кой какво пише

| Ход | Агент | Стъпки | Папки | Не пипа |
|---|---|---|---|---|
| 1 | Типове | 1, 2 | `lib/src/model/`, общият вход, двата реда `import` в приложението | приемните тестове |
| 1 | Проби | 3 | `test/acceptance/schedule/`, `tool/zones/` | кода на пакета |
| 1 | Типове | 4, след стъпка 3 | `lib/src/model/` | приемните тестове |
| 2 | Време | 5 до 8 | `lib/src/time/`, `lib/src/rules/` | промените, приемните тестове |
| 2 | Промени | 9, 10 | `lib/src/changes/`, `lib/src/check/` | правилата, приемните тестове |
| 2 | Проби | 11, 12 | `test/schedule/support/`, `tool/` | кода на пакета |
| 3 | Довършване | 13 до 16 | каквото остане, `.github/`, `lib/reminders/` | приемните тестове |

- В ход 2 тримата работят едновременно. „Промени“ вика правилата само през общия им вход и докато го няма, ползва прост заместител в своите тестове.
- Общите типове не се менят в ход 2, без да мине през мен.
- Сгрешен приемен тест не се поправя от автора на кода: работата спира и решаваш ти.
- Работи се в клона `u2-schedule-logic`. Запис има преди първия ред код, след стъпка 3 и след всеки ход. Записът след стъпка 3 сменя одобрения списък и чака твоето „комитни“.

## Стъпки

Приемните тестове са преди кода, а малките тестове на всяка част са преди нейния код.

### Ход 1. Типове и приемни тестове

- [x] **Step 1. Подготовка.** Етикет `u2` в `dart_test.yaml`; `--unit u2` в `tool/check_coverage.dart`; `docs/schedule-cases.md` се брои за код в `tool/ci_gate.dart`; тестове за двете в `test/tool/tools_test.dart`. Уточненията към К6 от този план се нанасят в `contract-summary.md`. *NFR14.4, FR18.1*
- [x] **Step 2. Общи типове.** Първо `test/schedule/model_test.dart`, после `packages/schedule/lib/src/model/`: всички типове от „Типовете“, `ScheduleLimits` и `ScheduleDefectError` само като тип, още без проверки. Общият вход `createSchedule` е празен, колкото приемните тестове да се компилират; стъпка 13 го довършва. `name_change.dart` и `test_rings.dart` внасят пакета с `hide IdSource`. Анализът и всички тестове от част 1 трябва да минават. *FR18.1 до FR18.4, FR7.10; NFR8.6*
- [x] **Step 3. Приемните тестове П36 до П82** в `test/acceptance/schedule/`, с `PlanStore` в паметта. Преди тях `tool/zones/MakeZones.java` чете базата на зоните, която идва с Java на Android Studio, и прави файл с разликите за 12 зони, с очакваните моменти за П62 и с версията на базата. Тестовете се пускат и трябва да се провалят, защото код още няма; изходът се пази за `code-summary.md`. Тест, който минава още сега, се разглежда и се обяснява там. После се допълва `contracts/approved.txt`. *всички истории на частта; FR8.1 до FR8.4; NFR1.6, NFR14.6*
- [x] **Step 4. Проверките за дефект.** Чак след записания провал от стъпка 3: проверките от „Какво е дефект“ при създаване на типовете и нито една повече. П79 минава. *NFR7.10, NFR8.6*

### Ход 2. Кодът

- [ ] **Step 5. Време.** Първо `time_test.dart`, после `src/time/`: момент от дата и час по таблицата, липсващ и повтарящ се час, търсене с деление на две, край на таблицата, денят на „преди лягане“ след полунощ, часове за частите от деня. *US1.4, US3.13, US3.14; BR2.1 до BR2.7*
- [ ] **Step 6. Дни, интервали и край.** Първо `days_test.dart`, `every_hours_test.dart` и `course_test.dart`, после `src/rules/`: дни, през N дни, седмици и месеци, редуване на доза, през 1 до 72 часа, фази, цикъл, край по дата, дни и брой, постоянен ключ. Смята се направо от датата. *US2.2 до US2.4, US2.6; BR1.1, BR3.1 до BR3.4, BR3.6, BR4.1 до BR4.7, BR8.2, BR8.4*
- [ ] **Step 7. Версии, пауза и скриване.** Първо `versions_test.dart`, после прилагането на промените една след друга, местният час, отменените версии, паузата, „Спри“, скриването, един прием за ключ, `next` и причините в `notComputed`. *US2.7, US3.13; BR1.2 до BR1.4, BR3.5, BR3.7, BR5.8, BR6.3 до BR6.10*
- [ ] **Step 8. Поредица и „според последния прием“.** Първо `sequence_test.dart` и `since_last_test.dart`, после правилата и `FollowRule`. *US3.11, US3.12; BR5.1 до BR5.9, BR6.11*
- [ ] **Step 9. Промени.** Първо `changes_test.dart`, после `src/changes/`: всичките 12 действия, началото на версията, зает ден, кой час кой замества, местен час, една или повече предстоящи версии, поредица цяла. *US1.4, US2.7, US3.11 до US3.13; BR3.5, BR3.7, BR4.2, BR5.6, BR6.1 до BR6.13*
- [ ] **Step 10. Проверка и преглед.** Първо `check_test.dart`, после `src/check/`: липси, граници с `outOfRange`, невъзможен график, два приема в един час, поредица, следващите три приема. `change` минава през същата проверка. *US2.6; BR7.1 до BR7.5, BR8.1; NFR7.11*
- [ ] **Step 11. Случайни графици и правила за кода.** `random_test.dart` с 1000 редици, отделно обхождане ден по ден и броя на проверените от всеки вид; `package_rules_test.dart` с нарочно сбъркани примери. *NFR6.3, NFR7.9, NFR12.2, NFR14.5, NFR14.7*
- [ ] **Step 12. Измерване.** `tool/measure_schedule.dart` с обема от `tech-stack-decisions.md`, един план със 100 часа на ден, загряване и медиана от 10 измервания; провал над границите и под 12 000 приема. *BR8.5; NFR4.5 до NFR4.7*

### Ход 3. Събиране

- [ ] **Step 13. Общият вход.** `createSchedule` свързва частите. Всички приемни, малки и случайни тестове минават. *BR1.3; всички истории на частта*
- [ ] **Step 14. Дневникът и изключеният телефон.** Първо четирите теста в `test/reminders/reminders_test.dart`, които трябва да се провалят, после кодът в `lib/reminders/`. *BR8.3 на U1; NFR15*
  - „Недошло“ напомняне без нито една следа получава код `afterBoot`, когато телефонът е пуснат след часа на приема. Пускането е `pressedAt` минус `elapsedMs` от натискането `noAnswer` за същия прием; Ringer вече подава и двете, само че `RingPress` не чете второто. Без `elapsedMs` код няма.
  - Редът не се добавя, когато общият екран е звънял: има следа без ключ, с попълнен `actualAt` между часа на приема и границата му. `backupUsed` без `actualAt` не е звънене и не скрива нищо.
  - При преместен часовник кодът може да е неточен. Сменя се само дневникът за грешки.
  - Ако не стига без промяна в `contracts/`, работата по стъпката спира и питам.
- [ ] **Step 15. GitHub.** В `checks.yml`, работа „тестове на компютъра“: измерването като отделна стъпка без покритие, с числата в отчета; втори път `test/schedule` и `test/acceptance/schedule` при `TZ=Asia/Tokyo`, след проверка, че зоната е тази. Покритието на пакета вече се проверява там. *NFR14.4, NFR14.5, NFR4.5 до NFR4.7*
- [ ] **Step 16. Цялото наведнъж.** Форматиране, анализ, всички тестове на проекта, проверките в `tool/`, покритието и командите от `unit-test-instructions.md`. Каквото може да се пусне само в GitHub, се записва като непускано. *всички истории на частта*

## Уточнения към одобрените правила

`entities.md`, `rules.md`, `functional-spec.md` и дизайнът на качеството са заключени след прегледите си. Затова уточненията стоят тук и **при разлика важи този раздел**. К6 го сочи.

### Кога звъни

| Правило | Уточнение |
|---|---|
| BR4.3, край по брой | Брои се всеки прием по план от началото на броенето, и всеки ключ, който има отговор, чака или е отложен и чийто час по план е оттам нататък, и когато денят му вече не е в графика. Всеки ключ се брои веднъж. „Друг прием“ не се брои при график по часовник. При поредица се броят повторенията, в които лекарството участва |
| BR4.2, край в дни или брой | Избраният край със същата стойност мести края само при една фаза с прием, която не се повтаря. При повече фази и при цикъл не мести нищо: всички краища се смятат от `startDate`. Друга стойност сменя фазите и важи написаното в BR4.2 за `startDate` |
| BR4.2, „избран от човека“ | Първи ден се избира само при „през N дни, седмици и месеци“ и стои в `anchorDate`. Общото `PlanDraft.startDate` отпада: при другите видове избраният ден не се пазеше и смяна на часа можеше да звънне преди него |
| BR5.9, BR7.4 | Почивка има само при лекарството с позиция 1. При друго `check` и `change` връщат `restInSequence`, също при влизане в поредица и смяна в нея. Ако такъв запис все пак стигне до смятането, лекарството се прескача в почивката си, както при свършил курс; не е дефект |
| „Избрано“, BR3.5, BR4.2, BR6.3, BR6.4, BR6.13 | „Досегашно“ и „старо“ са от действащата версия: последната неотменена с минало начало. Ако няма такава заради върнат часовник, от най-ранната предстояща. Повторно записаната предстояща версия при „Пауза“, „Продължи“ и първи час пази местата си без сдвояване |
| BR1.2, `LastIntake.state` | Пакетът приема състоянието, каквото му се подаде. „Няма отговор“, което не важи по FR8.7, не стига до него: докато часът на приема е напред, редът не се подава; след часа се подава като `waiting`. Прави го онзи, който подава приемите (част 3), по същото правило като Ringer |
| BR2.7 | Важи и когато извън таблицата е само следващото настъпване, нужно за `nextIntakeAt` или `endsBefore`: приемът се дава, полето е празно, а планът влиза в `notComputed` със `zoneRangeMissing`. Приложението взима по-дълга таблица, преди да прави карта. Когато се стигне само границата от 10 години, полето е празно без причина |
| BR6.7 до BR6.9 | Казаното за предстоящата версия важи за всяка, когато са повече: по таблицата „Действия при повече предстоящи версии“ в `security-requirements.md`. `cancelsUpcomingFrom` е най-ранното начало |
| BR6.7, най-много една предстояща; `resumedFrom` след `stoppedFrom` | Важат за нова промяна. Не се проверяват при прочитане, защото преместен часовник ги нарушава |

### Данните

| Документ | Уточнение |
|---|---|
| `Activity` | Записва я приложението с `append` заедно с плана ѝ; `load` я връща в `PlanSet.activities`. `change` не я създава, а черновата носи само номера ѝ |
| `author` | Попълва го приложението в `PlanStore.append`. Не участва в смятането и не е в типовете на пакета. `recordedAt` е сегашният момент, подаден на `change` |
| `Phase.startDate` | Начална дата има цялото назначение. Всяка следваща фаза започва след предишната (BR4.6), затова отделна дата не се пази |
| `PhaseEnd.lastDate` | При край в брой дни се пази само когато фазата е една и не се повтаря, защото смяна може да го премести (BR4.2). Иначе се смята от `startDate` и дните |
| `leaveSequence` | Носи и `firstAt`, когато новият график е „според последния прием“. Без него е `noFirstTime` с поле `firstAt` (BR5.6) |
| `action`, `bodySites` | Черновата ги носи при всеки вид място, както `Slot`. При „през няколко часа“ важат за всички създадени места |
| `isRest` | Почивката е отделен вид фаза: край в дни или дата, без правило, места и доза |
| `TimeRule` при „през няколко часа“ | Два вида: часове, които се повтарят (1, 2, 3, 4, 6, 8, 12, 24, 48 и 72), и изминало време за останалите |
| `exactTimes` | Датите стоят в самото място, за да няма дата без място |
| `Dose.unit` | Мярката е вид (бройна, мл, капки, друга, своя) и текст |
| `doseByDay`, `weekdays` на място | Само при правило по часовник |
| `ScheduleProblem` | Кодове `outOfRange` с двете граници и `restInSequence`; поле `draft` |
| `notComputed` | Причина `searchLimit`: само от `next`, след 10 години търсене |
| `LastIntake` | `late` има само „няма отговор“, а `takenAt` само „взето“ |
| Границите | По „Числата“ и „Датите“ в `security-design.md`, до 100 места в ден. 0 и отрицателно дават `outOfRange` само когато са извън границата на полето: отместване 0 и −1440 и план с 0 фази са позволени. Нула места при часовник е `noTimes`. Редуването на доза е от 1 до 365 дози |
| Невъзможни съчетания в черновата | Фаза без край преди друга фаза: `noEnd`. „След предишното“ в план извън поредица: `sequenceTooShort`. Лекарство след първото, което не е „след предишното“: `noWait`. Почивка може да има само край в дни или дата, затова друго не може да се напише |

### Грешките

- `functional-spec.md`, „Грешки“: при грешка в нашия код всичко спира и по старата карта не се звъни. Развален файл не се поправя в първото издание. Как точно, е за част 3.
- Повторение през повече от година е `outOfRange`, а не `noIntakes`.
- `toString()` на типовете с данни дава само името им. `LocalDate`, `LocalTime` и ключът на приема остават с текста си, защото той е видът на ключа по К1; нито едно съобщение за грешка не ги съдържа.

## Решено без въпрос

- Всичко в „Данните“ и „Грешките“ по-горе: същият смисъл, но невъзможното не може да се напише.
- „Според действащата версия“, „няма отговор“ след върнат часовник и късата таблица: следват от FR6.6, FR8.7 и BR2.7.
- Броят се и чакащият, и отложеният прием. Иначе последният ден би се преместил в мига на отговора.
- Нов тип за ключа до стария `IntakeKey`, защото приложението от част 1 го ползва, докато част 3 го смени. Текстът на ключа е същият. По същата причина състоянието на приема в пакета се казва `LastIntakeState`, а два файла на приложението скриват `IdSource` на пакета.
- Отпада общият избран първи ден в черновата: екранът го иска само при „през N дни“.
- Невъзможните съчетания в черновата се отказват със съществуващи кодове, за да не станат дефект, който спира всичко.
- Програмата за зоните е на Java, защото базата на зоните вече е на лаптопа и така очакваното не идва от нашия код. Не влиза в приложението.
- От бележките за инструментите отпаднаха трите, които вече са направени в `main`.

## Типовете

Това е за агентите; не е нужно да го четеш. Всички са неизменяеми, с равенство по стойност. „?“ значи, че полето може да липсва. `sealed` значи точно един от изброените видове, всеки само със своите полета.

```dart
// Прости стойности
extension type Moment(int ms);                    // милисекунди от 1.1.1970 в UTC
extension type PlanId(String value);              // също PersonId, MedicineId, ActivityId,
                                                  // PlanVersionId, SlotId, SequenceId,
                                                  // PersonStopId, DayPartHoursId, ZoneId
enum Weekday { monday, tuesday, wednesday, thursday, friday, saturday, sunday }
enum DayPart { morning, noon, evening, bedtime }
class Fraction { int numerator, denominator }     // знаменател 1 до 1000 при въвеждане

// Доза
sealed Dose:
  AmountDose { Fraction amount, DoseMeasure measure }
  DoseAtIntake {}
class DoseMeasure { MeasureKind kind, String? text }    // piece, ml, drops, other, own
sealed SlotDose:
  SameDose { Dose? dose }
  DoseByDay { List<Dose> doses }

// Места
class SlotDetails { SlotAction? action, List<String> bodySites }    // apply, remove
class ClockSlot { SlotId id, SlotTime at, SlotDose dose, Set<Weekday>? weekdays, SlotDetails details }
sealed SlotTime: ExactTime { LocalTime time } | PartOfDay { DayPart part }
class TimedSlot { SlotId id, LocalTime time, Dose? dose, SlotDetails details }
class DoseSlot { SlotId id, Dose? dose, SlotDetails details }
class DatedSlot { TimedSlot slot, List<LocalDate> dates }

// Дни
sealed Days:
  EveryDay {}
  OnWeekdays { Set<Weekday> weekdays }
  EveryNDays { int every, LocalDate anchorDate }
  EveryNWeeks { int every, Set<Weekday> weekdays, LocalDate anchorDate }
  EveryNMonths { int every, LocalDate anchorDate }

// Правило за времето
sealed TimeRule:
  ClockRule { Days days, List<ClockSlot> slots }
  FixedHoursRule { FixedInterval interval, LocalTime firstTime, Moment countFrom, List<TimedSlot> slots }
  ElapsedHoursRule { int everyMinutes, LocalTime firstTime, Moment countFrom, int startOrdinal, DoseSlot slot }
  SinceLastRule { int everyMinutes, Moment? countFrom, DoseSlot slot }
  AfterPreviousRule { int waitMinutes, DoseSlot slot }
  EventRule { PlanEvent event, int offsetMinutes, LocalTime? windowStart, LocalTime? windowEnd, DoseSlot slot }
  AsNeededRule { DoseSlot slot }
  DatesRule { List<DatedSlot> slots }
enum FixedInterval { h1, h2, h3, h4, h6, h8, h12, h24, h48, h72 }
sealed PlanEvent: OtherIntake { PlanId plan } | WakeUp | MealEvent { Meal meal } | Bedtime | FirstUnlock

// Фази и край
sealed Phase:
  IntakePhase { PhaseEnd end, TimeRule rule }
  RestPhase { DayEnd end }
sealed PhaseEnd:
  NoEnd {} | CountEnd { int count, Moment? countFrom } | PackageEmptyEnd {}
  sealed DayEnd: DaysEnd { int days, LocalDate? lastDate } | DateEnd { LocalDate lastDate }
class Timetable { LocalDate startDate, List<Phase> phases, bool repeats }

// План и записи (PlanRecord); всеки носи и recordedAt
class PlanHead { PlanId id, PersonId person, PlanSubject subject }
sealed PlanSubject: MedicineSubject { MedicineId id } | ActivitySubject { ActivityId id }
class PlanVersion {
  PlanVersionId id, PlanId plan, int changeNumber, Moment effectiveFrom,
  List<PlanVersionId> cancels, ZoneId zone, PlanStatus status, MealNote mealNote,
  SequencePlace? sequence, Timetable? timetable, List<PlanConstraint> constraints
}                                                  // timetable празно: „Засега без график“
class SequencePlace { SequenceId id, int position }
sealed PlanConstraint: DistanceFromPlan { PlanId other, int minutes } | MaxPerDay { int count }
  | MinBetween { int minutes } | OnTimeWindow { int minutes }
class Activity { ActivityId id, PersonId person, ActivityKind kind, String name, String? instructions }
class PersonStop { PersonStopId id, PersonId person, Moment stoppedFrom, Moment? resumedFrom }
class DayPartHours { DayPartHoursId id, PersonId person, int changeNumber, Moment effectiveFrom, HoursSet hours }
class HoursSet { FourHours workday, FourHours restDay, Set<Weekday> restDays }

// Вход
class Plan { PlanHead head, List<PlanVersion> versions }
class PlanSet { List<Plan> plans, List<Activity> activities, List<DayPartHours> hours, List<PersonStop> stops }
class LastIntake { PlanId plan, DueKey? key, PlanVersionId? version, Moment? plannedAt,
  LastIntakeState state, Moment recordedAt, Moment? countFrom }
sealed LastIntakeState: Waiting | Snoozed | Taken { Moment takenAt } | Skipped | NoAnswer { bool late }
class LastIntakes { List<LastIntake> intakes }
class ZoneChanges { ZoneId zone, List<ZoneOffset> offsets, Moment coversFrom, Moment coversUntil }
class ZoneOffset { Moment from, int seconds }
sealed DueKey: DatedKey { PlanId plan, LocalDate date, SlotId slot } | NumberedKey { PlanId plan, int ordinal }
                                                  // текстът им е по К1; tryParse го чете

// Чернова: всяко число и всяко поле може да липсва или да е невъзможно
class PlanDraft { PlanId? plan, PersonId person, PlanSubject? subject, ZoneId zone,
  MealNote mealNote, List<DraftPhase> phases, bool repeats, List<PlanConstraint> constraints, Set<Chosen> chosen }
enum Chosen { kind, times, count, interval, end }
sealed DraftPhase: DraftIntakes { DraftEnd end, DraftRule rule } | DraftRest { DraftDayEnd end }
sealed DraftEnd: DraftNoEnd | DraftCount { int? count } | DraftPackageEmpty
  | sealed DraftDayEnd: DraftDays { int? days } | DraftDate { LocalDate? lastDate }
sealed DraftRule: DraftClock { DraftDaysOf days, List<DraftSlot> slots }
  | DraftEveryHours { int? everyMinutes, LocalTime? firstTime, DraftDose dose, SlotDetails details }
  | DraftSinceLast { int? everyMinutes, DraftDose dose, SlotDetails details }
  | DraftAfterPrevious { int? waitMinutes, DraftDose dose, SlotDetails details }
  | DraftEvent { PlanEvent? event, int? offsetMinutes, LocalTime? windowStart, LocalTime? windowEnd,
      DraftDose dose, SlotDetails details }
  | DraftAsNeeded { DraftDose dose, SlotDetails details } | DraftDates { List<DraftSlot> slots с дати }
                                                  // DraftDaysOf и DraftSlot повтарят Days и ClockSlot с празни полета, без slotId
                                                  // DraftDose е празна, „при приема“ или числител, знаменател и мярка

// Промени: всяка носи phoneZone
sealed PlanChange:
  CreatePlans { List<PlanDraft> drafts, Moment? firstAt }
  EditPlan { PlanId plan, PlanDraft draft, StartFrom from, Moment? firstAt }
  EditSequence { PlanId plan, List<PlanDraft> drafts, StartFrom from }
  LeaveSequence { PlanId plan, PlanDraft? draft, StartFrom from, Moment? firstAt }
  PausePlan { PlanId plan } | ResumePlan { PlanId plan, Moment? firstAt } | StopPlan { PlanId plan }
  SetFirstTime { PlanId plan, Moment firstAt }
  NewPerson { PersonId person } | ChangeHours { PersonId person, HoursSet hours }
  HidePerson { PersonId person } | ShowPerson { PersonId person }
sealed StartFrom: FromToday | FromTomorrow | FromDate { LocalDate date }

// Отговори
class ChangeOutcome { List<PlanRecord> records, List<ScheduleProblem> problems, Moment? effectiveFrom,
  Moment? suggestedFirstAt, List<PlanId> affectedPlans, bool movedToNextDay,
  Moment? cancelsUpcomingFrom, bool sequenceFinishesOld }
class ScheduleProblem { ProblemCode code, String field, int? draft, AllowedRange? range,
  List<PlanId> plans, List<SlotId> slots, List<int> draftSlots }
sealed AllowedRange: NumberRange { int min, int max, bool isAboveMin } | DateRange { LocalDate min, LocalDate max }
class IntakeForecast { List<DueIntake> intakes, List<DueIntake> expired, List<NotComputed> notComputed }
class NotComputed { PlanId plan, NotComputedReason reason }
class DueIntake { DueKey key, PlanVersionId version, SlotId? slot, Moment plannedAt, LocalDate? planDate,
  LocalTime? setTime, ZoneId zone, Dose? dose, Moment? nextIntakeAt, DueKey? startedBy, FollowRule? followRule }
sealed FollowRule:
  SequenceFollow { DueKey startsAfter, List<FollowStep> steps, Moment? endsBefore }
  IntervalFollow { DueKey startsAfter, PlanVersionId version, int everyMinutes,
    ({Moment baseFrom, Moment notBefore})? newBase, ({Moment from, PlanVersionId version})? later,
    Moment? endsAt, int? remaining }
class FollowStep { DueKey key, SlotId slot, PlanId plan, PlanVersionId version, Dose? dose,
  int afterTakenMinutes, int afterMissedMinutes, Moment? nextIntakeAt }

// Общият вход; методите на Schedule, PlanStore, ZoneSource и IdSource са точно по К6
Schedule createSchedule({required ZoneSource zones, required IdSource ids});
```

`notComputed` има причините `needsFirstTime`, `eventRule`, `packageEmpty`, `unknownZone`, `zoneRangeMissing` и `searchLimit`. Кодовете на проблемите са от `entities.md`, заедно с `outOfRange` и `restInSequence`.

## Assumptions

- `ScheduleProblem.draft` (Step 2, Step 10): номерът на черновата, в която е проблемът, от 0. При поредица екранът дава няколко лекарства наведнъж и без него не знае кое поле да посочи.

## Какво остава извън тази част

- Базата, екраните и звъненето: приложението продължава с простия график от част 1, докато част 3 го смени.
- Бързината на самия телефон: мери се в част 3.
- Как Ringer спира при дефект: отворен въпрос към К1 и К7, част 3.

## Истории и стъпки

| История | Стъпки | Приемни тестове |
|---|---|---|
| US1.4 | 5, 7, 9 | П48, П51, П52 |
| US2.2 | 5, 6 | П53, П60 |
| US2.3 | 6, 7, 9 | П41, П54 до П56 |
| US2.4 | 6 | П57 до П59, П71, П72, П80 |
| US2.6 | 6, 10 | П37, П59, П60, П64, П73 до П77 |
| US2.7 | 7, 9 | П38 до П43, П61, П67, П69 |
| US3.11 | 8, 9 | П44, П45, П65, П66, П81, П82 |
| US3.12 | 8, 9 | П46, П81 |
| US3.13 | 5, 7, 9 | П47, П62, П63 |
| US3.14 | 5, 7 | П62, П68, П70 |
| 26-те случая (FR18.1 до FR18.4) | 2, 13 | П36, П75 |
| грешки и странни данни (NFR7.10, NFR7.11, NFR8.6) | 2, 4, 7, 10, 11 | П49, П50, П76, П78, П79 |

## Testing Contract

```json
{
  "version": 1,
  "methodology": "custom",
  "source": "team",
  "ordering": "Приемните тестове са по ATDD и винаги се пишат от изискванията и се одобряват преди кода; малките тестове за логиката на графика също се пишат преди кода ѝ, а малките тестове за останалото се пишат заедно с кода.",
  "scope": "mvp",
  "test_strategy": "standard",
  "project_type": "greenfield",
  "applicable_notes": [
    {
      "layer": "org",
      "text": "We treat tests as a first-class deliverable in every Bolt. The specific\nmethodology (TDD, BDD, ATDD, or classic test-after) is affirmed at\npractices-discovery and recorded in `team.md` under this heading with explicit\n`Methodology` and `Ordering` fields; Code Generation resolves those fields\nindependently from coverage, tooling, and scope notes.\n\nWhen no posture has been affirmed, our default per scope is:\n- **Methodology**: test-after\n- **Ordering**: implement each applicable testable layer, then write and run\n  that layer's tests.\n- `mvp`, `enterprise`, `feature`, `infra` add an 80% line-coverage\n  floor and CI execution before merge.\n- `bugfix`, `security-patch` add a targeted regression for the specific\n  bug/vulnerability and require the existing suite to remain green.\n- `express` uses the Minimal strategy: requirement-driven unit tests (one per\n  requirement, with a happy-path floor per component); existing tests remain\n  green.\n- `poc`, `refactor`, `workshop`, `classic` add no extra new-test floor and require the\n  existing suite to remain green.\n\nThe active `Test Strategy` still applies in every scope and determines test\nvolume/types. Scope floors are additive; they never reduce or replace the\nselected strategy.\n\nBuild and Test verifies defined coverage floors and affirmed quality targets;\nthey may not be weakened to make a step pass.\n\nAffirm a stricter posture in `team.md` if the team commits to one."
    },
    {
      "layer": "team",
      "text": "- **Methodology**: custom\n- **Methodology evidence**: приемните тестове са по ATDD, а малките тестове имат различен ред според частта от кода; така избра архитектът, защото грешка в графика е най-опасна.\n- **Ordering**: Приемните тестове са по ATDD и винаги се пишат от изискванията и се одобряват преди кода; малките тестове за логиката на графика също се пишат преди кода ѝ, а малките тестове за останалото се пишат заедно с кода.\n- Който пише кода, не променя одобрен приемен тест.\n- Към всяко изискване пише как се проверява.\n- Тестовете изпълняват поне 80% от редовете общо и поне 95% от редовете на логиката на графика. Автоматично създаденият код не се брои. Под границата промяната не влиза.\n- Логиката на графика се изпитва при всяка промяна с всеки случай от `docs/schedule-cases.md`, с лятно време, часови пояси и рестарт.\n- Основните пътища на екраните се изпитват при всяка промяна, а цялото приложение в емулатор при всяко качване.\n- Звукът, тихият режим, заключеният екран и работата без зарядно се пробват на истински телефон преди издание."
    },
    {
      "layer": "project",
      "text": "- Acceptance tests are written before the code, from the requirements.\n- The agent that writes the code never changes an approved acceptance test.\n- Every requirement states how it is verified.\n\n- ALWAYS пробвай на истински телефон преди издание и напомнянето след рестарт, без приложението да е отваряно, заедно със звука, тихия режим, заключения екран и работата без зарядно. (learned 2026-12-27)\n\n- ALWAYS предлагай симулация (на истинския телефон или в емулатор) вместо проба, която иска дни чакане, и казвай какво симулацията не може да покаже. (learned 2026-12-27)"
    }
  ],
  "obligations": {
    "strategy": "standard",
    "strategy_volume": [
      "Five to eight tests per component.",
      "Unit tests plus integration tests for key boundaries.",
      "Add E2E, performance, or security tests when requirements demand them."
    ],
    "scope_floor": [
      "Meet an 80% line-coverage floor.",
      "Run the selected tests in CI before merge."
    ],
    "combination_rule": "Apply every selected-strategy obligation and every scope-floor obligation; neither replaces the other, and a targeted scope regression may add the narrowest necessary test type beyond the strategy default."
  },
  "plan_profile": {
    "methodology": "custom",
    "runner_step": "Bootstrap the minimal test runner/configuration and record the exact unit-scoped command.",
    "runner_ready_before_first_test": true,
    "testable_layers": [
      "Data model / database behavior",
      "Repository / data access",
      "Business logic",
      "API / endpoint",
      "Frontend behavior"
    ],
    "steps": [
      "Project structure and production configuration skeleton.",
      "Bootstrap the minimal test runner/configuration and record the exact unit-scoped command.",
      "Custom ordering - Приемните тестове са по ATDD и винаги се пишат от изискванията и се одобряват преди кода; малките тестове за логиката на графика също се пишат преди кода ѝ, а малките тестове за останалото се пишат заедно с кода.",
      "Implementation and tests - preserve that exact ordering; do not convert it to layer-local TDD.",
      "Environment/build configuration.",
      "Documentation and traceability."
    ]
  },
  "input_sha256": "sha256:96fa01003f64f28bbbf8668f0671111e4d80ed1f884ba337bf0d308381d0eb33",
  "contract_sha256": "sha256:f0554c0d3038c4303f3fcf7e50c0742cddf46d91508a8a65cfc0d7830a205e54"
}
```
