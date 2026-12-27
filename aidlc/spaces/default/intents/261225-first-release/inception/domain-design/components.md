# Части на приложението

Стъпва върху `requirements.md`, `stories.md`, `team-practices.md`, екраните в `refined-mockups/` и отговорите в `domain-design-questions.md`. Решенията с отхвърлените варианти са в `decisions.md`, а обща рисунка има в `architecture-overview.png`.

Частите са код, който пишем. Базата, звукът и файловете на телефона са външни зависимости. Типовете, ограниченията и допустимите стойности идват във Functional Design.

## Идеята накратко

1. **Правилата и историята са в базата.** Те са единствената истина.
2. **Dart смята карта на напомнянията** за 30 дни напред и винаги я прави цялата наново.
3. **Kotlin звъни по картата.** Не знае правилата на графика и не чака Dart.
4. **Всяко натискане първо се записва в един списък**, после спира звукът, после Dart го пренася в базата и прави нова карта.

| Дума | Значение |
|---|---|
| Карта | готовите напомняния, които Dart дава на Kotlin |
| Натискане | „Взех“, „Пропускам“, „Отложи“, „Спри звука“, „Отмени“, „Добави прием“ с „да“ или настъпила граница, с пореден номер |
| Ключ на приема | планът, датата по плана и мястото в него; при интервал планът и поредният номер |

## Каталог

