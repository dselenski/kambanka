# Първо звънене: план за кода

## Summary

- Builds: приложението от първото отваряне до видимия запис: име и час, звънене, „Взех“, „Спри звука“, „Не е взето“, смяна на часа, пробните команди и проверките в GitHub
- Touches: нови папки `lib/`, `packages/schedule/`, `android/`, `ios/`, `contracts/`, `test/`, `tool/`, `.github/`; два нови документа в `docs/`; от твоите файлове само `.gitignore`
- Tests: 35 приемни, описани в `unit-test-instructions.md`, и около 150 малки (Dart, Kotlin и скриптовете); 16 проби на телефона след това
- Adds: 3 неща в данните, които никое изискване не назовава: `RingerWake`, `wakeId`, `stopAfter`; see Assumptions

## Какво одобряваш с този план

1. **Приемните тестове** от таблицата в [unit-test-instructions.md](unit-test-instructions.md). Те се пишат точно по нея, преди кода.
2. **Три уточнения в договорите:** К1, К3 и К14 (раздел „Решени бележки“).
3. **Номер на приложението:** `io.github.dselenski.kambanka`, а за пробната версия същият с `.probe`. Ползва публичното ти име в GitHub. Може да се смени до U10; след качване в Google Play вече не може.
4. **Без нови библиотеки извън одобрените.** С Flutter и `integration_test` идват още `flutter_localizations`, `intl` (BSD) и `androidx.test` (Apache 2.0, само за тестове).
5. **Сваляне на лаптопа:** Android SDK 36, NDK 28.2.13676358 и образ за емулатор с Android 12, с инструмента на Android. Java е тази от Android Studio.

## Кой какво пише

| Ход | Кой | Стъпки | Не може |
|---|---|---|---|
| 1 | агент за тестовете | 1 до 4 | да пише код на приложението |
| 2 | нов агент за кода | 5 до 21 | да сменя приемен тест или файл в `contracts/` |

- След стъпка 4 списък с отпечатъците на приемните файлове влиза в `contracts/approved.txt`. Проверка в `tool/` спира при всяка разлика. Ако тест се окаже грешен, работата спира и решаваш ти.
- Работи се в клон `u1-first-ring`, а в `main` се влиза с една заявка. Преди първия ред код предлагам запис на дизайна; след стъпка 4 и след всяка завършена група стъпки също.

## Решени бележки от рецензиите

| Бележка | Решение |
|---|---|
| Как събуждането разбира, че трябва да звъни веднага (BR4.6) | Малък файл `RingerWake` пази белег: от кога е и кога е тръгнало звъненето по него. Слагат го пускането на телефона, обновяването и преместеният часовник; смяната на зоната и отключването не. „Какво звъни“ получава белега отвън. Прием, който чака и чийто `attemptsFrom` не е след белега, звъни 2 минути, веднъж. Следата носи номера на последния опит по ред. |
| Причина за `LOCKED_BOOT_COMPLETED` | Не е нужна: Dart тогава не се буди, а звъненето идва от белега. |
| Нов процес губи неизпълнените причини за Dart | Стоят в същия файл. Едно `wakeDone` маха само причините, дадени със същото събуждане; дошла междувременно причина остава. |
| Бутон със стар номер на картата | Няма отказ. Бутонът носи ключа, версията, планирания час и `dataSetId`; натискането се записва веднага, без да се чете картата, и целите 2 секунди са за диска. Какво значи, решава BR5.3: за вече отговорен прием няма втори ред, за махнат няма ред. |
| Кой чете и пише пробната заявка | Само Kotlin. Dart я взима с `takeTestRequest` и връща резултата с `finishTestRequest` (К14). Преди отключване командата отказва с код `locked`. |
| Процесът се спира след точна стъпка | `testRings` приема по избор `stopAfter`: на кой път (събуждане или натискане) и след коя стъпка приложението само да спре процеса си. Има го само в пробните компилации, затова и ПТ1.8 на телефона е със същото. |
| 13 чакания по 10 минути | При заявка след всяко спиране се проверява, че в Android има насрочено събуждане до 10 минути и че записаното е на диска. Едно истинско чакане от 10 минути се пуска след сливане. |
| Кратки разговори, причините от К3, натискане при голяма карта | Влизат в работите за емулатор при всяка заявка (стъпка 19). |
| Обратни проби за копиране и чуждо приложение | Компилацията за тестове с ключ при сглобяване, който разрешава копирането; проверката на готовия файл отказва такъв файл навсякъде другаде. Извикванията „отвътре“ се правят със системни права в емулатора. |
| Откъде се четат времената | Пробната версия пише в системния дневник само код и милисекунди: натискане до диска, работа на Dart, четене на картата, първи екран. |
| „бързи“ в `main` | Вървят и там. |
| `docs/schedule-cases.md` | Брои се за код. |
| GitHub спира седмичната проверка след 60 дни без дейност | Същата проверка върви при всяка заявка с код. В `docs/github-setup.md` пише да се пусне на ръка преди издание. |

