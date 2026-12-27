## Review

**Verdict:** NOT-READY
**Reviewer:** aidlc-architecture-reviewer-agent
**Date:** 2026-12-27T09:03:41Z
**Iteration:** 1
**Verdict Dictated:** no

### Findings

| ID | Severity | Location | Finding | Required action | Status |
|---|---|---|---|---|---|
| R-01 | Critical | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 „Какво пази Ringer“ и „Какво звъни“; К2 | След „Спри звука“ повторното звънене след 5 минути (FR1.6) се губи. Натискането `silence` събужда Dart, новата карта има `lastPressNumber`, който го включва, и Ringer го маха („После се махат ... натискания до `lastPressNumber`“). Редът в `rings` има само `plannedAt`, `at` и `windowStart`, без „тихо до“. Звъненето се смята само от „приетата карта, натисканията след нейния номер и сегашния момент“, а в таблицата с правилата няма ред за `silence`. `components.md` дава `silencedUntil` на `RingTrace`, но `ringTrace` в К5 го няма, а следите се махат след прочит. Това става при всяко натискане, щом Dart отговори. | Опишете къде живее „тихо до“, след като натискането вече е в картата: например поле в реда на картата или състояние на Ringer, което не се маха с натискането. Добавете ред за `silence` в „Какво звъни“ и пример в `contracts/`: „Спри звука“, нова карта, ново звънене след 5 минути. | New |
| R-02 | Major | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 `rings` и К2 `bootCount`, `elapsedMs` | ADR-011 казва: „За изчакването пази и времето от пускането на телефона“, за да не го мести ръчна смяна на часовника. В договора това време е само в натискането. След новата карта натискането се маха, а насроченият зависим прием има само момент `at` по часовника. Затова при поредица и интервал защитата изчезва секунди след отговора. | Кажете дали Ringer пази отправната точка (`bootCount`, `elapsedMs`) за зависимия прием след новата карта, или картата я носи. Ако защитата отпада, запишете го и поправете ADR-011 и `components.md`. | New |
| R-03 | Major | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 „При отказ“ и К11 | Прекъснато възстановяване не се оправя по описаното. К11: „Dart вижда, че номерът на Ringer е друг, и дава първата карта пак“. Но `replacesDataSetId` на старата база не се пази никъде, а Dart няма извикване, с което да пита Ringer за номера. Остава само `alwaysReturns` след отказ, а таблицата казва при `otherDataSet` само да се покаже лентата. Така телефонът може да продължи да звъни по старата карта, а всеки отговор с номера на старата база да не се записва. | Опишете повторния опит: при `otherDataSet` Dart слага `replacesDataSetId` от `acceptedDataSetId` и праща пак, и кога това е позволено. Или добавете извикване за състоянието на Ringer и пазете нужното в базата. Кажете и какво прави Ringer без приета карта (нов телефон). | New |
| R-04 | Major | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К2 „Второ натискане ... връща номера на първото“ и `addPress` | Правилото не е изпълнимо както е записано. След приета карта първото натискане е махнато и Ringer няма откъде да знае номера му; в `addPress.result` няма `alreadyAnswered`, а К10 го обещава. Не е казано и кое е „отговорен“. Ако `noAnswer` се брои, „Взех“ от „Днес“ върху прием „няма отговор“, докато редът още е в списъка, ще се изгуби (FR10.4, FR9.6). Не е казано и дали след „Отмени“ приемът приема нов отговор. | Определете кой пази от двоен запис след махането (Ringer или Intakes) и какво връща `addPress`. Кажете, че `noAnswer` и отмененият отговор не спират нов отговор от човека, и дайте примери в `contracts/`. | New |
| R-05 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 `mapVersion` и `olderVersion` | Ако Ringer приеме карта, а процесът спре, преди Dart да запише `lastMapVersion`, следващата карта ще е със същия номер и ще бъде отказана. Не е казано, че новият номер се взима от `acceptedMapVersion`. След втори отказ лентата може да не изчезне. | Запишете: при `olderVersion` следващият номер е `acceptedMapVersion` плюс 1. | New |
| R-06 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К2 `restoredRings`, К10 `undo` | Не е казано кой попълва `restoredRings` и `restoredRules`, когато новата карта вече не съдържа приема. Ringer трябва да ги задържи, докато „Отмени“ се вижда (с екранен четец е без срок, FR2.7). При „Отмени“ от „Днес“ `undo(PressNumber)` не носи редове. | Запишете кой ги пази и попълва за двата пътя и какво става, ако ги няма. | New |
| R-07 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > Contract ownership rules, папка `contracts/` | Папката покрива К1, К2, К3, К5 и К8, но не К4, макар да е граница между Dart и Kotlin. Разлика в таблицата за зоните (`zoneTable`) мести часовете на приемите и тестовете няма да я хванат. | Добавете К4 (поне `zoneTable` и `phoneState`) в `contracts/` или напишете защо не е нужно. | New |
| R-08 | Minor | aidlc/spaces/default/intents/261225-first-release/inception/contract-design/contract-summary.md > К1 `rings` и `doses` | Дозата се търси по `planVersionId` и `slotId`, но редът в `rings` няма `slotId`. Kotlin трябва да го извади от текста на ключа, а това не е записано. | Добавете `slotId` в реда или запишете, че се чете от ключа. | New |

### Validation Tool Results

| Tool | Result | Interpretation |
|---|---|---|
| sensor-required-sections | pass: true, 20 H2, findings_count 0 | Структурата на документа е наред. |
| sensor-upstream-coverage | pass: true, findings_count 0, "reason": "no upstream" | Инструментът не е проверил връзките, защото не е получил входни документи. Проверих на ръка: всяка връзка от „Къде се свързват“ има договор. |

### Summary

Връзките между частите са покрити и редът доставчик и потребител следва веригата. Основният проблем е, че състоянието, което идва от натисканията, изчезва, когато новата карта ги погълне: най-ясно при „Спри звука“.