```yaml
components:
  - name: Schedule
    summary: Смята кога е всеки прием по плана; пази плана и версиите му.
    behaviour: >
      Чист Dart в отделен пакет, без Flutter, база и часовник. Текущият момент, таблицата със смените
      на часа и последните приеми идват отвън. Таблицата идва през интерфейс, който при пускането се
      свързва с Ringer, затова частите, които викат Schedule, не я подават сами. Поема всичките 26 случая от docs/schedule-cases.md.
      Дава ключа на всеки прием, преди той да е запис; ключът не се променя, когато се смени само часът
      или дозата, и не се повтаря (FR8.8). Всяка промяна е нова версия от даден момент, старата не се
      пипа (FR18.3). „Пауза“, „Продължи“, „Спри“, промяна на поредицата и излизане или изтриване на
      едно лекарство от нея са нови версии на плановете на всички лекарства, в една транзакция. Скриването на човек спира всичките му планове от даден момент, без да пипа паузите,
      направени на ръка. Не избира доза и не предлага график (C-15).
    responsibilities:
      - проверка дали графикът е пълен и възможен
      - приеми за период, следващият прием на всеки план и следващите три за изречението „Ще напомня“
      - правилото за следващия в интервал и в поредица
      - поредицата като едно цяло: кои лекарства са в нея, спиране, пускане, промяна и подреждане на останалите, когато едно излезе или се изтрие
      - лятно време и часови зони (FR8.1 до FR8.6), смяна на графика от избран ден
      - часове за частите от деня за всеки човек, за делник и почивен ден
    depends_on: []
    dependents:
      - component: Intakes
        interaction: иска приемите за период и следващия след отговор
      - component: Stock
        interaction: пита за колко дни стига остатъкът
      - component: Medicines
        interaction: записва нова версия на плана, пауза и спиране
      - component: People
        interaction: създава началните часове; спира и пуска плановете при скриване и връщане
      - component: Reminders
        interaction: иска приемите за картата; научава, че планът или часовете са сменени
      - component: Report
        interaction: чете графика и промените в дозата за периода
      - component: AppUi
        interaction: показва изречението, следващите приеми и разликата с часа тук; записва часове
    external_dependencies:
      - name: SQLite през drift
        kind: database
        purpose: пази плановете; достъпът е зад интерфейс, който приложението изпълнява извън пакета
    entities:
      - name: Plan
        identifier: planId
        attributes: [personId, subjectKind, medicineId, activityId, createdAt, author]
        references:
          - entity: Person
            owned_by: People
            relationship: всеки план е за един човек
          - entity: Medicine
            owned_by: Medicines
            relationship: план за лекарство сочи едно лекарство; план за друго сочи Activity
      - name: Activity
        identifier: activityId
        attributes: [personId, kind, name, instructions, recordedAt, author]
        references:
          - entity: Person
            owned_by: People
            relationship: упражнение, терапия или измерване на един човек; в първото издание е само структура, без екран
      - name: PlanVersion
        identifier: planVersionId
        attributes: [planId, effectiveFrom, zone, status, mealNote, sequenceId, sequencePosition, phases, constraints, recordedAt, author]
      - name: PersonStop
        identifier: personStopId
        attributes: [personId, stoppedFrom, resumedFrom, recordedAt, author]
        references:
          - entity: Person
            owned_by: People
            relationship: всяко скриване и връщане е на един човек
      - name: DayPartHours
        identifier: dayPartHoursId
        attributes: [personId, effectiveFrom, workdayHours, restDayHours, restDays, recordedAt, author]
        references:
          - entity: Person
            owned_by: People
            relationship: всеки набор часове е на един човек

  - name: Intakes
    summary: Планираните приеми, на които им е дошъл часът, отговорите и историята.
    behaviour: >
      Планираният прием става запис с готовия си ключ, когато му дойде часът или когато се отбележи
      по-рано; бъдещите се искат от Schedule. Всеки отговор, отмяна, поправка и вписан прием е нов ред,
      действа последният (FR11.2). За всеки планиран прием има точно едно действащо състояние (FR11.5).
      Натискане, подадено втори път, не прави втори ред (FR2.9). Отложеното и чакащото се пазят тук, за
      да ги виждат „Днес“, „Добави прием“ и смяната на графика, но не са отговор. Моментът се пази в UTC
      заедно със зоната (FR8.1). „Последно взето“ е по действителния час.
    responsibilities:
      - график за деня със състоянията „Сега“, „Отложено“ и „След … часа“; история; последно взето
      - отговор, отмяна, поправка, „Добави прием“ с въпроса за близък планиран прием
      - „няма отговор“ след границата и за времето, в което телефонът е бил изключен
      - период без данни след възстановяване
    depends_on:
      - component: Schedule
        interaction: приемите за период, следващият в интервал или поредица
        style: sync
      - component: Ringer
        interaction: текущата часова зона, която се записва с приема
        style: sync
    dependents:
      - component: Stock
        interaction: слуша новите редове, за да смени остатъка
      - component: Medicines
        interaction: пита има ли записан прием и чакащ или отложен прием днес
      - component: People
        interaction: пита има ли записан прием
      - component: Reminders
        interaction: пита кое чака, кое е отложено и кое предстои; предава натисканията; слуша новите редове
      - component: Report
        interaction: чете приемите за периода
      - component: Backup
        interaction: отбелязва периода без данни
      - component: AppUi
        interaction: показва „Днес“ и „История“; записва поправки и „Друг прием“
    external_dependencies:
      - name: SQLite през drift
        kind: database
        purpose: пази приемите и редовете към тях
    entities:
      - name: PlannedIntake
        identifier: intakeKey
        attributes: [planVersionId, personId, planDate, slotId, ordinal, plannedAt, zone, dose, unit, recordedAt, author]
        references:
          - entity: PlanVersion
            owned_by: Schedule
            relationship: всеки планиран прием пази версията на плана, по която е създаден; оттам се знае лекарството или дейността
          - entity: Person
            owned_by: People
            relationship: всеки планиран прием е за един човек
      - name: IntakeEntry
        identifier: intakeEntryId
        attributes: [intakeKey, personId, medicineId, activityId, previousEntryId, kind, state, takenAt, zone, dose, unit, bodySite, pressNumber, recordedAt, author]
        references:
          - entity: Medicine
            owned_by: Medicines
            relationship: ред за лекарство сочи лекарството, и когато е вписан без план
          - entity: Activity
            owned_by: Schedule
            relationship: ред за упражнение или измерване сочи дейността
          - entity: Person
            owned_by: People
            relationship: всеки ред е за един човек
      - name: IntakeWait
        identifier: intakeKey
        attributes: [firstRingAt, limitAt, snoozedUntil]
      - name: NoDataPeriod
        identifier: noDataPeriodId
        attributes: [from, to, recordedAt, author]

  - name: Reminders
    summary: Решава какво звъни, докога, кога пак и какво пише; прави картата.
    behaviour: >
      Прави картата цялата наново от базата при всяка промяна в план, човек, лекарство, приеми, часове,
      зона или настройка и всеки път, когато Ringer събуди Dart. Картата е за 30 дни напред, а за план
      без прием в тях съдържа следващия му прием. Събира приемите в един час в едно напомняне по хора
      (FR1.7). За зависимите приеми дава час само на най-близкия, а за останалите правило. Чакащите и
      отложените приеми са в картата до границата си, и след „Пауза“, „Спри“ или скриване (FR6.7);
      тогава картата няма правило за следващия и отговорът не пуска нищо от спряната поредица.
      Дозата и мярката на чакащ и отложен прием идват от PlannedIntake, а не от Medicines, и картата има
      отделен текст за тях, когато се различават от сегашните.
      Пренася натисканията в базата по реда на номерата им; номерът на последното се записва в същата
      транзакция. Отговорите от „Днес“ минават по същия път. Никъде не съветва след пропуснат прием
      (C-15).
    responsibilities:
      - групиране, опити, граница, най-късен час за отлагане, текстове и цветове
      - нова карта и нейният номер
      - обработка на натисканията точно веднъж
      - при всяко събуждане сравнява очакваните звънения със следите от Ringer и пише в дневника закъснелите и онези, които не са дошли
      - тихите известия (изтекли приеми, звук, който няма да се чуе)
      - скриване на имената на заключен телефон и пробното напомняне, което не влиза в историята
    depends_on:
      - component: Intakes
        interaction: кое чака, кое е отложено и кое предстои; записва отговор, отлагане и „няма отговор“; слуша новите редове
        style: event
      - component: Schedule
        interaction: приемите за картата; научава за нов план, часове или зона
        style: event
      - component: Medicines
        interaction: име, сила, форма и снимка; научава, когато се сменят
        style: event
      - component: People
        interaction: име, цвят и „мен“; научава, когато се сменят или човек се скрие
        style: event
      - component: Ringer
        interaction: дава картата и известията; добавя натискане от „Днес“; слуша кога Ringer събужда Dart и взима натисканията
        style: event
      - component: Diagnostics
        interaction: предава следите от звъненето, без данни за лекарството
        style: sync
    dependents:
      - component: Backup
        interaction: обработва натисканията; след възстановяване дава новия номер на базата с първата ѝ карта
      - component: AppUi
        interaction: отговори от „Днес“, начин на напомняне, скриване на имената, пробно напомняне
    external_dependencies:
      - name: SQLite през drift
        kind: database
        purpose: пази настройките на напомнянето и докъде са обработени натисканията
    entities:
      - name: RingPreference
        identifier: medicineId
        attributes: [mode, durationMinutes, recordedAt, author]
        references:
          - entity: Medicine
            owned_by: Medicines
            relationship: всяко лекарство има един начин на напомняне
      - name: LockScreenPreference
        identifier: preferenceId
        attributes: [hideNames, recordedAt, author]
      - name: MapProgress
        identifier: dataSetId
        attributes: [lastMapVersion, lastPressNumber]

  - name: Ringer
    summary: Звъни по картата, показва напомнянето и пази натиснатото; Kotlin, само за Android.
    behaviour: >
      Не знае правилата на графика и не отваря базата. При всяко събуждане първо насрочва резервно
      напомняне след 10 минути и чак после чете картата, звъни и насрочва следващото. Звукът не чака
      Dart. Натиснатото първо се записва трайно, после звукът спира (NFR5); ако не може да се запише,
      звукът спира, екранът го казва и следващият опит остава. Какво звъни се определя винаги еднакво:
      последната приета карта и натисканията след нейния номер. Карта с по-стар номер или от друга база
      се отказва. Нова база се приема само когато Reminders съобщи номера ѝ заедно с първата ѝ карта;
      тогава старата карта и старите натискания се махат наведнъж. За зависим прием смята само „момент плюс минути“ от правилото в картата. Екранът на
      напомнянето показва само каквото е в картата, завърта се и не води към други данни на заключен
      телефон (FR3.2, NFR10). Когато картата или текстовете ги няма, показва общия екран и пак звъни.
      Частта дава и състоянието на телефона: само го чете и отваря настройките му.
    responsibilities:
      - точен час, звук за будилник, вибрация, известия, тихи известия
      - екраните 5 до 8, избор на време за отлагане, „Отмени“
      - траен списък на натисканията и на опитите
      - напомняне след рестарт, обновяване и смяна на часа, и преди първото отключване
      - събуждане на Dart след звънене, натискане, граница, отключване след рестарт и смяна на часа или зоната
      - проверка на звука един час преди прием
      - разрешения, батерия, настройка на производителя, сила на звука, часова зона и смени на часа
    depends_on: []
    dependents:
      - component: Reminders
        interaction: дава картата, известията и натисканията от „Днес“; слуша събуждането
      - component: Intakes
        interaction: текущата часова зона
      - component: AppUi
        interaction: какво е готово и какво пречи; отваряне на настройките; кое известие е докоснато
    external_dependencies:
      - name: Android AlarmManager
        kind: other
        purpose: точен час и събуждане на телефона
      - name: Android foreground service, звук и известия
        kind: other
        purpose: звънене при заключен екран и тих режим; същата услуга държи процеса, докато Dart довърши
      - name: Файлове извън и във защитата преди първото отключване
        kind: other
        purpose: часове, ключове и натискания отвън; имена и текстове вътре
      - name: Настройки и правила за часовите зони на Android
        kind: other
        purpose: състояние на телефона
    entities:
      - name: RingMap
        identifier: mapVersion
        attributes: [dataSetId, lastPressNumber, createdAt, rings, ringModes, followRules, soundChecks, hideNames]
        references:
          - entity: PlannedIntake
            owned_by: Intakes
            relationship: всеки ред носи ключа на приема, и преди приемът да е запис
      - name: RingTexts
        identifier: mapVersion
        attributes: [people, colors, medicines, doses, waitingDoses, notes]
      - name: RingPress
        identifier: pressNumber
        attributes: [dataSetId, intakeKeys, mapVersion, planVersionId, plannedAt, action, pressedAt, takenAt, elapsedSinceBoot, snoozedUntil, undoesPressNumber]
        references:
          - entity: PlannedIntake
            owned_by: Intakes
            relationship: едно натискане важи за един или няколко приема на един човек
      - name: RingTrace
        identifier: ringTraceId
        attributes: [intakeKey, attempt, plannedAt, actualAt, silencedUntil, technicalCode]

  - name: Medicines
    summary: Лекарствата на всеки човек.
    behaviour: >
      Задължително е само името. „Сила на лекарството“ (`packageText`) е текст и с нея не се смята
      (FR6.2). Новата мярка иска нова доза и наличност преди записа (FR6.5). Лекарство с поне един
      записан прием само се спира; без нито един се изтрива след потвърждение (FR6.8). Две еднакви имена
      се различават по силата (FR6.11). „Пауза“, „Продължи“ и „Спри“ за лекарство от поредица важат за
      цялата поредица. Изтриването на такова лекарство първо го изважда от нея, в същата транзакция. Записът на лекарство заедно с график и наличност е едно
      действие: или всичко, или нищо.
    responsibilities:
      - име, форма, мярка, снимка, двата срока
      - добавяне, смяна, пауза, спиране, изтриване
      - файловете на снимките, включително махане на снимка, която вече не е на никое лекарство
    depends_on:
      - component: Schedule
        interaction: нова версия на плана, пауза, продължаване и спиране; изваждане от поредица преди изтриване
        style: sync
      - component: Intakes
        interaction: има ли записан прием; има ли днес затворен, чакащ или отложен
        style: sync
      - component: Stock
        interaction: начална наличност и нова при сменена мярка
        style: sync
    dependents:
      - component: People
        interaction: маха снимките при „Изтрий завинаги“
      - component: Reminders
        interaction: чете име, сила, форма и снимка; научава, когато се сменят
      - component: Report
        interaction: чете имената и формите
      - component: AppUi
        interaction: списък, преглед и промяна
    external_dependencies:
      - name: SQLite през drift
        kind: database
        purpose: пази лекарствата
      - name: Камера и галерия на телефона
        kind: other
        purpose: снимка на опаковката; файлът остава в приложението
    entities:
      - name: Medicine
        identifier: medicineId
        attributes: [personId, name, packageText, form, customForm, unit, photoFile, expiryDate, openedOn, daysAfterOpening, recordedAt, author]
        references:
          - entity: Person
            owned_by: People
            relationship: всяко лекарство е на един човек

  - name: People
    summary: Хората, за които се следят лекарства.
    behaviour: >
      Най-много един човек е самият потребител (FR5.7). Имената не се повтарят. Човек обичайно се скрива.
      Само скрит човек може да се изтрие завинаги, след предупреждение: в една транзакция изчезва всичко
      негово. Човек без прием, състояние и дневник се изтрива след потвърждение (FR5.3). Цветът е един
      от шест и не се налага да е различен.
    responsibilities:
      - добавяне, смяна, скриване, връщане, изтриване, „Изтрий завинаги“
      - кой е потребителят и кой е гледан последно
      - име и дата на раждане за отчета, питани преди първия отчет
    depends_on:
      - component: Intakes
        interaction: има ли записан прием
        style: sync
      - component: Health
        interaction: има ли състояние или дневник
        style: sync
      - component: Medicines
        interaction: маха снимките при „Изтрий завинаги“
        style: sync
      - component: Schedule
        interaction: начални часове; спиране и пускане на плановете при скриване и връщане
        style: sync
    dependents:
      - component: Reminders
        interaction: чете име, цвят и „мен“; научава за промяна, скриване и изтриване
      - component: Report
        interaction: чете името и датата на раждане
      - component: AppUi
        interaction: избор и управление на хора
    external_dependencies:
      - name: SQLite през drift
        kind: database
        purpose: пази хората
    entities:
      - name: Person
        identifier: personId
        attributes: [name, isSelf, color, hidden, reportFullName, birthDate, reportAsked, lastViewedAt, recordedAt, author]

  - name: Stock
    summary: Колко остава и какво да се купи.
    behaviour: >
      Остатъкът идва от движения, които само се добавят. Всяко „взето“ вади веднъж, а отмяната връща
      точно изваденото (FR12.1). Движението се записва в една транзакция с реда за приема. Неизвестно е
      различно от нула. Всяко движение помни мярката си и началото на остатъка, към който е.
      Събират се само движенията към последното начало. Нова мярка или нов начин на броене е ново начало
      с неизвестен брой, докато не се въведе, и изчиства прага. Отмяна и поправка отиват към началото на
      първоначалния прием, затова стар прием не пипа новия остатък.
      Предупреждава без звук и без съвет.
    responsibilities:
      - остатък, предупреждение, праг, ново начало при нова мярка или нов начин на броене
      - общ списък за аптеката
    depends_on:
      - component: Intakes
        interaction: слуша новите редове в същата транзакция
        style: event
      - component: Schedule
        interaction: за колко дни стига остатъкът
        style: sync
    dependents:
      - component: Medicines
        interaction: задава начална и нова наличност
      - component: AppUi
        interaction: остатък, предупреждения и списък
    external_dependencies:
      - name: SQLite през drift
        kind: database
        purpose: пази движенията и списъка
    entities:
      - name: StockMovement
        identifier: stockMovementId
        attributes: [medicineId, kind, amount, unit, startMovementId, intakeEntryId, occurredAt, recordedAt, author]
        references:
          - entity: Medicine
            owned_by: Medicines
            relationship: всяко движение е за едно лекарство
          - entity: IntakeEntry
            owned_by: Intakes
            relationship: движение от прием сочи реда, който го е предизвикал
      - name: StockSetting
        identifier: medicineId
        attributes: [countingMode, warnDays, warnAmount, recordedAt, author]
        references:
          - entity: Medicine
            owned_by: Medicines
            relationship: всяко лекарство има една настройка
      - name: ShoppingItem
        identifier: shoppingItemId
        attributes: [medicineId, text, origin, dismissedAt, boughtAt, recordedAt, author]
        references:
          - entity: Medicine
            owned_by: Medicines
            relationship: ред за лекарство от приложението сочи лекарството

  - name: Health
    summary: Състояния и дневник.
    behaviour: >
      Състоянието може да започне без лекарства. Поправката в дневника е нов ред, старият остава
      (FR14.5). Стойностите не се оценяват.
    responsibilities:
      - състояния, начало, край, връзка с лекарства
      - симптоми, измервания, как се чувства човекът
    depends_on: []
    dependents:
      - component: People
        interaction: пита има ли състояние или дневник
      - component: Report
        interaction: чете състоянието, лекарствата му и дневника за периода
      - component: AppUi
        interaction: състояния и дневник
    external_dependencies:
      - name: SQLite през drift
        kind: database
        purpose: пази състоянията и дневника
    entities:
      - name: Condition
        identifier: conditionId
        attributes: [personId, name, kind, startedOn, endedOn, recordedAt, author]
        references:
          - entity: Person
            owned_by: People
            relationship: всяко състояние е на един човек
      - name: ConditionLink
        identifier: conditionLinkId
        attributes: [conditionId, medicineId, activityId, linkedAt, unlinkedAt, author]
        references:
          - entity: Medicine
            owned_by: Medicines
            relationship: лекарство може да е свързано с няколко състояния
          - entity: Activity
            owned_by: Schedule
            relationship: същото за упражнение или измерване; в първото издание е само структура
      - name: DiaryEntry
        identifier: diaryEntryId
        attributes: [conditionId, previousEntryId, kind, symptom, strength, value, unit, feeling, note, occurredAt, zone, recordedAt, author]

  - name: Report
    summary: Отчет за лекаря за едно състояние и период.
    behaviour: >
      Само чете. Показва факти, без оценка и съвет, и без данни за други хора (FR15.6). Периодът без
      данни се казва изрично. Дългият отчет минава на следващи страници.
    responsibilities:
      - събиране и подреждане на данните, преглед, печат и PDF
    depends_on:
      - component: Health
        interaction: състоянието, свързаните лекарства и дневникът
        style: sync
      - component: Intakes
        interaction: приемите за периода с поправките и периода без данни
        style: sync
      - component: Schedule
        interaction: графикът и промените в дозата
        style: sync
      - component: Medicines
        interaction: име, сила и форма
        style: sync
      - component: People
        interaction: име и възраст
        style: sync
    dependents:
      - component: AppUi
        interaction: преглед, печат, запазване
    external_dependencies:
      - name: Създаване на PDF
        kind: other
        purpose: лист A4; библиотеката чака одобрение
      - name: Печат на Android
        kind: other
        purpose: отпечатване
    entities: []

  - name: Backup
    summary: Архив с парола и възстановяване.
    behaviour: >
      Преди архив и преди възстановяване натисканията се пренасят в базата. Архивът е копие на цялата
      база и снимките, шифровано с утвърдена библиотека. Възстановяването подготвя всичко настрани,
      спира само звука, ако нещо звъни, затваря базата и сменя данните накрая с една стъпка: успява
      изцяло или нищо не се променя (FR16.6). Старата карта остава насрочена, докато Ringer не приеме
      първата карта на възстановената база, която е с нов номер. Затова прекъсване не води до тишина. Проверява версията на структурата: по-стара се обновява, по-нова се отказва.
    responsibilities:
      - създаване, преглед на съдържанието, възстановяване
      - период без данни след архива и нова карта
    depends_on:
      - component: Reminders
        interaction: обработва натисканията и после дава новия номер на базата с първата ѝ карта
        style: sync
      - component: Intakes
        interaction: отбелязва периода без данни
        style: sync
      - component: Diagnostics
        interaction: техническа причина при неуспех
        style: sync
    dependents:
      - component: AppUi
        interaction: архив и възстановяване
    external_dependencies:
      - name: Библиотека за шифроване
        kind: other
        purpose: ключ от парола и шифроване; избира се в NFR Requirements
      - name: Избор на файл в Android
        kind: other
        purpose: място на архива, избрано от човека
    entities:
      - name: BackupManifest
        identifier: backupId
        attributes: [createdAt, appVersion, schemaVersion, summaryCounts, contentCheck]

  - name: Diagnostics
    summary: Дневник за грешки, без имена и лекарства.
    behaviour: >
      Приема само изброени видове събития с моменти, числа и технически кодове, а не свободен текст, за
      да не може да влезе име или лекарство (FR17.1). Пази 14 дни или 1 MB. Не праща нищо сам.
    responsibilities:
      - запис, преглед, споделяне и запазване като файл
    depends_on: []
    dependents:
      - component: Reminders
        interaction: закъснели и недошли напомняния и грешки в Kotlin
      - component: Backup
        interaction: причина при неуспех
      - component: AppUi
        interaction: показва и споделя дневника; записва необработените грешки от всички части на Dart
    external_dependencies:
      - name: Файл в паметта на приложението
        kind: other
        purpose: отделен от базата, за да се чете и когато тя е повредена
    entities:
      - name: DiagnosticEvent
        identifier: diagnosticEventId
        attributes: [occurredAt, kind, plannedAt, actualAt, technicalCode, appVersion]

  - name: AppUi
    summary: Всички екрани на приложението без напомнянето.
    behaviour: >
      Показва и пита, но не смята по графика и не пише направо в базата. Отговор на планиран прием от
      „Днес“ минава през Reminders, а поправка и „Друг прием“ през Intakes. Всички текстове са извън кода
      (NFR12). Екраните стоят изправени (NFR10). Рамката на приложението е една: екраните се включват в
      нея и не правят своя навигация. Докоснато известие носи само вид и ключ. При пускане от
      известие рамката пита Ringer за него, а докато работи, слуша; после отваря точния екран и „Назад“ води към раздела му. Тук е и пускането на Dart, със и без екран; и
      в двата случая то хваща необработените грешки и ги пише в дневника.
    responsibilities:
      - рамка: долно меню с петте раздела, „Назад“, отваряне на точния екран от известие
      - „Днес“, „История“, „Лекарства“, „Състояния“, „Още“, първо отваряне и настройка
      - обща тема, цветове, елементи и текстове
    depends_on:
      - component: Schedule
        interaction: изречението, следващите приеми, разликата с часа тук и часовете за частите от деня
        style: sync
      - component: Intakes
        interaction: ден, история, поправки, „Друг прием“
        style: sync
      - component: Reminders
        interaction: отговори, начин на напомняне, скриване, проба
        style: sync
      - component: Ringer
        interaction: готовност и какво пречи; кое известие е докоснато
        style: event
      - component: Medicines
        interaction: лекарства
        style: sync
      - component: People
        interaction: хора
        style: sync
      - component: Stock
        interaction: остатък и списък за аптеката
        style: sync
      - component: Health
        interaction: състояния и дневник
        style: sync
      - component: Report
        interaction: отчет
        style: sync
      - component: Backup
        interaction: архив
        style: sync
      - component: Diagnostics
        interaction: дневник за грешки
        style: sync
    dependents: []
    entities: []
```

