---
type: overview
title: Contributing — инструкция по дополнению wiki
description: Workflow ingest (источник -> wiki) — когда дополнять, подготовка raw, процесс, конвенции, каденс, роли, антипаттерны, чек-лист.
tags: [contributing, ingest, workflow, wiki]
updated: 2026-10-29
sources: []
---

# Инструкция по дополнению LLM Wiki данными

> Деплой: `~/.local/share/llm-wiki/wiki/contributing.md` (глобальная) или
> `<repo>/docs/wiki/contributing.md` (проектная).
> Применима одинаково в любом LLM-harness — wiki общий артефакт.
> Обзор устройства wiki — [[overview]].

---

## 1. Когда дополнять wiki

| Триггер | Что добавить | Куда |
|---------|--------------|------|
| Новая версия .NET / ABDT-пакета / библиотеки | Entity/Topic-страницу или обновить существующую | global `wiki/topics\|entities/` |
| Новая документация (MCP microsoft-learn, ABDT-исходники) | Summary + интеграция в релевантные страницы | global `wiki/topics\|entities/` |
| Новый PR / фича / endpoint / решение | Страницы features/api/decisions/domain | project `docs/wiki/<cat>/` |
| Неочевидная проблема + workaround | Gotcha-страницу | project `docs/wiki/gotchas/` |
| Устаревшая информация | Обновить/пометить страницу, обновить `updated` | соответствующая страница |

## 2. Источники и их подготовка

Источники бывают двух типов:

- **URL / MCP** (онлайн-документация Microsoft Learn, корпоративный GitLab через навык `abdt-gitlab`, Confluence) — читаются **на лету** при ingest, в `raw/` не кладутся. Цитируются ссылкой в `sources[]`.
- **Файловые** (скачанная документация, ADR, release notes, экспортированные Confluence-страницы, локальные design docs) — кладутся в `raw/<category>/`:
  - global: `~/.local/share/llm-wiki/raw/{microsoft-learn,abdt-gitlab,release-notes,assets}/`
  - project: `<repo>/docs/adr/`, design docs, meeting notes.
  - Слой `raw/` **опционален**: если все источники онлайновые, каталог может быть пустым или отсутствовать.

Дополнительно:
1. **Код как источник — не копировать** в wiki; цитировать: `src/Billing/InvoiceService.cs:42`.
2. URL — цитировать ссылкой; MCP/навык (microsoft-learn, abdt-gitlab) — запросить через инструмент.

## 3. Процесс ingest

### 3.1 Автоматически (команда)

```
/ingest-source <путь-или-URL-или-категория>
```

Команда читает источник, определяет релевантные страницы, создаёт/обновляет их,
обновляет index/log, вызывает lint. Работает из любого harness (команда зеркалирована).

### 3.2 Вручную (LLM-агент)

1. **Прочитать** источник (Read / MCP / навык abdt-gitlab).
2. **Извлечь** знания — не копировать raw, **синтезировать**: определения, правила, грабли, взаимосвязи.
3. **Создать/обновить страницу**:
   - global: `wiki/topics/<area>.md` или `wiki/entities/<name>.md` / `wiki/concepts/<name>.md`
   - project: `docs/wiki/<domain|features|api|decisions|gotchas|modules|dependencies>/<name>.md`
4. **Заполнить frontmatter** (обязательно):
   ```yaml
   ---
   type: topic | entity | concept | domain | feature | api | decision | gotcha | module | dependency | source
   title: <заголовок>
   description: <однострочное summary>
   tags: [ef-core, mapping, ...]
   updated: 2026-07-17
   sources:
     - raw/microsoft-learn/ef-core-9.md
     - src/Billing/InvoiceService.cs:42
     - https://learn.microsoft.com/...
   ---
   ```
5. **Проставить cross-ссылки** `[[entities/ef-core]]`, `[[concepts/vertical-slice]]`
   (Obsidian-совместимые). Каждая новая страница должна иметь ≥1 входящую ссылку (иначе orphan).
6. **Обновить `index.md`**: добавить/скорректировать строку с summary. index — compact routing, не дамп.
7. **Дописать `log.md`** (append-only) — компактно, бюджет журнала — 20 КБ serialized:

   - ingest — ≤ 5 строк: что/откуда/куда (+ существенные решения);
   - lint — ≤ 3 строки: вердикт + счётчики + ссылка на отчёт `docs/reports/lint-*.md` (деталей в записи не пересказывать);
   - edit — ≤ 4 строк: что и зачем, затронутые страницы.

   ```
   ## [2026-07-17] ingest | raw/microsoft-learn/ef-core-9.md -> entities/ef-core.md, topics/database.md
   ```

   Исторические записи 2026-07..2026-10 — в архиве [[log-2026-h2]] (ротация 2026-11-04,
   решение владельца); в активном журнале их не дублировать.
