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