## Component Diagram

Стрелката сочи частта, която се ползва. Прекъснатата значи, че частта освен това слуша за промени.

```mermaid
graph TD
  AppUi["AppUi: екрани"]
  Reminders["Reminders: напомняния и карта"]
  Intakes["Intakes: приеми"]
  Schedule["Schedule: график"]
  Medicines["Medicines: лекарства"]
  People["People: хора"]
  Stock["Stock: наличност"]
  Health["Health: състояния"]
  Report["Report: отчет"]
  Backup["Backup: архив"]
  Diagnostics["Diagnostics: дневник за грешки"]
  Ringer["Ringer: звънене, екран и телефон, Kotlin"]

  AppUi -->|изречение и часове| Schedule
  AppUi -->|ден, история, поправки| Intakes
  AppUi -->|отговори и настройки| Reminders
  AppUi -.->|готовност, докоснато известие| Ringer
  AppUi -->|лекарства| Medicines
  AppUi -->|хора| People
  AppUi -->|остатък и списък| Stock
  AppUi -->|дневник| Health
  AppUi -->|отчет| Report
  AppUi -->|архив| Backup
  AppUi -->|грешки| Diagnostics
  Reminders -.->|карта и натискания| Ringer
  Reminders -.->|чакащи и отговори| Intakes
  Reminders -.->|приеми за картата| Schedule
  Reminders -.->|име и форма| Medicines
  Reminders -.->|име и цвят| People
  Reminders -->|следи от звъненето| Diagnostics
  Intakes -->|приеми за период| Schedule
  Intakes -->|текуща зона| Ringer
  Stock -.->|нови редове| Intakes
  Stock -->|за колко дни стига| Schedule
  Medicines -->|версии на плана| Schedule
  Medicines -->|има ли записи| Intakes
  Medicines -->|наличност| Stock
  People -->|има ли записи| Intakes
  People -->|има ли дневник| Health
  People -->|снимки| Medicines
  People -->|часове, спиране| Schedule
  Report -->|състояние и дневник| Health
  Report -->|приеми| Intakes
  Report -->|график и дози| Schedule
  Report -->|лекарства| Medicines
  Report -->|име и възраст| People
  Backup -->|натискания и нова карта| Reminders
  Backup -->|период без данни| Intakes
  Backup -->|причина при неуспех| Diagnostics
```

