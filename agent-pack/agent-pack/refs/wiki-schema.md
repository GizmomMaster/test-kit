# LLM Wiki — схема формата (мандатный справочник)

> ВЕНДОРЕНАЯ КОПИЯ (agent-pack refs). Источник: репо `abdt.llm.wiki`, корневой
> `AGENTS.md`, коммит-срез 5e51174 (2026-10-29). Скопировано 2026-10-30.
> Sync-политика: канон формата — репо wiki; актуальная схема корпуса всегда
> читается по MCP — `wiki_read("AGENTS.md")`. При изменении schema в репо wiki —
> синхронизировать эту копию тем же изменением (plan.md, правка 16).

Схема хранит структуру, конвенции и workflows LLM Wiki — живого, компаундинг-артефакта
стандартов разработки .NET, применяемых ко всем нашим проектам по умолчанию.
Паттерн: [Karpathy LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f).

Глобальная wiki (стандарты домена) читается **MCP-тулами `abdt-mcp`**: `wiki_index` (routing)
→ `wiki_read("wiki/topics/<имя>.md")` (страница) → `wiki_search`/`wiki_list` (поиск/выборка).
Проектная wiki (`docs/wiki/`) — файлы репозитория, инструментами чтения/записи проекта.

## Назначение

Wiki хранит стандарты, применяемые ко всем нашим проектам по умолчанию: .NET-стек,
архитектура, тесты, CI/CD, библиотеки. Стандарт действует без предварительной
идентификации проекта; отклонения фиксируются фактами из файлов проекта.
Агент читает `wiki_index` первым (routing), затем нужные страницы (lazy-loading).

## Три слоя

| Слой | Роль | Расположение |
|------|------|--------------|
| Raw sources | Неизменяемые источники; URL/MCP читаются на лету; слой опционален | клон контрибьютора `raw/` (опционально) |
| Wiki | LLM-генерируемые markdown-страницы | корпус MCP / `docs/wiki/` проекта |
| Schema | Этот файл — структура, конвенции, workflows | refs-копия / MCP `AGENTS.md` |

> Только файловые источники (скачанная документация, ADR, release notes, экспорты)
> кладутся в `raw/<category>/`; онлайновые (Microsoft Learn, корпоративный GitLab,
> Confluence) читаются на лету и в raw не попадают.

## Структура wiki/

```
wiki/
  index.md          # routing-файл (читай первым: wiki_index)
  log.md            # append-only журнал изменений
  overview.md       # wiki-level обзор
  contributing.md   # инструкция по дополнению wiki
  topics/           # доменные стандарты
  entities/         # библиотеки и инструменты
  concepts/         # паттерны и подходы
```

Проектная wiki (`docs/wiki/`): `index.md`, `log.md`, `overview.md` + подкаталоги
`domain/`, `decisions/`, `features/`, `api/`, `modules/`, `gotchas/`, `onboarding/`,
`dependencies/`, `sources/`.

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
  - raw/category/source.md (файловые источники; URL/MCP цитируются ссылкой)
  - src/Path/File.cs:NN
  - https://...
---
```

Глобальные типы — `topic`/`entity`/`concept`; проектные — `domain`/`feature`/`api`/
`decision`/`gotcha`/`module`/`dependency`/`source`; служебные — `index`/`log`/`overview`.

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

1. Прочитать источник (Read / MCP microsoft-learn / навык abdt-gitlab)
2. Синтезировать знания (не копировать raw)
3. Создать/обновить страницу с frontmatter
4. Проставить cross-ссылки `[[...]]`
5. Обновить `index.md`
6. Дописать `log.md`: `## [YYYY-MM-DD] ingest | source -> pages`
7. Запустить `/lint-wiki`

Подробно: `wiki_read("wiki/contributing.md")` (глобальная) или `docs/wiki/` проекта.

### query (вопрос -> ответ)

1. Читай `wiki_index`
2. По ссылкам читай релевантные страницы (`wiki_read`)
3. Если ответа нет в wiki — проверь код проекта (.csproj, Directory.Packages.props)
4. Если ответа нет в wiki и коде — используй MCP microsoft-learn (fallback)
5. Ответь с цитатами на источники

> **Wiki имеет приоритет над MCP.** MCP — fallback, не первичный источник.

### lint (health-check)

Проверки: schema integrity (frontmatter), orphan pages, code drift, API drift,
coverage gaps, contradictions, stale claims, lint freshness.
Механический тул: `bash ~/.agent-pack/refs/wiki-tools/lint-wiki.sh <корень-wiki>`.

## Приоритет правил

Правила загружаются каскадно: глобальная wiki -> project-level `CLAUDE.md` ->
project rules/sections. Project-level дополняет и переопределяет глобальные.

## Запреты

- **Git: изменение remote — только человек.** Локальные git-операции разрешены;
  `commit` — по явному разрешению человека; push/MR — строгий запрет (агент готовит
  текст и команду, выполняет человек)
- **Без секретов** в wiki
- **Не дублировать** — проектная wiki ссылается на глобальную
- **`@`/`@file`** — только для bootstrap (schema -> index); lazy-страницы — plain-text ссылки
- **Python запрещён** — все скрипты на PowerShell/Bash

## Каденс

| Wiki | Ingest | Lint |
|------|--------|------|
| Глобальная | Квартально + по необходимости | Квартально |
| Проектная | Каждый PR (`/ingest-pr`) | Еженедельно (`/lint-wiki`) |
