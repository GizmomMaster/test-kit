---
description: Health-check wiki — drift, orphans, gaps, contradictions
allowedTools: [read, grep, glob, edit, write, shell]
---

<!-- BEGIN kilo-only -->
Выполни lint-проход по wiki проекта согласно schema (`.kilo/AGENTS.md`).
<!-- END kilo-only -->
<!-- BEGIN claude-only -->
Выполни lint-проход по wiki проекта согласно schema (проектный `CLAUDE.md`).
<!-- END claude-only -->

## Проверки

1. **Schema integrity** — frontmatter: type, title, tags, updated, sources (для каждой страницы)
2. **Orphan check** — страницы без входящих `[[ссылок]]`
3. **Code drift** — `.cs`-файлы новее wiki-страниц (через `git log --since`)
4. **API drift** — endpoints в коде vs `api/*.md`
5. **Coverage gaps** — features в коде без wiki-страницы
6. **Stale claims** — устаревшие утверждения, превзойдённые новыми источниками
7. **Overview drift** — overview.md не соответствует актуальной структуре проекта
8. **Broken cross-references** — `[[ссылки]]` на несуществующие страницы
9. **Lint freshness** — дней с последнего lint в `log.md`

## Формат отчёта

```markdown
# Lint Report — {DATE}

## Summary
- Pages checked: N
- Issues found: N (Critical: N, Warning: N, Info: N)

## Findings
### Critical
- ...
### Warning
- ...
### Info
- ...

## Verdict: PASS / FAIL / WARN
```

## Правила

- Не изменяй контент без подтверждения; frontmatter-ремонт разрешён
- Допиши `docs/wiki/log.md`: `## [YYYY-MM-DD] lint | <summary>`
- Страницы глобальной wiki читаются по MCP (`abdt-mcp`, тула `wiki_*`); lint клона
  глобальной — работа контрибьютора в репо `abdt.llm.wiki` (git-MR, push — человек)
<!-- BEGIN claude-only -->
- Механический lint проектной — `bash ~/.agent-pack/refs/wiki-tools/lint-wiki.sh docs/wiki/`
<!-- END claude-only -->
<!-- BEGIN kilo-only -->
- Механический lint проектной — `bash ~/.agent-pack/refs/wiki-tools/lint-wiki.sh docs/wiki/`
<!-- END kilo-only -->
- Для проектной: проверяй `docs/wiki/`