С думи: екраните ползват логиката, логиката ползва „График“, а най-долу е едната част на Kotlin. Който слуша за промени, зависи от онзи, който ги съобщава, затова в кода няма кръг. При работа има един умишлен: Reminders дава карта на Ringer, а Ringer събужда Reminders. Ringer не познава Reminders; той стартира Dart и съобщава, че има натискания.

## Component Summary

| Component | Purpose | Depends On | Dependents | Entities Owned |
|---|---|---|---|---|
| Schedule | кога е всеки прием | – | Intakes, Stock, Medicines, People, Reminders, Report, AppUi | Plan, Activity, PlanVersion, PersonStop, DayPartHours |
| Intakes | приеми, отговори, история | Schedule, Ringer | Stock, Medicines, People, Reminders, Report, Backup, AppUi | PlannedIntake, IntakeEntry, IntakeWait, NoDataPeriod |
| Reminders | какво звъни и докога; картата | Intakes, Schedule, Medicines, People, Ringer, Diagnostics | Backup, AppUi | RingPreference, LockScreenPreference, MapProgress |
| Ringer | звънене, екран на напомнянето, състояние на телефона (Kotlin) | – | Reminders, Intakes, AppUi | RingMap, RingTexts, RingPress, RingTrace |
| Medicines | лекарства | Schedule, Intakes, Stock | People, Reminders, Report, AppUi | Medicine |
| People | хора | Intakes, Health, Medicines, Schedule | Reminders, Report, AppUi | Person |
| Stock | наличност и аптека | Intakes, Schedule | Medicines, AppUi | StockMovement, StockSetting, ShoppingItem |
| Health | състояния и дневник | – | People, Report, AppUi | Condition, ConditionLink, DiaryEntry |
| Report | отчет за лекаря | Health, Intakes, Schedule, Medicines, People | AppUi | – |
| Backup | архив и възстановяване | Reminders, Intakes, Diagnostics | AppUi | BackupManifest |
| Diagnostics | дневник за грешки | – | Reminders, Backup, AppUi | DiagnosticEvent |
| AppUi | екраните | всички останали | – | – |