## Стъпки

Редът е от договора за тестовете: приемните преди кода; малките тестове на графика и на „Какво звъни“ преди кода им; останалите малки тестове заедно с кода.

### Ход 1. Основа и приемни тестове

- [ ] **Step 1. Празен проект и инструменти.** `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.flutter-version` (3.50.4), `lib/main_store.dart`, `lib/main_probe.dart`, `packages/schedule/` без никакви зависимости, `android/` с варианти `store` и `probe` и заключени версии, `ios/`. `minSdk` 31, `compileSdk` и `targetSdk` 36. В `.gitignore`: `*.jks`, `*.keystore`, `key.properties`, папките от сглобяването. *US3.15; NFR6.2, NFR7.7, NFR11.1*
- [ ] **Step 2. Средства за тестовете.** Настройка на `flutter_test`, `integration_test`, JUnit и JaCoCo; `dart_test.yaml` с етикет `u1`; `tool/emulator_tests.dart`, който пуска емулатор и управлява телефона отвън. По един пробен тест за всяко средство показва, че командите от `unit-test-instructions.md` тръгват. *NFR14.1, NFR14.2*
- [ ] **Step 3. `contracts/`.** Описание и примерни файлове за К1, К2, К3, К4 (само `currentZone` и `phoneState`), К5, К8 и К14, и примерите „карта, натискания, белег, момент → какво звъни“, с очаквания резултат преди и след нова карта. Празни интерфейси на Dart и Kotlin, колкото тестовете да се компилират. Поправка на К1, К3 и К14 в `contract-summary.md`. *US3.1, US3.2, US3.4, US3.10; NFR5.5*
- [ ] **Step 4. Приемните тестове П01 до П35** в `test/acceptance/`, `android/app/src/androidTest/` и `tool/emulator/`. Пускат се и трябва да се провалят, защото код още няма; изходът се пази за `code-summary.md`. После се прави `contracts/approved.txt`. *всички истории на U1*

### Ход 2. Логиката на Dart

- [ ] **Step 5. График: първо тестовете.** `test/schedule/`: приеми за дата, версии на часа, липсващ и повторен час, граница, първа дата, смяна на часа по таблицата в W3. *US3.15; BR1.4, BR2.1 до BR2.4, BR4.3*
- [ ] **Step 6. График: кодът** в `packages/schedule/`. Моментът и разликата с UTC идват отвън. *същите правила*
- [ ] **Step 7. Временен запис и дневник**, с тестовете им: `lib/first_ring/`, `lib/diagnostics/`. Запис наведнъж, повреден и по-нов файл не се заменят, 14 дни или 1 MB. *US3.4, US3.15; BR5.5, BR5.8, BR8.2, NFR5.3, NFR15.5, NFR15.6*
- [ ] **Step 8. Reminders**, с тестовете: `lib/reminders/`. Натискания точно веднъж, чакане, „Не е взето“, изтекли приеми, нова карта извън нишката на екрана, отказана карта, следи към дневника, едно копие. *US3.1, US3.2, US3.4, US3.10; BR3.1 до BR3.4, BR4.10, BR4.11, BR5.3, BR5.4, BR5.6, BR5.7, BR6.6, BR8.3, BR10.1*

### Ход 2. Ringer на Kotlin

