# Матрица покрытия: YAML-схема

Референс для канонов `qa`, `solution-architect`, `spec-auditor`, `tester`, `reviewer`. Контракт матрицы для CI-джобы — wiki `concepts/test-case-coverage.md`; здесь — кто, где и когда пишет поля. Триггер чтения: перед первой записью или правкой матрицы (намерение покрытия в `test-cases.md` эпика, файл среза при выгрузке, AT-xx, факт после тестов, замена TC-xx на C-id), перед ревью матрицы.
Внимание: каталог `refs/` НЕ сканируется как агенты — этот файл не является агентом; конвенция ленивых справочников — `refs/<agent>/`.
Значения статусов и правила их вывода — wiki `concepts/test-case-coverage.md` (как применять — `~/.agent-pack/refs/qa/coverage-scale.md`).

## Где живёт

| Стадия | Файл | Что заполнено |
|---|---|---|
| 1, дизайн (qa, сессия QA) | `docs/tests/<EPIC>/test-cases.md`, раздел «Намерение покрытия» — блок `intent` | `case` (TC-xx до выгрузки), `ac`, `slices`, `level`, `planned`, `reason` |
| 1, выгрузка (qa) | `docs/tests/<KEY>/test-cases.md` каждого среза, раздел «Матрица покрытия» — блок `coverage` | C-id, `ac`, `level`, `planned`, `actual: unassessed`, `final_in` для кейса на стыке; в `intent` эпика TC-xx заменены на C-id |
| 2 (tester) | там же | факт: `actual`, `steps`, `tests`, `downgrade`, `tests[].quarantine` |

**Кто пишет факт.** Фактические поля (`actual`, `steps`, `tests`, `downgrade`, `quarantine`) на стадии 2 пишет только `tester`. Единственное исключение — `qa` при правке кейса после тестов сбрасывает `actual: unassessed` и очищает `steps` (безопасный сброс, не факт: иначе отчёт до сверки покажет устаревшее `full`).

В разделе — **ровно один** fenced-блок с языком `yaml` под заголовком раздела. Свободный текст внутри блока запрещён (только YAML-комментарии `#`). Блок обязан разбираться YAML-парсером: невалидный блок CI-отчёт не строит, а сообщает об ошибке.

## Схема

```yaml
coverage:
  key: PRJ-4812                # Jira-ключ среза; на стадии 1 до заведения подзадачи — ключ эпика
  cases:
    - case: C40214             # C-id; до выгрузки — TC-xx; не изобретать
      ac: [AC-002]             # ID критериев приёмки, которые проверяет кейс
      level: integration       # намерение: integration | unit | none
      planned: partial         # намерение стадии 1: full | partial | none | unassessed
      actual: partial          # факт стадии 2: full | partial | none | unassessed; на стадии 1 — null
      steps:
        covered: [1]           # номера шагов кейса со статусом «покрыт»
        logical: [2, 3]        # номера шагов со статусом «покрыт логически»
      tests:                   # автотесты кейса; на стадии 1 — []
        - name: Documents.Api.Tests.CreateDocumentApiTests.Create_EmptyInn_Returns400
          steps: [1]           # шаги кейса, которые проверяет тест
          origin: architect    # architect | tester | stage2-added | existing
        - name: Documents.Unit.Tests.InnValidatorTests.Validate_WrongLength_Fails
          steps: [2, 3]
          origin: tester
          quarantine: null     # тест в карантине: "<причина>, <дата>"; иначе поле не пишется
      downgrade: null          # строка-причина, если actual ниже planned; иначе null
      reason: null             # для none (и для шагов, не покрытых из-за стенда): причина с названием зависимости
      final_in: null           # кейс на стыке срезов: KEY финального среза, если этот срез не финальный; иначе поле не пишется
```

### Поля

