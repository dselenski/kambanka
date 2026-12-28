# Договорите в примери

Тук е точният вид на всичко, което минава между Dart, Kotlin и скриптовете: описание и примерни файлове. Правилата зад тях са в `contract-summary.md` (К1 до К5, К8, К14) и в `rules.md` на частта U1. Имената и лекарствата са измислени.

Файловете са приемни. Сменят се само след решение на архитекта, а отпечатъците им са в `approved.txt`. Сравнява ги `dart tool/check_acceptance.dart`.

## Общото

- **Момент** е цяло число: милисекунди от 1.1.1970 в UTC.
- **`formatVersion`** е 1. Непознато поле се прескача, а по-висока версия значи „не може да се прочете“.
- Липсващо поле и `null` значат едно и също.
- Файл с край `-corrupted` или `-cut` е скъсан нарочно, а с край `-newer` е от по-нова версия.
- Часовете в примерите са по София. 1799737200000 е 12.01.2027, 9:00.

## Файлове

| Папка | Какво има |
|---|---|
| `what-rings/` | случаите П01 до П19: карта, натискания, белег и момент дават какво звъни, а записът и стъпките дават новата карта |
| `k1-map/` | картата, текстовете (и с доза), отговорът на `ringerState` и `applyMap` с всеки код |
| `k2-presses/` | файлът с натисканията, същият с недописан край и отговорите на `addPress` |
| `k3-wake/` | съобщенията `wake` и `wakeDone` и файлът `RingerWake` преди и след тях |
| `k4-phone/` | `currentZone` и `phoneState`; останалото от К4 идва с U3 и U10 |
| `k5-traces/` | следа с всеки код и ред в дневника за грешки от всеки вид за U1 |
| `k8-first-ring/` | временният запис: добър, скъсан и от по-нова версия |
| `k14-probe/` | пробните команди и отговорите им |

В `apply-map.json` и `add-press.json` полето `disk` казва как се държи дискът: `ok`, `noSpace` или `failed`.

### Как се чете `what-rings/`

| Поле | Значение |
|---|---|
| `zone` | зоната на телефона: разлика с UTC в секунди и смените ѝ |
| `maps` | картите на случая по име; носят само първите дни, а не всичките 30 |
| `ringer` | какво вижда Ringer; всеки ред в `runs` е карта с натискания и трябва да даде същото `expected` |
| `arriving` | натисканията, които идват по време на наблюдението, всяко в своя `pressedAt` |
| `observeFrom`, `observeUntil` | откога докога се гледа |
| `expected` | `sounds`: кога звъни; `noAnswers`: за кой прием и кога се записва „няма отговор“; `shown`: кой прием се вижда |
| `dart` | какво прави Dart: `before` е записът и картата в началото, `steps` са стъпките, а `after` какво остава след всяка |
| `comparedUntil` | докой планиран момент се сравнява картата |

## Извиквания от Dart към Kotlin

В тестовете Dart минава през `PhonePort.call(име, аргументи)`, а Kotlin отговаря през `Ringer.call(име, JSON)`. Отговорът винаги е обект.

| Име | Аргументи | Отговор |
|---|---|---|
| `ringerState` | – | `acceptedDataSetId`, `acceptedMapVersion`, `lastPressNumber`, `bootCount` |
| `applyMap` | `ringMap`, `ringTexts` | `result`, `acceptedMapVersion`, `acceptedDataSetId` |
| `readPresses` | `dataSetId`, `after` | `presses`: списък `ringPress` по ред |
| `addPress` | `ringPress` без `pressNumber`, `bootCount` и `elapsedMs` | `result`, `pressNumber` |
| `readTraces` | `after` | `traces`: списък `ringTrace` |
| `dropTraces` | `upTo` | празен обект |
| `currentZone` | – | `zone` |
| `phoneState` | – | `permissions`: списък от `kind` и `state`; `autoStart` го има само когато телефонът спира пускането след рестарт или има настройка за него, и носи `guide`: `honor` или `other` |
| `openSetting` | `kind` | `result`: `opened` или `notAvailable` |
| `confirmSetting` | `kind`: само `autoStart` | празен обект; човекът казва, че е включил настройката, защото телефонът не го показва |
| `openReminder` | `intakeKey` | `result`: `opened` или `notWaiting`; отваря прозореца, без да пуска звука и без натискане |
| `showQuiet` | `target`, `title`, `body` | празен обект |
| `hideQuiet` | `target` | празен обект |

