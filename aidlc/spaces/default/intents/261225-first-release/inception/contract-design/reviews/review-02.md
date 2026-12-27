## Review

**Verdict:** READY
**Reviewer:** aidlc-architecture-reviewer-agent
**Date:** 2026-12-27T09:20:15Z
**Iteration:** 1
**Verdict Dictated:** no

### Findings

| ID | Severity | Location | Finding | Required action | Status |
|---|---|---|---|---|---|
| R-01 | Critical | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 „Какво пази Ringer“ и „Какво звъни“; К2 | След „Спри звука“ повторното звънене след 5 минути (FR1.6) се губи. Натискането `silence` събужда Dart, новата карта има `lastPressNumber`, който го включва, и Ringer го маха („После се махат ... натискания до `lastPressNumber`“). Редът в `rings` има само `plannedAt`, `at` и `windowStart`, без „тихо до“. Звъненето се смята само от „приетата карта, натисканията след нейния номер и сегашния момент“, а в таблицата с правилата няма ред за `silence`. `components.md` дава `silencedUntil` на `RingTrace`, но `ringTrace` в К5 го няма, а следите се махат след прочит. Това става при всяко натискане, щом Dart отговори. | Опишете къде живее „тихо до“, след като натискането вече е в картата: например поле в реда на картата или състояние на Ringer, което не се маха с натискането. Добавете ред за `silence` в „Какво звъни“ и пример в `contracts/`: „Спри звука“, нова карта, ново звънене след 5 минути. | Resolved (reviewer) |
| R-02 | Major | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 `rings` и К2 `bootCount`, `elapsedMs` | ADR-011 казва: „За изчакването пази и времето от пускането на телефона“, за да не го мести ръчна смяна на часовника. В договора това време е само в натискането. След новата карта натискането се маха, а насроченият зависим прием има само момент `at` по часовника. Затова при поредица и интервал защитата изчезва секунди след отговора. | Кажете дали Ringer пази отправната точка (`bootCount`, `elapsedMs`) за зависимия прием след новата карта, или картата я носи. Ако защитата отпада, запишете го и поправете ADR-011 и `components.md`. | Resolved (reviewer) |
| R-03 | Major | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 „При отказ“ и К11 | Прекъснато възстановяване не се оправя по описаното. К11: „Dart вижда, че номерът на Ringer е друг, и дава първата карта пак“. Но `replacesDataSetId` на старата база не се пази никъде, а Dart няма извикване, с което да пита Ringer за номера. Остава само `alwaysReturns` след отказ, а таблицата казва при `otherDataSet` само да се покаже лентата. Така телефонът може да продължи да звъни по старата карта, а всеки отговор с номера на старата база да не се записва. | Опишете повторния опит: при `otherDataSet` Dart слага `replacesDataSetId` от `acceptedDataSetId` и праща пак, и кога това е позволено. Или добавете извикване за състоянието на Ringer и пазете нужното в базата. Кажете и какво прави Ringer без приета карта (нов телефон). | Resolved (reviewer) |
| R-04 | Major | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К2 „Второ натискане ... връща номера на първото“ и `addPress` | Правилото не е изпълнимо както е записано. След приета карта първото натискане е махнато и Ringer няма откъде да знае номера му; в `addPress.result` няма `alreadyAnswered`, а К10 го обещава. Не е казано и кое е „отговорен“. Ако `noAnswer` се брои, „Взех“ от „Днес“ върху прием „няма отговор“, докато редът още е в списъка, ще се изгуби (FR10.4, FR9.6). Не е казано и дали след „Отмени“ приемът приема нов отговор. | Определете кой пази от двоен запис след махането (Ringer или Intakes) и какво връща `addPress`. Кажете, че `noAnswer` и отмененият отговор не спират нов отговор от човека, и дайте примери в `contracts/`. | Resolved (reviewer) |
| R-05 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 `mapVersion` и `olderVersion` | Ако Ringer приеме карта, а процесът спре, преди Dart да запише `lastMapVersion`, следващата карта ще е със същия номер и ще бъде отказана. Не е казано, че новият номер се взима от `acceptedMapVersion`. След втори отказ лентата може да не изчезне. | Запишете: при `olderVersion` следващият номер е `acceptedMapVersion` плюс 1. | Resolved (reviewer) |
| R-06 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К2 `restoredRings`, К10 `undo` | Не е казано кой попълва `restoredRings` и `restoredRules`, когато новата карта вече не съдържа приема. Ringer трябва да ги задържи, докато „Отмени“ се вижда (с екранен четец е без срок, FR2.7). При „Отмени“ от „Днес“ `undo(PressNumber)` не носи редове. | Запишете кой ги пази и попълва за двата пътя и какво става, ако ги няма. | Resolved (reviewer) |
| R-07 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > Contract ownership rules, папка `contracts/` | Папката покрива К1, К2, К3, К5 и К8, но не К4, макар да е граница между Dart и Kotlin. Разлика в таблицата за зоните (`zoneTable`) мести часовете на приемите и тестовете няма да я хванат. | Добавете К4 (поне `zoneTable` и `phoneState`) в `contracts/` или напишете защо не е нужно. | Resolved (reviewer) |
| R-08 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 `rings` и `doses` | Дозата се търси по `planVersionId` и `slotId`, но редът в `rings` няма `slotId`. Kotlin трябва да го извади от текста на ключа, а това не е записано. | Добавете `slotId` в реда или запишете, че се чете от ключа. | Resolved (reviewer) |
| R-09 | Major | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К8 „Временният запис от U1“ | Временният запис има само `names` и `entries` и не пази чакащ прием. `IntakeWait`, където стои `attemptsFrom`, идва чак с U3. В U1 след „Спри звука“ Ringer маха натискането, щом приеме новата карта. При следващо събуждане или отваряне Dart смята картата от временния запис и няма откъде да вземе „тихо до“. `attemptsFrom` става пак `at` и звъненето след 5 минути (FR1.6, ПТ1.2, пример 1) се губи. Същото важи, ако обновяването към U3 стане, докато прием чака. | Добавете в `firstRing` списък с чакащите приеми (поне `intakeKey` и `attemptsFrom`) и кажете, че U3 го прехвърля в `IntakeWait`. Разширете пример 1 с второ смятане на картата преди петата минута. | New |
| R-10 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 „Какво звъни“, редове „граница“ и „час на зависим прием“ | Само часът на звънене е пазен с `elapsedAt`. Границата (`windowStart` плюс времето за звънене и `nextIntakeAt`) остава по часовника. Пример: зависим прием в 18:00 с граница 19:00, а в 11:00 часовникът е преместен напред с 9 часа. Границата вече е минала, преди да дойде `elapsedAt`, и може да се запише „няма отговор“ за прием, който не е звънял. | Кажете дали границата на зависим прием се мести заедно с `elapsedAt`, докато `bootCount` е същият, и добавете този случай в пример 5. | New |
| R-11 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К2 `addPress` | Входът е „ringPress без pressNumber“, тоест Dart трябва да даде `bootCount` и `elapsedMs`. Нито едно извикване в К4 не ги връща на Dart. Без тях `elapsedAt` не се смята след отговор от „Днес“. | Запишете, че Ringer попълва `bootCount` и `elapsedMs` при `addPress`, и ги извадете от входа. | New |
| R-12 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К8 `entries` | Записаният прием няма `plannedAt`. История показва планирания и действителния час (FR11.1), а U3 може само да го сметне наново от `localTime`, който може да не е бил в сила тогава. | Добавете `plannedAt` в `entries`. | New |
| R-13 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 „Какво звъни“, ред „Отмени“ | Не е описан късен отговор за прием „няма отговор“, когато следващият вече е насрочен (FR9.6). Картата има час за следващия, но правилото му тръгва от самия следващ, затова Ringer не може да го премести без Dart. При „Отмени“ на такъв отговор редът маха следващия, а `restoredRings` носи само редовете на отменения прием. Приемът не „пак чака“, а остава „няма отговор“. Рискът е малък, защото отговорът идва от „Днес“, докато Dart работи. | Напишете, че този случай чака новата карта от Dart, а старият час на следващия остава до нея (без да се маха при „Отмени“). Ако рискът не се приема, опишете как Ringer сменя часа. | New |

