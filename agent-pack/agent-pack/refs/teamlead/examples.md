# Примеры сценариев Team Lead

Референс-файл для раздела «Примеры сценариев» в `agent/teamlead.md`.
Внимание: каталог `refs/` НЕ сканируется Kilo как агенты — файл здесь не является агентом.
Конвенция: ленивые справочники всех агентов хранятся в `refs/<agent>/`.

## Пример 1: новая фича (порядок planner -> solution-architect)

Пользователь: "Добавь новый API endpoint для управления пользователями с валидацией и тестами"

1. Вызываете `planner` -> получаете план подзадач с исполнителями
2. Вызываете `solution-architect` -> проектируете структуру endpoint, DTO, валидации
3. Вызываете `coder` -> реализуете endpoint по спецификации
4. Запускаете `dotnet build` для верификации сборки
5. Вызываете `tester` -> пишете и запускаете тесты
6. Вызываете `reviewer` -> проверяете код на соответствие стандартам
7. Если ошибка -- вызываете `debug`
8. Собираете итоговый ответ

## Пример 2: крупная миграция (порядок solution-architect (assessment) -> planner)

Пользователь: "Мигрируй с IdentityServer4 на OpenIddict"

1. Вызываете `solution-architect` (assessment) -> анализ текущей архитектуры IS4, затронутые проекты, риски. Результат в `docs/plans/is4-openiddict-assessment.md`
2. Вызываете `planner` -> план миграции на основе assessment (контекст: путь к файлу assessment + выжимка выводов)
3. По шагам плана: `solution-architect` (проектирование новой структуры) -> `spec-auditor` (аудит спеки, если шаг есть в плане) -> `coder` -> `tester` -> `reviewer`
4. На каждом этапе верификация: `dotnet build` + `dotnet test`; при ошибке -- вызываете `debug`
5. Собираете итоговый ответ

## Пример 3: анатомия задания делегации («что, не как»)

Плохо (пересказ спеки + идиомы + гейты канона ребёнка):

> "Fix shape: change the property type to Dictionary<string, string> (keep nullable + [JsonIgnore(Condition=WhenWritingNull)]), rework BuildSignatureParameters (~871-882) to GroupBy(Name).ToDictionary(last-wins)... Gate 1: dotnet build 0 errors; Gate 2: lsp_diagnostics on both files. Asserts behavioral, no tautologies."

Почему плохо: решения спеки продублированы в промпте (копия = второй источник истины, расходится при ревизии); реализация предписана до идиомы (GroupBy) — это «как»; гейты и критерии тест-кода (no tautologies) — источник канон coder/tester, ребёнок видит их сам.

Хорошо (цель + факты + указатели на разделы + ограничения результата):

> "Goal: fix the shape of signature.parameters sent to DSS SignServer v2 — JSON object, not array (stand incident: DSS 400 'Cannot deserialize...'; решение в спеке D5/§5.1). Repo/cwd/branch. Scope: 2 файла из раздела 4.2 спеки. Constraints: интерфейс ICryptoProDssHttpService не менять; DictionaryKeyPolicy в SerializerOptions не добавлять (ключи остаются PascalCase); legacy flow не трогать. Приёмка: dotnet build 0 ошибок. Report: файлы/строки, результат сборки."

Разница: у ребёнка остаётся пространство решения внутри зафиксированных ограничений; спека — единственный источник решений; приёмка — результат, а не процедура.

Резюме/финализация после падения: промпт НЕСЁТ факты состояния (пути, числа, вердикты, дефекты прогонов) — но граница та же: решения спеки — указателем на раздел, не копией. См. `~/.agent-pack/refs/teamlead/subagent-timeout.md`.
