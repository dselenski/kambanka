<!-- INVARIANT: examples are single-line HTML comments so a fresh template parses to total=0 (MEMORY_EMPTY). Do NOT un-comment or split across lines. t100 guards this. -->
> This file is kept up to date automatically while the stage runs.

## Interpretations
<!-- example: 2026-05-29T10:14:32Z — chose REST over GraphQL; the consuming team only needs CRUD, revisit if subscriptions land -->

- 2026-12-27T17:05:00Z — решено без въпрос, показва се с плана: приемните тестове се одобряват като таблица в `unit-test-instructions.md`, пише ги един агент, а кода друг; отпечатъците им са в `contracts/approved.txt`; номер на приложението `io.github.dselenski.kambanka`; белегът „звъни веднага“ и неизпълнените причини са във файл `RingerWake`; натискането се записва, без да се чете картата; `stopAfter` в `testRings` спира процеса след точна стъпка; истинското чакане по 10 минути е в дългите проби след сливане.

## Deviations
<!-- example: 2026-05-29T10:14:32Z — skipped the optional caching layer the stage prose suggested; the dataset is small enough that it adds risk -->

## Tradeoffs
<!-- example: 2026-05-29T10:14:32Z — picked TDD over BDD this run; the team is unit-first and the domain is well-understood -->

## Open questions
<!-- example: 2026-05-29T10:14:32Z — confirm the retention window with compliance before the next stage hardens the schema -->