## Entity Ownership

| Entity | Owning Component | Identifier | Attributes | References |
|---|---|---|---|---|
| Plan | Schedule | planId | за кого, лекарство или дейност | Person, Medicine, Activity |
| Activity | Schedule | activityId | вид, име, указания | Person |
| PlanVersion | Schedule | planVersionId | откога важи, зона, състояние, хранене, поредица и място в нея, фази, ограничения | Plan |
| PersonStop | Schedule | personStopId | откога е спрян, откога пак важи | Person |
| DayPartHours | Schedule | dayPartHoursId | откога важи, часове за делник и почивен ден, кои дни са почивни | Person |

| PlannedIntake | Intakes | intakeKey | дата и място или пореден номер, планиран момент, зона, доза | PlanVersion, Person |
| IntakeEntry | Intakes | intakeEntryId | вид, състояние, действителен момент, доза, място на тялото, предишен ред, номер на натискането | PlannedIntake, Medicine, Activity, Person |
| IntakeWait | Intakes | intakeKey | първо звънене, граница, отложено до | PlannedIntake |
| NoDataPeriod | Intakes | noDataPeriodId | от, до | – |
| RingPreference | Reminders | medicineId | начин и време за звънене | Medicine |
| LockScreenPreference | Reminders | preferenceId | скрити ли са имената | – |
| MapProgress | Reminders | dataSetId | последна карта, последно обработено натискане | – |
| RingMap | Ringer | mapVersion | база, до кое натискане е стигнала, звънения и начин на звънене, правила за следващите, проверки на звука, скрити ли са имената | PlannedIntake |
| RingTexts | Ringer | mapVersion | хора, цветове, лекарства, дози, дози на чакащите приеми, бележки | – |
| RingPress | Ringer | pressNumber | действие, приеми, момент, планиран момент, отложено до, коя отмяна | PlannedIntake |
| RingTrace | Ringer | ringTraceId | опит, планиран и действителен момент, спрян звук, технически код | PlannedIntake |
| Medicine | Medicines | medicineId | име, сила (`packageText`), форма, мярка, снимка, срокове | Person |
| Person | People | personId | име, „мен“, цвят, скрит, данни за отчета, последно гледан | – |
| StockMovement | Stock | stockMovementId | вид, количество, мярка, към кое начало е, момент | Medicine, IntakeEntry |
| StockSetting | Stock | medicineId | начин на броене, праг | Medicine |
| ShoppingItem | Stock | shoppingItemId | текст, откъде идва, махнат, купен | Medicine |
| Condition | Health | conditionId | име, вид, начало, край | Person |
| ConditionLink | Health | conditionLinkId | откога и докога са свързани | Condition, Medicine, Activity |
| DiaryEntry | Health | diaryEntryId | вид, симптом, стойност, как се чувства, предишен ред | Condition |
| BackupManifest | Backup | backupId | кога, версии, брой записи, проверка на съдържанието | – |
| DiagnosticEvent | Diagnostics | diagnosticEventId | вид, моменти, технически код | – |

