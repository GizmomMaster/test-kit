# LLM Wiki — Schema (AGENTS.md)

> Schema-документ для LLM-harness (точка входа — `CLAUDE.md`).
> Wiki — живой, компаундинг-артефакт стандартов разработки .NET, применяемых ко всем нашим проектам по умолчанию.
> Паттерн: [Karpathy LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f).

@wiki/index.md

## Назначение

Wiki хранит стандарты, применяемые ко всем нашим проектам по умолчанию: .NET-стек, архитектура, тесты, CI/CD, библиотеки. Стандарт действует без предварительной идентификации проекта; отклонения фиксируются фактами из файлов проекта (см. `wiki/topics/overview.md`, секция «Базовый стандарт»). Агент читает `index.md` первым (routing), затем нужные страницы через Read (lazy-loading).

## Три слоя

| Слой | Роль | Расположение |
|------|------|--------------|
| Raw sources | Неизменяемые файловые источники. URL/MCP читаются на лету, файлы кладутся сюда. Слой опционален | `~/.local/share/llm-wiki/raw/` (опционально) |
| Wiki | LLM-генерируемые markdown-страницы | `~/.local/share/llm-wiki/wiki/` |
| Schema | Этот файл — структура, конвенции, workflows | `~/.local/share/llm-wiki/AGENTS.md` |

> `raw/` опционален: онлайновые источники (Microsoft Learn, корпоративный GitLab, Confluence) читаются на лету и не требуют файлов в `raw/`. Только файловые источники (скачанная документация, ADR, release notes, экспорты) кладутся в `raw/<category>/`. Если все источники онлайновые — `raw/` пуст или отсутствует.

## Структура wiki/

```
wiki/
  index.md          # routing-файл (читай первым)
  log.md            # append-only журнал изменений
  overview.md       # wiki-level обзор
  contributing.md   # инструкция по дополнению wiki
  topics/           # доменные стандарты (24 страницы)
  entities/         # библиотеки и инструменты (38 страниц)
  concepts/         # паттерны и подходы (22 страницы)
```

## Конвенции страниц

### YAML frontmatter (обязательно для каждой страницы)

```yaml
---
type: topic | entity | concept | domain | feature | api | decision | gotcha | module | dependency | source | index | log | overview
title: <заголовок>
description: <однострочное summary>
tags: [tag1, tag2, ...]
updated: YYYY-MM-DD
sources:
  - raw/category/source.md (файловые источники; URL/MCP цитируются ссылкой, не кладутся в raw/)
  - src/Path/File.cs:NN
  - https://...
---
```

### Cross-ссылки

- `[[entities/ef-core]]`, `[[concepts/vertical-slice]]` — Obsidian-совместимые wiki-links
- Каждая страница должна иметь >=1 входящую ссылку (иначе orphan)
- Plain-text ссылки в index (не `@`/`@file`-импорты для lazy-страниц)

### Цитирование источников

- Код: `src/Billing/InvoiceService.cs:42` (не копировать raw)
- ADR: `docs/adr/0003.md`
- URL: прямая ссылка
- **Без секретов**: не копировать ключи/токены/пароли из raw/кода в wiki

## Workflows

### ingest (источник -> wiki)

1. Прочитать источник (Read / MCP / навык abdt-gitlab)
2. Синтезировать знания (не копировать raw)
3. Создать/обновить страницу с frontmatter
4. Проставить cross-ссылки `[[...]]`
5. Обновить `index.md`
6. Дописать `log.md`: `## [YYYY-MM-DD] ingest | source -> pages`
7. Запустить `/lint-wiki`

Подробно: `wiki/contributing.md`

### query (вопрос -> ответ)

1. Читай `index.md`
2. По ссылкам читай релевантные страницы
3. Если ответа нет в wiki — проверь код проекта (.csproj, Directory.Packages.props)
4. Если ответа нет в wiki и коде — используй MCP microsoft-learn (fallback)
5. Ответь с цитатами на источники

> **Wiki имеет приоритет над MCP.** MCP — fallback, не первичный источник.

### lint (health-check)

Проверки: schema integrity (frontmatter), orphan pages, code drift, API drift, coverage gaps, contradictions, stale claims, lint freshness.
Команда: `/lint-wiki`.

## Приоритет правил

Правила загружаются каскадно: глобальная wiki -> project-level `CLAUDE.md` -> project rules/sections/.
Project-level дополняет и переопределяет глобальные.

## Bootstrap

| Инструмент | Точка входа | Цепочка |
|------------|-------------|---------|
| Claude | `~/.claude/CLAUDE.md` -> `@` этот schema | schema -> `@wiki/index.md` -> Read страниц |

`~` раскрывается в общий путь `~/.local/share/llm-wiki/...`. В Claude первый внешний `@`-импорт требует одноразового одобрения.

## Команды

| Команда | Назначение |
|---------|-----------|
| `/ingest-source` | Ингестировать raw-источник в wiki |
| `/ingest-pr` | Ингестировать PR в project wiki |
| `/lint-wiki` | Health-check wiki |
| `/init-wiki` | Bootstrap проектной wiki |

## Запреты

- **Python запрещён** — все скрипты на PowerShell/Bash
- **Git: изменение remote — только человек.** Локальные git-операции разрешены (создание/переключение веток, checkout/switch, pull/fetch, stash, точечный `git add`, read-only инспекция `status`/`log`/`diff`); `git commit` — только по явному разрешению человека; `push` (любой), force-push, MR, правка/удаление remote-веток и тегов — строгий запрет
- **Без секретов** в wiki
- **Не дублировать** — проектная wiki ссылается на глобальную
- **`@`/`@file`** — только для bootstrap (schema -> index); lazy-страницы — plain-text ссылки

## Каденс

| Wiki | Ingest | Lint |
|------|--------|------|
| Глобальная | Квартально + по необходимости | Квартально |
| Проектная | Каждый PR (`/ingest-pr`) | Еженедельно (`/lint-wiki`) |