8. **Запустить `/lint-wiki`**: orphans, code drift, API drift, coverage gaps, contradictions, stale claims.
   Механические проверки (schema frontmatter, orphans, broken wiki-ссылки, счётчики страниц, lint freshness, page-size serialized — red → FAIL, yellow → WARN) — read-only скриптом `scripts/lint-wiki.sh` от корня wiki (bash; exit-код 1 при находках).

## 4. Конвенции

- **Один источник истины**: не дублировать сущность в нескольких страницах — выделять в entity/concept и ссылаться.
- **Compress, не copy**: 100 raw-файлов → ~15 wiki-страниц. Wiki = синтез, не архив.
- **Цитировать источники** в `sources[]` и в тексте (`src/...:NN`, `docs/adr/0003.md`, URL).
- **Без секретов**: не копировать ключи/токены/пароли из raw/кода в wiki.
- **Frontmatter обязателен** для каждой страницы (lint падает без `type/title/tags/updated`).
- **Свежесть**: при изменении источника обновить `updated:` и релевантный контент.
- **Бюджет размера страницы** (канал MCP обрезается при 20 КиБ): serialized-размер (замер — `scripts/wiki-size.sh`) — green ≤ 16 КиБ, yellow 16–18 КиБ (WARN), red > 18 КиБ (FAIL, lint); `index.md` — green ≤ 12 КиБ; `log.md` — green ≤ 20 КиБ; архивы `log-*.md` — вне гейта. При превышении: 1) дедупликация/компрессия (проза → списки, дубли → ссылки), 2) код-блоки > 15 строк — в подсраницы, 3) сплит по критерию независимых сценариев чтения (hub + дети, процедура — ниже), 4) точечный фолбэк — перевод страницы на английский (EN body, RU `description`/`tags` для лексического RU-поиска; после перевода — контрольный `wiki_search` по русскому запросу).
- **Процедура сплита страницы** (чек-лист): 1) карта секций → hub (правила/подключение/грабли) + 2–4 подсраницы по критерию независимых сценариев чтения; 2) секции переносятся с редактурой швов, код-блоки > 15 строк — в подсраницы; 3) frontmatter подсраниц (sources распределить), кросс-ссылки hub↔дети, входящие ссылки `[[...]]` развести по детям; 4) строки в index (hub + дети); 5) бамп счётчиков в AGENTS.md (и README при наличии структурных строк); 6) компактная log-запись; 7) контроль: все новые ≤ 16 КиБ, `/lint-wiki` PASS, все заголовки исходника распределены.
- **Прогрессивная структура страницы** (дисциплина автора, не гейт): суть → подключение → детали → история версий.
- **Глобальная vs проектная**: глобальная = «как вообще» (доменные стандарты); проектная = «как у нас и почему»
  (отклонения, ADR). Проектная ссылается на глобальную через `@file`/wiki-links, не дублирует.
- **Lazy-loading**: страницы тем/сущностей — **plain-text ссылки** в index, НЕ `@`/`@file`-импорты
  (иначе весь контент загрузится в контент и превысит лимит хопов). `@`/`@file` — только bootstrap: schema → index.

## 5. Каденс

| Wiki | Каденс ingest | Каденс lint |
|------|---------------|-------------|
| Глобальная | Квартально (новые .NET/ABDT) + по необходимости | Квартально |
| Проектная | Каждый PR (`/ingest-pr`) | Еженедельно (`/lint-wiki`) |

## 6. Роли

- **Человек**: курирует raw-источники, задаёт вопросы, approves изменения wiki.
- **LLM**: читает источники, синтезирует страницы, проставляет cross-ссылки, ведёт index/log, запускает lint.
- **CI**: детерминистический lint (frontmatter, orphans, drift) на каждый MR.

## 7. Антипаттерны

- ❌ Копировать raw-текст в wiki без синтеза.
- ❌ Создавать страницу без входящих ссылок (orphan).
- ❌ Хранить одну сущность в нескольких страницах.
- ❌ Менять контент без обновления `log.md`/`index.md`/frontmatter.
- ❌ Использовать `@`/`@file` для lazy-страниц (только bootstrap: schema → index).
- ❌ Дублировать глобальную wiki в проектной — ссылаться, не копировать.
- ❌ Копировать значения секретов/токенов из raw/кода в wiki.
- ❌ Страница > 16 КиБ serialized (замер `scripts/wiki-size.sh`; red > 18 КиБ ломает чтение через MCP-канал).

---

## 8. Контрольный список дополнения

- [ ] Источник помещён/определён (raw-файл, путь к коду или URL)
- [ ] Создана/обновлена страница с обязательным frontmatter
- [ ] Цитаты источников в `sources[]` и/или тексте
- [ ] Cross-ссылки `[[...]]` проставлены, входящих ссылок ≥1
- [ ] `index.md` обновлён
- [ ] `log.md` дописан (`## [YYYY-MM-DD] ingest | ...`)
- [ ] `/lint-wiki` прошёл (без новых orphans/drift/contradictions)
- [ ] (project) изменения wiki закоммичены вместе с PR