Записите на човека имат автор и време (FR18.4). Технически са IntakeWait, MapProgress, RingMap, RingTexts, RingPress, RingTrace, BackupManifest и DiagnosticEvent: те не са история и се пазят само докато са нужни.

## External Dependencies

| Component | Dependency | Kind | Purpose |
|---|---|---|---|
| Schedule, Intakes, Reminders, Medicines, People, Stock, Health | SQLite през drift | database | една база; всяка част пише само в своите таблици |
| Ringer | AlarmManager | other | точен час |
| Ringer | foreground service, звук, известия | other | звънене при заключен екран |
| Ringer | файлове извън и във защитата | other | часове, ключове и натискания преди отключване; имена и текстове след него |
| Ringer | настройки и часови зони на Android | other | състояние на телефона |
| Medicines | камера и галерия | other | снимка на опаковката |
| Report | създаване на PDF и печат | other | лист A4 |
| Backup | библиотека за шифроване, избор на файл | other | архив с парола |
| Diagnostics | отделен файл | other | дневник, достъпен и при повредена база |

## Какво става при важните случаи

### Отговор при затворено приложение

1. Android събужда Ringer. Първо се насрочва резервно напомняне след 10 минути.
2. Ringer чете картата, пуска звука, показва екрана и събужда Dart, за да подготви следващата карта.
3. „Взех“ се записва в списъка с натисканията, с номер и момент. Чак тогава звукът спира, а резервното напомняне се сменя със следващото истинско.
4. Reminders пренася натискането: редът за приема, наличността и номерът му се записват в една транзакция.
5. Reminders дава нова карта с този номер. Ringer я приема наведнъж и маха натисканията, които са в нея.

