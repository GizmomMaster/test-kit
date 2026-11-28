# test-kit

Рабочий репозиторий изменений AI SDLC: OpenSpec-изменения (`openspec/`) и презентации (`presentation/`).

## Подмодули

| Путь | Репозиторий |
|------|-------------|
| `agent-pack/agent-pack` | abdt.llm.agentpack — агенты, refs, скиллы |
| `llm-wiki/llm-wiki` | abdt.llm.wiki — стандарты (wiki) |

Клонирование вместе с подмодулями:

```bash
git clone --recurse-submodules <url test-kit>
# или в уже склонированном
git submodule update --init
```

Пути двойные намеренно: установленный пак (`~/.agent-pack/refs`, `~/.agent-pack/skills`)
ссылается на `agent-pack/agent-pack`, не перемещать.