> R-01 Reviewer note: „Тихо до“ вече е в `attemptsFrom`, има ред в „Какво звъни“ и задължителен пример 1. Къде се пази в U1 е отделна нова бележка.

> R-02 Reviewer note: `elapsedAt` е в реда на картата и в `IntakeWait`, с описана сметка и пример 5. Границата при смяна на часовника е отделна нова бележка.

> R-03 Reviewer note: Има `ringerState`, повторен опит с `replacesDataSetId` и правило за Ringer без карта.

> R-04 Reviewer note: Таблицата „Кога натискане прави нов ред“ казва кое е отговорено, кой пази от двоен запис и какво връща `addPress`.

> R-05 Reviewer note: Номерът е по-големият от записания и `acceptedMapVersion`, плюс 1.

> R-06 Reviewer note: Казано е кой попълва редовете от напомнянето и от „Днес“ и какво става, ако липсват.

> R-07 Reviewer note: `contracts/` вече включва `zoneTable` и `phoneState` от К4.

> R-08 Reviewer note: `slotId` е добавен в реда на картата.

### Validation Tool Results

| Tool | Result | Interpretation |
|---|---|---|
| sensor-required-sections | pass, 21 заглавия H2, 0 бележки | Структурата е пълна. |
| sensor-upstream-coverage | pass, „no upstream“, 0 сканирани файла | Не доказва покритие на входните документи. Те са сверени на ръка. |

### Summary

Предишните осем бележки са оправени. Остава един по-голям пропуск: в U1 няма къде да се пази „тихо до“ след приета нова карта. Останалите четири бележки са дребни уточнения.
