# test-kit

Рабочий репозиторий изменений AI SDLC: OpenSpec-изменения (`openspec/`) и презентации (`presentation/`).

## Состав

| Путь | Что это |
|------|---------|
| `agent-pack/agent-pack` | копия abdt.llm.agentpack — агенты, refs, скиллы |
| `llm-wiki/llm-wiki` | копия abdt.llm.wiki — стандарты (wiki) |

Обе папки — обычная часть репозитория (снимок от 2026-11-28, после merge
`feature/testrail-autotest-coverage`), не подмодули. Исходные репозитории в GitLab
живут отдельно: правки, сделанные здесь, туда автоматически не попадают.

Пути двойные намеренно: установленный пак (`~/.agent-pack/refs`, `~/.agent-pack/skills`)
ссылается на `agent-pack/agent-pack`, не перемещать.

## Изменение `testrail-autotest-coverage`: где что лежит

Отдельного патча нет — правки внесены прямо в файлы `agent-pack/agent-pack` и
`llm-wiki/llm-wiki`. Основная часть (задачи 2–7) пришла одним снимком в коммите
`bc78638`, задачи 9.x — отдельными коммитами после него. Группа 10 (дизайн кейсов в сессии QA, файлы срезов
`docs/tests/<KEY>/test-cases.md`, `final_in` для кейса на стыке срезов) и группа 11 (норма покрытия в wiki
`concepts/test-case-coverage.md`, повтор и карантин нестабильных тестов, операции TestRail вместо имён
скриптов) — по итогам ревью плана.

### План (что и зачем менять)

`openspec/changes/testrail-autotest-coverage/`:

| Файл | Что внутри |
|------|-----------|
| `proposal.md` | зачем изменение и что в него входит |
| `design.md` | принятые решения (D1…D31) |
| `specs/` | требования: `test-coverage-scale`, `coverage-planning`, `autotest-traceability`, `coverage-aware-acceptance`, `qa-coverage-report` |
| `tasks.md` | пошаговый список: какой файл трогать и как проверить |

### Правки в agent-pack (`agent-pack/agent-pack/`)

| Что | Файлы |
|-----|-------|
| Новые референсы | `refs/qa/coverage-scale.md`, `refs/qa/coverage-matrix.md`, `refs/qa/testrail-coverage.md`, `refs/planner/coverage-intent.md`, `refs/analyst/review-handoff.md`, `refs/tester/coverage.md` |
| Дополненные референсы | `refs/qa/modes.md`, `refs/qa/testrail-format.md` |
| Агенты | `canon/` — analyst, qa, planner, tester, reviewer, coder, spec-auditor, solution-architect, teamlead; `canon/commands/task-start.md` |
| Изменённые референсы (группы 10–11) | `refs/qa/coverage-scale.md` (теперь — указатель на wiki и примеры), `refs/analyst/brd-template.md`, `refs/planner/aibars.md` |
| Скилл TestRail | `skills/testrail-api/scripts/add_section.sh`, `skills/testrail-api/SKILL.md` |
| Генерируемое | `dist/`, `dist-manifest.sha256` — руками не править, пересобирать `pwsh scripts/generate.ps1`; `canon/baseline.json` — правится вместе с телом агента (тело не растёт) |

### Правки в llm-wiki (`llm-wiki/llm-wiki/wiki/`)

`concepts/test-case-coverage.md` (норма покрытия — одно место правды), `topics/testing.md`,
`topics/testing-stack.md`, `topics/ai-sdlc.md`, `topics/ai-sdlc-contracts.md`, `contributing.md`,
`index.md`, `log.md`.

### Что осталось

Незакрытые задачи — в `tasks.md` (отмечены `- [ ]`), прогресс: `openspec list`.
