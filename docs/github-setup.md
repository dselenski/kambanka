# Настройки на GitHub

Прави ги архитектът, в страницата на репото, в „Settings“. Стъпки 1 до 5 са преди първото качване на код, а стъпка 6 е след първото успешно пускане на проверките.

## Преди първото качване на код

1. **Actions → General.**
   - „Actions permissions“: избери „Allow dselenski, and select non-dselenski, actions and reusable workflows“. Отметни само „Allow actions created by GitHub“ и „Require actions to be pinned to a full-length commit SHA“.
   - „Approval for running fork pull request workflows from contributors“: избери „Require approval for all external contributors“.
   - „Workflow permissions“: избери „Read repository contents and packages permissions“. Махни отметката „Allow GitHub Actions to create and approve pull requests“.
   - Натисни „Save“ във всеки раздел.
2. **Advanced Security.**
   - Включи „Secret Protection“ и „Push protection“.
   - Включи „Dependabot alerts“. Остави „Dependabot security updates“ и „Dependabot version updates“ изключени.
3. **General → Pull Requests.** Остави само „Allow squash merging“. Махни „Allow merge commits“ и „Allow rebase merging“.
4. **Rules → Rulesets → New ruleset → New branch ruleset.**
   - Име: `main`. „Enforcement status“: „Active“. „Bypass list“ остава празен, и за теб.
   - „Target branches“: „Include default branch“.
   - Отметни „Restrict deletions“, „Block force pushes“ и „Require a pull request before merging“ с 0 одобрения.
   - Натисни „Create“.
5. Кажи на агента, че е готово. Той проверява, че правилото се вижда, и чак тогава качва.

## След първото успешно пускане

6. **Rules → Rulesets → main.** Отметни „Require status checks to pass“ и „Require branches to be up to date before merging“. Добави проверката `all-checks` и запази.

Първата заявка не се слива преди стъпка 6: дотогава GitHub не спира сливане с провалени проверки.

## Преди всяко издание

7. **Actions → Библиотеките всяка седмица → Run workflow.** GitHub сам спира седмичната проверка след 60 дни без промени в репото.