Услугата остава без звук, докато Dart потвърди, но най-много 60 секунди.

| Къде спира | Какво остава |
|---|---|
| преди звука | резервното напомняне идва след 10 минути |
| докато звъни | същото |
| между 3 и 4 | натискането е запазено; приемът вече не звъни, а Dart го обработва при следващото събуждане |
| между 4 и 5 | номерът е в базата и натискането не прави втори ред |
| Dart изобщо не тръгва | Ringer звъни по картата още 30 дни, и поредиците, и интервалите; при всяко събуждане опитва пак да пусне Dart |

### Нова карта, докато някой натиска

Картата е сметната до натискане 41, а междувременно е дошло 42. Ringer приема картата и прилага 42 върху нея, защото номерът му е по-голям. Ако пристигне карта с по-стар `mapVersion` от сегашната, тя се отказва. Така нито отговор, нито отлагане се губи.

### „Отмени“

„Отмени“ също е натискане и сочи онова, което отменя. Ringer пази реда на приема, докато „Отмени“ се вижда, затова приемът пак чака и звъни и когато Dart не тръгне. В базата е нов ред, а наличността се връща.

### Поредица и интервал

Картата дава час само на най-близкия зависим прием. За следващите носи правило:

| Поле в правилото | Поредица (капки А, Б, В) | Според последния прием, 8 часа |
|---|---|---|
| кой е следващият | Б след А, В след Б | същият план, следващ номер |
| минути след „Взех“ | 10, от действителния час | 480, от действителния час |
| след „Пропускам“ или „няма отговор“ | 10, от записа (FR9.2) | 480, от планирания час (FR9.5) |
| граница и най-късно отлагане | минути след звъненето | минути след звъненето |
| край | последното в поредицата | краят на курса |

- „През няколко часа“ няма такова правило. Schedule смята приемите му предварително и картата носи готовите часове, защото закъснял прием не ги мести (FR9.7).
- Началото на броенето при „през няколко часа“ е дата и час във `phases`, в зоната на версията. Когато 24 се дели на интервала, и при 48 и 72 часа, приемите са по часовника и ключът е с дата и място, както при точен час (FR8.3). При останалите се брои изминалото време и ключът е с пореден номер от началото.
- Нова версия с друга доза, хранене или край и „Продължи“ пазят началото, местата и номерата. Нов първи час или нов интервал дава ново начало, а номерата продължават от последния, за да не се повтори ключ. Архивът носи началото и зоната заедно с версията.
- Ringer само събира минути. Екран 5к показва следващото от същото правило, и без Dart.
- За изчакването се пази и времето от пускането на телефона, за да не го мести ръчна смяна на часовника. След рестарт това време започва отначало и остава само часовникът.
- Настъпила граница също е натискане („няма отговор“) и движи веригата по същия начин.

### Промяна в поредица

Пример: капки А, Б и В през 10 минути.

| Действие | Какво се записва, в една транзакция | Какво звъни после |
|---|---|---|
| „Пауза“ или „Спри“ | нова версия на трите плана | само прием, който вече чака или е отложен, до границата си |
| „Продължи“ | нова версия на трите плана | от следващото начало на поредицата |
| промяна в 12а: изчакване, ред, доза, дни | нова версия на трите плана | от избрания ден; за „От днес“ важи FR8.8 |
| Б излиза с „Друг вид график“ | новият график на Б и новите места на А и В | А, след него В със своето изчакване |
| А излиза | същото | Б започва в началния час, после В |
| Б или А се изтрива, без записан прием | първо излиза, както по-горе, после се изтрива | както при излизане |
| остава само едно | то става обикновен план | в същите дни, с началния час |

Ако записът прекъсне, важи старата поредица. Излизането важи от избрания ден, а за „От днес“ важи FR8.8.

### Нова мярка или нов начин на броене

1. Новата форма, новата доза и началото на новия остатък се записват заедно, в една транзакция.
2. Ако броят не е въведен, остатъкът е неизвестен и няма предупреждение.
3. Прием, който вече чака, се записва в старата мярка. Движението му е към началото, което е важало, когато е звъннал, и не влиза в новия остатък. Отмяна и поправка отиват към същото начало, и когато лекарството после се върне към първата мярка.
4. Ако чакащият прием звънне пак, показва старата доза и мярка.

### Докосване на известие

| Известие | Кой го отваря | Какво отваря |
|---|---|---|
| напомняне (5г) и чакащ прием (7а) | Ringer | екран 5 |
| звукът няма да се чуе (8а) | Ringer | настройката на телефона |
| изтекли приеми (8а) | рамката на AppUi | „История“ |

### Действие в приложението

- „Взех“, „Пропускам“, „Отмени“ от „Днес“ и „Добави прием“ с „да“ минават през списъка с натисканията, както от напомнянето.
- Нов план, поправка в историята, „Друг прием“, промяна на човек или лекарство се записват в базата и веднага след това се прави нова карта.
- **Приет риск:** ако процесът спре точно между записа и картата, напомнянето може веднъж да дойде по старата карта. При това звънене Dart прави нова.