| Поле | Обязательно | Значения и правила |
|---|---|---|
| `coverage.key` | да | Jira-ключ; агенты ключи не изобретают |
| `case` | да | `C<число>` после выгрузки, `TC-<NN>` до неё. Для REUSE/UPDATE существующего кейса — сразу его C-id |
| `ac` | да | Список ID критериев приёмки |
| `level` | да | Уровень, которым планируется покрытие: `integration`, `unit`, `none` |
| `planned` | да | Намерение стадии 1. `unassessed` — для старого кейса, покрытие которого не оценивали |
| `actual` | стадия 2 | Факт по шкале. Пока тесты не написаны — `null` |
| `steps.covered`, `steps.logical` | стадия 2 | Списки номеров шагов; пустой список — `[]`. Шаг не может быть в обоих списках |
| `tests[].name` | стадия 2 | Полное имя теста (см. ниже) |
| `tests[].steps` | стадия 2 | Шаги кейса, которые проверяет тест |
| `tests[].origin` | стадия 2 | `architect` — спроектирован в плане верификации спеки; `tester` — спроектирован tester'ом без архитектурного шага; `stage2-added` — добавлен на стадии 2 сверх плана; `existing` — старый тест, метка поставлена в этой задаче |
| `tests[].quarantine` | для теста в карантине | `"<причина>, <дата>"`; ставит `tester` по решению разработчика, строка — в `changes.md`. Шаги, которые закрывал только этот тест, — в «не покрыт», `actual` пересчитан. Тест починен — поле удаляется |
| `downgrade` | если `actual` < `planned` | Причина понижения. Та же строка выносится в `changes.md` |
| `reason` | для `none` и шагов «не покрыт» из-за стенда | Название зависимости (внешняя система, авторизация, конфиг стенда, фоновый процесс, UI, брокер смежника) |
| `final_in` | для кейса на стыке, в нефинальном срезе | KEY среза, где закрывается последний AC кейса. Статус записи считается **только по шагам этого среза**; приёмка, запись полей TestRail и полный статус — в срезе `final_in`. В финальном срезе поле не пишется |

Порядок «ниже» для `downgrade`: `full` > `partial` > `none`.

## Кейс на стыке срезов

- Ранний срез: запись с `final_in`, `tests` — тесты этого среза, `actual` и `steps` — по шагам, которые закрывает срез (`slices[].steps` в `intent` эпика). Отчёт показывает «промежуточный срез, приёмка в <KEY>» и не считает кейс в объёме ручной проверки.
- Финальный срез: запись без `final_in`; tester переносит в неё `tests` из ранних срезов (имена проверены по коду) и считает статус по **всем** шагам кейса. Тест раннего среза не найден в коде — статус по оставшимся тестам, причина — в `downgrade`.

## Намерение покрытия эпика (`intent`)

Раздел «Намерение покрытия» `docs/tests/<EPIC>/test-cases.md` — один YAML-блок, пишет `qa` в режиме «дизайн»:

```yaml
intent:
  epic: PRJ-4800               # ключ эпика из пути BRD
  cases:
    - case: TC-01              # до выгрузки; REUSE/UPDATE — сразу C-id
      ac: [AC-001]
      slices:                  # slug срезов; последний — финальный (там приёмка)
        - {slice: create-document}            # steps не указаны — все шаги кейса
      level: integration       # integration | unit | none
      planned: full            # full | partial | none | unassessed
      reason: null
    - case: TC-02
      ac: [AC-002, AC-005]
      slices:
        - {slice: create-document, steps: [1, 2]}
        - {slice: sign-document, steps: [3]}
      level: integration
      planned: full
      reason: null
```

При выгрузке `qa` переносит `ac`, `level`, `planned` в матрицу каждого среза из `slices`, добавляя `final_in` во всех срезах, кроме последнего.

## Имена тестов и метки

Правила полного имени теста (`<namespace>.<класс>.<метод>`, `[Theory]`), сверки «метка ↔ матрица» и последствий расхождения — в wiki `concepts/test-case-coverage.md` («Контракт матрицы», «Источник правды»). Операционно: переименовал тест — обнови `name` в той же правке; метку `[Trait("TestRail", "C<id>")]` несёт каждый тест из `tests` (NUnit/MSTest — эквивалент с тем же ключом); технические тесты (закрывают AC, но не шаг кейса) в матрицу не попадают и метки не несут.

## Пример раздела в `test-cases.md`

````markdown
## Матрица покрытия

```yaml
coverage:
  key: PRJ-4812
  cases:
    - case: C40213
      ac: [AC-001]
      level: integration
      planned: full
      actual: full
      steps: {covered: [1, 2], logical: []}
      tests:
        - name: Documents.Api.Tests.CreateDocumentApiTests.Create_Valid_Returns200
          steps: [1, 2]
          origin: existing
      downgrade: null
      reason: null
    - case: C40220
      ac: [AC-004]
      level: none
      planned: none
      actual: none
      steps: {covered: [], logical: []}
      tests: []
      downgrade: null
      reason: "внешняя система: проверка клиента"
```
````