- `missingPresses` идва, когато `lastPressNumber` в новата карта е по-малък от номера на последното натискане при Ringer (BR3.2, П05).
- Номерът на опита в следата е разликата между началото му и `at`, делена на `retrySeconds` и закръглена нагоре, плюс 1. След „Спри звука“ броенето продължава.
- При няколко чакащи приема се вижда последният настъпил. При равен час редът е този в картата, а Dart подрежда такива приеми по име.
- От Kotlin към Dart има само `wake`, а отговорът е `wakeDone`, с формата от `k3-wake/wake.json`.
- `wakeDone` с `done` маха от `RingerWake` само причините със същия `wakeId`.

## Белегът „звъни веднага“

`RingerWake` е файл на Ringer, достъпен преди отключване.

| Поле | Значение |
|---|---|
| `pendingReasons` | причините за Dart: `reason` и `wakeId`, който е `null`, докато причината не е дадена |
| `ringNowSince` | кога е пуснат телефонът, обновено приложението, преместен часовникът или Android е събудил приложението след края на опит, който не е звънял |
| `ringNowStartedAt` | кога е тръгнало звъненето по белега; `null`, докато не е |

Чакащ прием с `attemptsFrom` не по-късен от `ringNowSince` звъни 2 минути, веднъж. Следващите опити остават по реда от `attemptsFrom`. Следата носи номера на последния опит по ред. Смяната на зоната и отключването не слагат белег.

## Къде се закачат тестовете

| Какво | Къде |
|---|---|
| всичко отвън за Dart: телефон, файлове, часовник, зона, тежка работа, нови номера | `AppPorts` в `lib/app_ports.dart` |
| логиката | `createReminders(AppPorts)` в `lib/reminders/reminders.dart` |
| екраните | `createKambankaApp(AppPorts)` в `lib/app_ui/app.dart` |
| истинските части на телефона | `createPhonePorts()` в `lib/phone/phone_ports.dart` |
| правилото „какво звъни“, проверката на номерата, четецът на JSON и Ringer | `RingerParts` в пакета `ringer` на Kotlin |
| измислен Dart за Kotlin | `RingerParts.dartHostForTests` |

Правилото „какво звъни“ стои във файлове с име `WhatRings*.kt`: по това име `check_coverage.dart` намира редовете му за границата от 95%.

## Файлове на телефона

| Файл | Памет |
|---|---|
| `first-ring.json` | защитена |
| `diagnostics.jsonl` | защитена |
| `test-traces.jsonl`, само в пробните компилации | защитена |
| карта, натискания, следи и `RingerWake` | достъпна преди отключване; имената им избира Ringer |
| текстовете на картата | защитена; името избира Ringer |

Скъсан, по-нов или липсващ при приета карта `first-ring.json` не се заменя, а в `diagnostics.jsonl` има ред `unhandledError` (BR5.8).

## Ключове в екраните

Това са `ValueKey<String>` на бутоните, полетата и редовете.

