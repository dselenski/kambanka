<!-- INVARIANT: examples are single-line HTML comments so a fresh template parses to total=0 (MEMORY_EMPTY). Do NOT un-comment or split across lines. t100 guards this. -->
> This file is kept up to date automatically while the stage runs.

## Interpretations
<!-- example: 2026-05-29T10:14:32Z — chose REST over GraphQL; the consuming team only needs CRUD, revisit if subscriptions land -->
- 2026-12-27T10:07:13Z — без въпрос към архитекта: симулацията е поне 12 поредни напомняния, половината с приложение, отбелязано като отдавна неползвано; преди всяко процесът се спира и телефонът влиза в дълбок сън. Телефонът е свързан през Wi-Fi, за да е без зарядно.
- 2026-12-27T10:07:13Z — без въпрос към архитекта: ПТ10.6 и ПТ14.1 възстановяват архив с измислени лекарства, защото средството за пробни напомняния го няма в подписаната версия.
- 2026-12-27T10:07:13Z — без въпрос към архитекта: в ПТ7.7 („Взех“ до 30 секунди) може да участва вторият човек от пробата на графика, защото не е виждал напомнянето.

## Deviations
<!-- example: 2026-05-29T10:14:32Z — skipped the optional caching layer the stage prose suggested; the dataset is small enough that it adds risk -->
- 2026-12-27T10:07:13Z — няма точкуване по формула: частите са верига с един възможен ред. Казано е в потвърденото обобщение.
- 2026-12-27T10:07:13Z — в таблиците за проследяване липсваха FR4.6 и FR5.9, а в тази на изискванията и FR5.7, FR5.8 и FR15.7. Добавени са, без промяна в самите изисквания.

## Tradeoffs
<!-- example: 2026-05-29T10:14:32Z — picked TDD over BDD this run; the team is unit-first and the domain is well-understood -->
- 2026-12-27T10:07:13Z — архитектът избра симулация вместо 3 и 7 дни чакане: отговорът идва още в U1, но собственият пестител на батерия на Honor може да се прояви чак при ранната употреба.
- 2026-12-27T10:07:13Z — без въпрос към архитекта: страницата за пробата стои в `refined-mockups/` до рисунките и мери време само като ориентир.

## Open questions
<!-- example: 2026-05-29T10:14:32Z — confirm the retention window with compliance before the next stage hardens the schema -->
- 2026-12-27T10:07:13Z — никъде не пише в каква мярка е дозата, когато за лекарството не е избрана форма. В страницата за пробата е „брой“. Решава се във Functional Design на U5 и U6.
- 2026-12-27T10:07:13Z — командата, която пуска всички проверки, се избира в U1, когато има код.