### Друга часова зона и изключен телефон

- Зоната е част от версията на плана (ADR-017). Картата носи моменти, а не местни часове, затова смяна на зоната на телефона не я променя (FR8.5). Ringer само показва момента по часовника на телефона. Разликата на „Днес“ се смята от Schedule при показване и не се записва.
- Минаването на местния час е нова PlanVersion с друга зона и `effectiveFrom` в полунощ по нея (FR8.6). Местата ѝ са нови, за да не съвпадне ключ, когато стар и нов прием имат една и съща дата.
- След рестарт Ringer насрочва по картата, без Dart. След отключване Dart затваря изтеклите приеми и Reminders пуска едно тихо известие за тях (FR1.11).
- При принудително спиране от настройките Android маха всичко насрочено, докато приложението не се отвори. Това не може да се заобиколи и важи FR1.11.

### Един екземпляр на логиката

В процеса има една логика на Dart с една връзка към базата. Когато Ringer я е събудил без екран и после човекът отвори приложението, екраните се закачат за същата. Всяко действие е една транзакция.

### Преди първото отключване

Извън защитата стоят само часове, граници, ключове и натискания, без имена, лекарства и дози. „Спри звука“ работи, а за отговор телефонът се отключва.

### Възстановяване от архив

1. Натисканията се пренасят в базата, а архивът се проверява и подготвя настрани.
2. Базата се сменя с една стъпка и получава нов номер. Старата карта още е насрочена.
3. Reminders дава на Ringer новия номер и първата карта. Ringer ги приема заедно и маха старите.

Ако процесът спре между 2 и 3, напомнянето идва по старата карта. При него Dart прави новата, а отговор с номера на старата база не се записва в новата.

### „Изтрий завинаги“

1. Човекът е скрит и предупреждението е потвърдено. Необработените натискания се пренасят в базата.
2. Редът на човека се изтрива. Всяка таблица с негови данни е свързана с него или с лекарството му и редовете ѝ си отиват в същата транзакция: планове, часове, приеми, наличност, списък за аптеката, състояния, дневник и настройки.
3. Базата презаписва освободеното място, за да не остане четим текст.
4. Снимките се махат. Ако това прекъсне, останалите файлове се чистят при следващото отваряне.
5. Прави се нова карта, в която го няма.

Частите не се викат една друга за изтриването: базата пази правилото. Старите архиви още съдържат човека и предупреждението го казва.

## 26-те случая

| № | Къде се записва |
|---|---|
| 1 | `phases`: правило по часовник, 9:00, всеки ден |
| 2 | `phases`: дни и две места с различна доза |
| 3 | `phases`: край след 14 дни |
| 4 | PlanVersion `status` „пауза“ и после „активен“ |
| 5 | `phases`: правило „при нужда“; редът е IntakeEntry без `intakeKey` |
| 6 | три Plan с един `sequenceId`, `sequencePosition` и изчакване във фазата |
| 7 | три PlannedIntake в един час; два с ред „взето“, третият чака |
| 8 | `phases`: правило по интервал; ключ с `ordinal` |
| 9 | две фази, 21 дни прием и 7 дни почивка, които се повтарят |
| 10 | `phases`: повторение на 2 дни, 1 месец, 6 месеца |
| 11 | три последователни фази с различна доза |
| 12 | `phases`: повторение на 2 дни с доза за всеки |
| 13 | `phases`: правило спрямо хранене, минус 30 минути |
| 14 | `constraints`: най-малко разстояние и от кой план |
| 15 | `constraints`: най-много на ден и най-малко часове помежду им |
| 16 | `phases`: две места с действие „слага се“ и „сваля се“ |
| 17 | `phases`: списък с места на тялото; избраното е в `bodySite` на реда |
| 18 | `phases`: места „ляво“ и „дясно“ с различен брой |
| 19 | `phases`: доза „при приема“; стойността е в `dose` на реда |
| 20 | `phases`: край „свършена опаковка“ |
| 21 | два Plan, всеки с `zone` във версиите си: единият по часовник, с нова версия в местната зона, другият по интервал |
| 22 | `plannedAt` от таблицата със смените на часа |
| 23 | нова PlanVersion с `effectiveFrom` утре; старите приеми сочат старата |
| 24 | ново Medicine с друго `packageText` и нов Plan; старият е спрян |
| 25 | Plan с Activity вместо лекарство; редът сочи `activityId` |
| 26 | `phases`: правило „първо отключване“ с начален и краен час (само структура) |

## Rationale

| Component | Защо е отделен |
|---|---|
| Schedule | най-опасната логика; изпитва се сама с всичките случаи и с подадено време |
| Intakes | историята има свое правило: само се добавя |
| Reminders | правилата за опити, граница и отлагане се менят отделно от графика |
| Ringer | друг език и платформа; трябва да работи и когато Dart не може; за iPhone се пише нова |
| Medicines | описанието на лекарството се мени, без да мести приеми |
| People | малка част, но собственик на имената, данните за отчета и изтриването |
| Stock | смята по приемите, но не влияе на тях |
| Health | може да съществува без лекарства |
| Report | само чете и може да се преправя без риск за данните |
| Backup | работи с базата като цяло и я сменя наведнъж |
| Diagnostics | трябва да работи, когато другите не работят, и няма право на лични данни |
| AppUi | екраните се менят най-често |

### Една или три части на Kotlin

- **Вариант А, звънене, екран и телефон отделно:** по-малки части, но трите се променят заедно и делят едни файлове и права.
- **Вариант Б, една част (избран):** една граница между Dart и Kotlin и една част за подмяна при iPhone. Вътре остава разделена на папки.
- **Връщане назад:** лесно, границата към Dart не се променя.

**Alternatives Rejected:** обща част „Лекарства и приеми“ е по-малко код за свързване, но историята и описанието на лекарството имат различни правила; часовете от деня при хората правят кръг, защото „Хора“ пита „Приеми“; правилата на графика в Ringer биха се писали на втори език.
