<!-- INVARIANT: examples are single-line HTML comments so a fresh template parses to total=0 (MEMORY_EMPTY). Do NOT un-comment or split across lines. t100 guards this. -->
> This file is kept up to date automatically while the stage runs.

## Interpretations
<!-- example: 2026-05-29T10:14:32Z — chose REST over GraphQL; the consuming team only needs CRUD, revisit if subscriptions land -->
- 2026-12-27T07:36:30Z — възстановено: без отделен въпрос към архитекта са избрани какво се чете преди първото отключване (ADR-008), часовете за частите от деня да са при графика (ADR-009), дневникът за грешки да е отделна част (Diagnostics) и звъненето, екранът му и връзката с телефона да са една част на Kotlin (Ringer). Влезли са в документите, одобрени от архитекта; списъкът може да не е пълен.

## Deviations
<!-- example: 2026-05-29T10:14:32Z — skipped the optional caching layer the stage prose suggested; the dataset is small enough that it adds risk -->

## Tradeoffs
<!-- example: 2026-05-29T10:14:32Z — picked TDD over BDD this run; the team is unit-first and the domain is well-understood -->

## Open questions
<!-- example: 2026-05-29T10:14:32Z — confirm the retention window with compliance before the next stage hardens the schema -->
