---
description: Bootstrap проектной wiki (каркас + первый ingest)
allowedTools: [read, grep, glob, edit, write, shell]
---

Создай каркас проектной wiki для текущего репозитория.

## Шаги

- Создай директории `docs/wiki/` с подкаталогами:
  - `domain/`, `decisions/`, `features/`, `api/`, `modules/`, `gotchas/`, `onboarding/`, `dependencies/`, `sources/`

- Создай `docs/wiki/index.md` — routing-файл (пока пустой каркас с frontmatter):
   ```yaml
   ---
   type: index
   title: Project Wiki Index
   description: Routing-файл проектной wiki
   tags: [index, routing]
   updated: YYYY-MM-DD
   sources: []
   ---
   ```

- Создай `docs/wiki/log.md` — append-only журнал:
   ```yaml
   ---
   type: log
   title: Project Wiki Change Log
   description: Append-only журнал изменений
   tags: [log, audit]
   updated: YYYY-MM-DD
   sources: []
   ---
   ```

- Создай `docs/wiki/overview.md` — прочитай `.sln`, `.csproj`, `Program.cs`, `README.md` и синтезируй overview:
   - Что делает проект, стек, архитектура
   - Frontmatter: type=overview, title, description, tags, updated, sources

<!-- BEGIN kilo-only -->
- Создай или обнови `.kilo/AGENTS.md` — проектная schema: заголовок-ссылка на
   `~/.agent-pack/refs/wiki-schema.md` (schema формата wiki из пака; актуальная схема
   корпуса — MCP `wiki_read("AGENTS.md")`) + routing на `docs/wiki/index.md` как точку
   входа проектной wiki. Схема хранит: frontmatter-контракт (type-enum, title,
   description, tags, updated, sources), cross-ссылки `[[...]]`, workflows
   ingest/query/lint, каскад приоритетов (код-факты > wiki > догадки).
- Создай или обнови `CLAUDE.md` — тонкая обёртка: `@.kilo/AGENTS.md`
<!-- END kilo-only -->
<!-- BEGIN claude-only -->
- Создай или обнови `CLAUDE.md` — тонкая обёртка: `@~/.agent-pack/refs/wiki-schema.md` (schema формата wiki из пака) + routing на `docs/wiki/index.md` как точку входа проектной wiki
<!-- END claude-only -->

- Допиши `docs/wiki/log.md`: `## [YYYY-MM-DD] init | Bootstrap project wiki`

## Каскад

Проектная wiki ссылается на глобальную, не дублирует.
Глобальная = «как вообще»; проектная = «как у нас и почему».
Глобальная wiki читается по MCP (`abdt-mcp`, тула `wiki_*`); запись в глобальную —
только git-MR репо `abdt.llm.wiki` (контрибьюторы; локальный коммит по явному
разрешению человека, push/MR — человек).
<!-- BEGIN claude-only -->
Механические проверки проектной — `bash ~/.agent-pack/refs/wiki-tools/lint-wiki.sh docs/wiki/`.
<!-- END claude-only -->
<!-- BEGIN kilo-only -->
Механические проверки проектной — `bash ~/.agent-pack/refs/wiki-tools/lint-wiki.sh docs/wiki/`.
<!-- END kilo-only -->
