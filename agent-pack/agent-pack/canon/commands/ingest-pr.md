---
description: Ингестировать PR в wiki
allowedTools: [read, grep, glob, edit, write, shell]
---

<!-- BEGIN kilo-only -->
Прочитай изменения из PR (git diff) и обнови `docs/wiki/` согласно schema (`.kilo/AGENTS.md`).
<!-- END kilo-only -->
<!-- BEGIN claude-only -->
Прочитай изменения из PR (git diff) и обнови `docs/wiki/` согласно schema (проектный `CLAUDE.md`).
<!-- END claude-only -->

## Шаги

1. Получи изменения: `git diff --name-only` и `git diff` для содержимого
2. Определи затронутые области: features, domain, api, decisions, gotchas
3. Создай/обнови страницы в `docs/wiki/`:
   - `features/` — для новых/изменённых фич
   - `domain/` — для изменений в доменных сущностях
   - `api/` — для изменений в endpoints
   - `decisions/` — для архитектурных решений
   - `gotchas/` — для неочевидных проблем и workarounds
4. Соблюдай ingest-инструкцию:
   - Frontmatter (type, title, description, tags, updated, sources)
   - Cross-ссылки `[[...]]`, каждая страница — >=1 входящая ссылка
   - Цитаты кода: `src/...cs:NN` (не копировать raw)
   - Без секретов
5. Обнови `docs/wiki/index.md` — добавь/скорректируй строки
6. Допиши `docs/wiki/log.md`: `## [YYYY-MM-DD] ingest | PR -> <pages>`
7. Запусти `/lint-wiki` для проверки

## Источник

PR = git diff. Код = raw source, цитируй по пути, не копируй.