- [ ] **Step 9. „Какво звъни“: първо тестовете, после кодът.** Чист Kotlin без Android: карта, натискания, белег и момент дават кой звъни, кой се вижда, докога и кога е следващото събуждане. Минава през примерите от `contracts/`. *US3.1, US3.2, US3.10; BR4.2 до BR4.6, BR4.8, BR4.10, NFR14.2*
- [ ] **Step 10. Файлове на Ringer**, с тестовете: карта, текстове, натискания, следи, `RingerWake`. Две отделни места за данните, една опашка, картата се пише настрани, недописан край се отрязва. *US3.4, US3.10; BR3.4, BR5.2, BR5.6, NFR5.1, NFR5.2, NFR5.4, NFR7.3, NFR4.3*
- [ ] **Step 11. Събуждане и насрочване**, с тестовете: приемници, едно място за събуждане, резервно след 10 минути, пазач на Android 12, рестарт, обновяване, часовник. *US3.10; BR4.6, BR4.9, BR4.12, NFR2.2, NFR2.3*
- [ ] **Step 12. Звук**, с тестовете: услуга, плейър с `USAGE_ALARM`, вибрация, опит от 2 минути, разговор, пътят без точен час. Мелодията се прави от `tool/make_melody.dart` и е наша. *US3.1; BR4.1, BR4.2, BR4.7, NFR1.1, NFR1.3*
- [ ] **Step 13. Прозорец и известия**, с тестовете: екрани 5, 5а, 5з, 7, 8 и Т19, известията, 7а и 8а; светло и тъмно, завъртане, двоен текст, 24-часов час. *US3.2, US3.4, US3.9, US3.10; BR6.1 до BR6.5, BR4.8, NFR8.2, NFR9.1, NFR9.2, NFR10.1*
- [ ] **Step 14. Връзка с Dart**, с тестовете: едно копие на Flutter за услугата и екраните, причините, 60 секунди, еднократна задача без точен час, К4. *US3.1, US3.10; BR10.1, BR10.2, NFR1.4, NFR2.4*

### Ход 2. Екрани и проби

- [ ] **Step 15. Екраните 1, 3, 4 и 10**, с тестовете: `lib/app_ui/`, текстовете в `lib/l10n/`. Всеки бутон има постоянен `Key` за тестовете. Полето за име не учи клавиатурата. *US1.1, US3.15; BR1.1 до BR1.5, BR2.5, BR2.6, BR5.4, BR7.1 до BR7.3, NFR3.1, NFR8.5, NFR9.1, NFR10.1, NFR12.1, NFR13.1*
- [ ] **Step 16. Пробните команди**, с тестовете: `testRings`, `removeTestRings`, `readTestTraces`, `stopAfter`, само във варианта `probe` и през `main_probe.dart`; пробният файл със следите; `tool/phone_probe.dart`, който пуска серията, спира процеса, праща в дълбок сън и прави таблицата. *US3.1 (AC3.1.5), US3.10; BR9.1 до BR9.3, NFR7.5, NFR15.1, NFR15.7*

### Ход 2. Проверки и пускане

- [ ] **Step 17. Проверките в `tool/`**, всяка с тест, който ѝ подава нарочно грешен пример: готов файл (разрешения, отворени части, копиране, имена на командите, чужди класове), лицензи, уязвимости, тайни, думи и цветове на двата езика, текст в кода, термин, покритие, пропуснати тестове и `docs/phone-tests.md` с момент, приемните файлове, закачени стъпки на GitHub. *US3.15; BR6.7, BR8.1, BR11.1, BR11.2, NFR6.1, NFR7.2, NFR7.4 до NFR7.8, NFR8.4, NFR14.1, NFR14.3*
- [ ] **Step 18. Скрипт за телефона** `tool/install_probe.dart`: сглобява, подписва с ключа извън репото, отказва при `INTERNET`, пази последните три файла, дава номера на версията. Ключът се прави на лаптопа и не влиза в репото. *NFR6.2*
- [ ] **Step 19. GitHub Actions** в `.github/workflows/`: бързи, библиотеки, тестове на компютъра, сглобяване, четири работи за емулатор за всяка от двете версии на Android (приемни; спрян процес; причини, разговори от 1 и 5 минути и отнето разрешение; обем, копиране и чуждо приложение), покритие, `all-checks`. След сливане: едно истинско чакане от 10 минути след спрян процес и iPhone. Разговор и опити до границата се пробват с граница от няколко минути, заедно с приемните. Седмично: библиотеките. *US3.15; BR11.1, NFR7.8, NFR11.1*
- [ ] **Step 20. Документи:** `docs/github-setup.md` с настройките, които включваш ти, и `docs/phone-tests.md` с ред за ПТ1.1 до ПТ1.16 и за проба с цял час непрекъсната работа (опити до границата и дълъг разговор), всички „не е пускана“. *NFR14.3*
- [x] **Step 21. Цялото наведнъж.** Всички команди от `unit-test-instructions.md` на лаптопа, трите компилации и проверките им, приемните в емулатор с Android 12 и 17. Каквото не може да се пусне тук (iPhone, работите в GitHub), се записва като непускано. *всички истории на U1*

