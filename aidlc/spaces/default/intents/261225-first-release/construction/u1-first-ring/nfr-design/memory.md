<!-- INVARIANT: examples are single-line HTML comments so a fresh template parses to total=0 (MEMORY_EMPTY). Do NOT un-comment or split across lines. t100 guards this. -->
> This file is kept up to date automatically while the stage runs.

## Interpretations
<!-- example: 2026-05-29T10:14:32Z — chose REST over GraphQL; the consuming team only needs CRUD, revisit if subscriptions land -->

- 2026-12-27T15:57:21Z — решено без въпрос, казва се в обобщението: услугата за звука е от вид `systemExempted`, защото Android 17 пуска звук на заден план само от услуга, а правото за точен час я освобождава от останалите условия; без точен час услуга не може да тръгне и звъни известие със звук за будилник.
- 2026-12-27T15:57:21Z — решено без въпрос, казва се в обобщението: действителният момент в следата се взима след тръгнал звук; `testRings` връща очакваните приеми; пробният файл е в защитената памет и се изчиства с нова проба.

- 2026-12-27T16:05:00Z — решено без въпрос: рестарт, обновяване и часовник само насрочват точен час, за да има един път към звука; всички събуждания са със `setAlarmClock()`, защото другият начин може да чака 15 минути; на Android 12 има неточен пазач, защото отнемането на разрешението трие точните часове без съобщение.
- 2026-12-27T16:05:00Z — решено без въпрос: `testRings` отказва, докато предишно пробно име чака; пробните команди искат `android.permission.DUMP`; докосване под друго приложение не се отказва.
- 2026-12-27T16:14:19Z — решено без въпрос, след преглед 1: краят на разговора се познава по режима на звука, без разрешение за телефона, и услугата го чака най-много до границата; Dart без звънене се буди с точен час след 1 секунда, а без разрешение за точен час с еднократна задача на Android; докато работи само Dart, има тихо известие „Камбанка подготвя напомнянията.“; картата се пише настрани, за да не чака натискането.
- 2026-12-27T16:14:19Z — за одобрение от архитекта с частта: К5 (кодове `wakeTimeout`, `wakeFailed`, `pressFailed`, поле `occurredAt`, празни `attempt` и `plannedAt` при тях), К3 (причината остава до `done`), К14 (номер на заявката); уточнение на ADR-012 за неточния пазач на Android 12.

## Deviations
<!-- example: 2026-05-29T10:14:32Z — skipped the optional caching layer the stage prose suggested; the dataset is small enough that it adds risk -->

## Tradeoffs
<!-- example: 2026-05-29T10:14:32Z — picked TDD over BDD this run; the team is unit-first and the domain is well-understood -->

## Open questions
<!-- example: 2026-05-29T10:14:32Z — confirm the retention window with compliance before the next stage hardens the schema -->
- 2026-12-28T22:10:01Z — решено без въпрос: преди третата рецензия дизайнът е изравнен с договорите и кода (белегът „звъни веднага“, причините за Dart във файл, проверката на бутона, пътят на пробната заявка, OSV.dev вместо Dependabot); поведение не е сменяно