| Екран | Ключ | Какво е |
|---|---|---|
| 3 | `start_button` | „Започни“ |
| 4 | `permission_<kind>` | ред за разрешение; само тези ключове започват с `permission_` |
| 4 | `permissions_next_button`, `permissions_later_button` | „Към следващата стъпка“, „По-късно“ |
| 10 | `name_field`, `time_field` | полетата „Име“ и „Час“; показаната стойност е вътре в тях |
| 10 | `time_done_button` | „Готово“ на барабана |
| 10 | `save_button` | „Запази“ |
| 1 и 10 | `retry_button` | „Опитай пак“; на екран 1 е вътре в `message_band` |
| 1 | `message_band` | съобщението най-горе; няма го, когато няма проблем |
| 1 | `name_row_<medicineId>` | ред с име |
| 1 | `intake_row_<intakeKey>` | ред с прием |
| 1 | `intake_entries_<intakeKey>` | „Виж записаното“ на чакащ прием |
| 1 | `entries_sheet` | листът със записаното |
| 1 | `not_taken_button` | „Не е взето“ в листа |

За пробите отвън барабанът има два елемента за екранния четец, „Часове“ и „Минути“, с действия „увеличи“ и „намали“. Едно действие сменя с едно.

## Части на Android

Кодът е в пакета `io.github.dselenski.kambanka`, и когато номерът на приложението е с `.probe`.

| Част | Име | Отворена отвън |
|---|---|---|
| главен екран | `MainActivity` | да |
| рестарт, обновяване, часовник | `ringer.SystemReceiver` | да, само за системата |
| точен час и бутоните на известието | `ringer.RingReceiver` | не |
| звук | `ringer.RingService` | не |
| напомняне | `ringer.RingActivity` | не |
| задача за Dart без точен час | `ringer.DartJobService` | не, пуска я системата |
| пробни команди, само във варианта `probe` | `probe.ProbeCommandReceiver` | с `android.permission.DUMP` |

- Действията на `ringer.RingReceiver` са `io.github.dselenski.kambanka.action.TAKEN` и `io.github.dselenski.kambanka.action.WAKE`.
- Звукът е с `USAGE_ALARM`, вибрацията също: по това ги познават пробите.

## Пробните команди

```text
am broadcast --include-stopped-packages
  -n io.github.dselenski.kambanka.probe/io.github.dselenski.kambanka.probe.ProbeCommandReceiver
  -a io.github.dselenski.kambanka.probe.COMMAND
  --es command testRings --es input '{"count":1,...}'
```

1. Нова заявка носи `input`. Отговорът е в данните на съобщението, като JSON: `{"requestNumber":1}` или `{"error":"<код>"}`.
2. Въпрос за резултата носи същата `command`, `--ei request <номер>` и `--ei part <част>`, от 1 нататък. Отговорът е `{"state":"pending"}`, `{"state":"done","part":1,"parts":1,"rows":[...]}` с до 100 реда, или `{"state":"done","error":"<код>"}`.
3. Кодове: `locked` преди първото отключване, `badInput` за невъзможна стойност или непознато поле, `testRingsWaiting`, докато предишно пробно име чака; `noSpace` и `writeFailed`, когато заявката или промяната не е записана, и `unhandledError` при друга грешка в Dart. Въпрос с непознат номер, команда или част също получава `badInput`.
4. `stopAfter` в `testRings` е по избор: `path` е `wake` или `press`, а `step` е номер от таблицата в `reliability-design.md`, 1 до 8 или 1 до 5. Точно след тази стъпка, веднъж, приложението само спира процеса си. Дотогава заявката важи и след обновяване.
5. `times` в `testRings` е по избор и скъсява пробите: `attemptSeconds`, `retrySeconds` и `silenceSeconds`, всяко от 5 до 3600. Важи за цялата карта до следващата `testRings`; без `times` се връщат обичайните 120, 600 и 300.
6. Пробните имена са „проба 1“, „проба 2“ и така нататък.

Заявката я чете и пише само Kotlin. Dart я взима с `takeTestRequest` и връща резултата с `finishTestRequest`. Тези две извиквания ги има само в пробните компилации.

| Извикване | Аргументи | Отговор |
|---|---|---|
| `takeTestRequest` | – | `requestNumber`, `command`, `input`; празен обект, когато няма заявка |
| `finishTestRequest` | `requestNumber`, `rows` или `error` | празен обект |