## Данните

Полетата са точно тези от `entities.md` и `contract-summary.md`. Нищо не се добавя извън раздела „Assumptions“.

| Елемент | Полета | Стъпка | Кой го иска |
|---|---|---|---|
| `FirstRing` | `formatVersion`, `dataSetId`, `personId`, `lastMapVersion`, `lastPressNumber`, `checkedUntil` | 7 | К8, BR4.11, BR5.8 |
| `MedicineName` | `medicineId`, `planId`, `slotId`, `name`, `isTest`, `createdAt` | 7 | К8, BR1.1, BR9.3 |
| `TimeVersion` | `planVersionId`, `localTime`, `zone`, `fromDate`, `createdAt` | 7 | К8, BR2.3, BR2.4 |
| `PlannedIntake` (не се пази) | `intakeKey`, `planVersionId`, `plannedAt`, `limitAt` | 6 | BR2.1, BR4.3 |
| `IntakeWait` | `intakeKey`, `planVersionId`, `plannedAt`, `windowStart`, `attemptsFrom` | 7 | К8, BR4.5 |
| `IntakeEntry` | `intakeKey`, `planVersionId`, `state`, `plannedAt`, `takenAt`, `zone`, `recordedAt`, `pressNumber` | 7 | К8, BR5.3, BR5.5, BR5.7 |
| `RingMap`, `RingTexts` | всички полета от К1; `followRules`, `soundChecks`, `doses`, `notes` са празни | 10 | К1, BR3.1, BR3.4 |
| `RingPress` | полетата от К2, нужни за `taken`, `silence`, `noAnswer`, `undo`; непознатите се прескачат | 10 | К2, BR5.2 |
| `RingTrace` | `formatVersion`, `ringTraceId`, `occurredAt`, `intakeKey`, `attempt`, `plannedAt`, `actualAt`, `code` | 10 | К5, NFR15.1 |
| `DiagnosticEvent` | `occurredAt`, `kind`, `plannedAt`, `actualAt`, `technicalCode`, `appVersion` | 7 | К5, BR8.2 |
| `PhonePermission` (не се пази) | `kind`, `state` | 14 | К4, BR7.1 |
| `TestRequest` (само пробна) | `requestNumber`, `command`, `input`, `result` | 16 | К14, `security-design.md` |
| пробен файл (само пробна) | редове `RingTrace` | 16 | NFR15.1 |

## Assumptions

- `RingerWake` (Step 10): файл на Ringer, достъпен преди отключване, с `pendingReasons`, `ringNowSince` и `ringNowStartedAt`. BR4.6 и К3 искат поведението, но никой документ не назовава къде се помни. Без него телефон, пуснат в 9:34, би звъннал чак в 9:40.
- `wakeId` (Step 14): номер на събуждането в К3, а `reason` става списък `reasons`. Така `wakeDone` маха само причините, които Dart наистина е видял.
- `stopAfter` (Step 16): поле по избор в `testRings`, само в пробните компилации. Без него „процесът се спира след всяка стъпка“ (ПТ1.8) не може да се направи точно.

## Какво остава извън тази стъпка

- Пробите на телефона ПТ1.1 до ПТ1.16 и мелодията, която чуваш там, преди да одобриш частта.
- Настройките в GitHub: давам ти ги една по една преди първото сливане.
- Подписано издание и Google Play (U10).

## Истории и стъпки

| История | Стъпки | Приемни тестове |
|---|---|---|
| US1.1 (разрешенията) | 14, 15 | П20 |
| US3.1 | 8, 9, 11, 12, 13, 14, 16 | П01, П15, П16, П30, П34 |
| US3.2 | 8, 9, 13 | П02, П03 |
| US3.4 (едно лекарство) | 7, 8, 10, 13 | П04, П05, П28 |
| US3.9 (без отключване) | 13 | П26 |
| US3.10 | 8, 9, 10, 11, 14, 16 | П06 до П09, П18, П19, П27, П29, П31 |
| US3.15 | 1, 5, 6, 7, 15, 17, 19 | П12, П13, П17, П20 до П22, П26 |
| смяна на часа и „Не е взето“ (FR8.8, FR11.2) | 6, 8, 15 | П10 до П12, П14, П23 |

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
