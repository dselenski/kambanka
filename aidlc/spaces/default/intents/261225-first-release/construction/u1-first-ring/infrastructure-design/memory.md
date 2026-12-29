<!-- INVARIANT: examples are single-line HTML comments so a fresh template parses to total=0 (MEMORY_EMPTY). Do NOT un-comment or split across lines. t100 guards this. -->
> This file is kept up to date automatically while the stage runs.

## Interpretations
<!-- example: 2026-05-29T10:14:32Z — chose REST over GraphQL; the consuming team only needs CRUD, revisit if subscriptions land -->

- 2026-12-27T16:45:00Z — решено без въпрос, казва се при одобрението: известните уязвимости се проверяват в OSV.dev (пращат се само имена и версии на публични библиотеки), а Dependabot само предупреждава; задължителна в GitHub е една обща проверка `all-checks`; дългите проби са след сливане; провален тест не се повтаря сам; срокове 15, 40 и 120 минути; номер за Android `ГГММДДNN`; скриптът пази последните три пробни файла.
- 2026-12-27T16:45:00Z — от NFR Design остават за кода четири бележки от преглед 2: как събуждането разбира, че трябва да звъни веднага (BR4.6), и причина за `LOCKED_BOOT_COMPLETED` (Major); нов процес губи неизпълнените причини за Dart; проверката на бутон със стар номер на картата; кой чете и пише пробната заявка. Решават се в плана за кода.
- 2026-12-27T16:49:02Z — решено без въпрос, след преглед 1: всяка известна уязвимост спира сливането, освен при изключение от архитекта до 30 дни; проверката е и всяка седмица; OSV.dev вместо Dependabot уточнява `security-design.md` и чака одобрение; само стъпки, създадени от GitHub; `N` се дава от лаптопа; преди одобрение на част скриптът за пробите се пуска с момент `част`.
- 2026-12-27T16:52:17Z — вторият преглед е READY; шест отворени бележки за плана на кода: пробите със спиране на процеса след всяка стъпка, кратките разговори и причините от К3 нямат работа и срок (Major); „бързи“ да върви и в `main`; тестов код за обратните проби на копирането и чуждото приложение; откъде се четат измерените времена; `docs/schedule-cases.md` да се брои за код; GitHub спира седмичната проверка след 60 дни без дейност.

## Deviations
<!-- example: 2026-05-29T10:14:32Z — skipped the optional caching layer the stage prose suggested; the dataset is small enough that it adds risk -->

## Tradeoffs
<!-- example: 2026-05-29T10:14:32Z — picked TDD over BDD this run; the team is unit-first and the domain is well-understood -->

## Open questions
<!-- example: 2026-05-29T10:14:32Z — confirm the retention window with compliance before the next stage hardens the schema -->
- 2026-12-28T22:10:01Z — решено без въпрос: описанието на проверките е изравнено с това, което GitHub вече пуска (групите в емулатора, сроковете, спиране след стъпка, компилацията с позволено копиране, SwiftShader); docs/schedule-cases.md се брои за код от U2
