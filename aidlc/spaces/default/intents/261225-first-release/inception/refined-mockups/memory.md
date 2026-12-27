<!-- INVARIANT: examples are single-line HTML comments so a fresh template parses to total=0 (MEMORY_EMPTY). Do NOT un-comment or split across lines. t100 guards this. -->
> This file is kept up to date automatically while the stage runs.

## Interpretations
<!-- example: 2026-05-29T10:14:32Z — chose REST over GraphQL; the consuming team only needs CRUD, revisit if subscriptions land -->

- 2026-12-26T15:50:00Z — ранната проба на тестовия телефон: три от три напомняния дойдоха със закъснение 0 сек и се чуха; „Спри звука“ и „Взех“ работят на заключен екран; повторното звънене дойде точно след 5 минути. При него екранът не светна сам: прозорецът от предишното звънене не беше затворен и Android го използва повторно. Извод за екраните и кода: след „Спри звука“ и след изтекъл опит прозорецът се затваря, а всяко звънене отваря нов. Поправката още не е пробвана на телефона.

## Deviations
- 2026-12-26T15:50:00Z — избраният начин е попълване на файла, но архитектът каза, че ще одобрява от разстояние, затова въпросите се задават в разговора.
<!-- example: 2026-05-29T10:14:32Z — skipped the optional caching layer the stage prose suggested; the dataset is small enough that it adds risk -->

## Tradeoffs
<!-- example: 2026-05-29T10:14:32Z — picked TDD over BDD this run; the team is unit-first and the domain is well-understood -->

## Open questions
<!-- example: 2026-05-29T10:14:32Z — confirm the retention window with compliance before the next stage hardens the schema -->
