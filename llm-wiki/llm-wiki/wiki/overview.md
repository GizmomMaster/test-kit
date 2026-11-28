---
type: overview
title: LLM Wiki Overview
description: Что такое wiki, как устроена, как пользоваться. Wiki-level обзор (не путать с topics/overview.md).
tags: [overview, wiki, architecture]
updated: 2026-11-13
sources: []
---

# LLM Wiki Overview

## Что это

LLM Wiki — персистентная база знаний .NET/ABDT-стандартов, построенная и поддерживаемая LLM-агентом по паттерну [Karpathy LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f).

Wiki — **общий артефакт** для любого LLM-harness. Инструменты — тонкие обёртки; знание — в одном месте.

## Три слоя

| Слой | Роль | Расположение |
|------|------|--------------|
| Raw sources | Неизменяемые файловые источники (URL/MCP читаются на лету, файлы кладутся сюда). Слой опционален | `~/.local/share/llm-wiki/raw/` (опционально) |
| Wiki | LLM-генерируемые markdown-страницы (этот каталог) | `~/.local/share/llm-wiki/wiki/` |
| Schema | Конфиг (AGENTS.md): структура, конвенции, workflows | `~/.local/share/llm-wiki/AGENTS.md` |

> `raw/` опционален. Источники бывают двух типов: **URL/MCP** (онлайн-документация, корпоративный GitLab) читаются **на лету** при ingest и в `raw/` не кладутся; **файловые** (скачанная документация, ADR, release notes, экспортированные Confluence-страницы) — кладутся в `raw/<category>/`. Если все источники онлайновые, `raw/` может быть пустым или отсутствовать.

## Структура wiki/

```
wiki/
  index.md          # routing-файл (читай первым)
  log.md            # append-only журнал
  overview.md       # этот файл — wiki-level обзор
  contributing.md   # инструкция по дополнению wiki
  topics/           # доменные стандарты (24 страницы: overview, language, architecture, adapter, gateway, rest-api, code-review, banking-ru, compliance-ru, ai-sdlc, ...)
  entities/         # библиотеки и инструменты (ef-core, npgsql, xunit-v3, ...)
  concepts/         # паттерны и подходы (vertical-slice, entry-pattern, typed-results, ...)
```

## Как пользоваться

1. Читай `index.md` первым — это routing-файл со ссылками и summaries.
2. По ссылкам из index читай нужные страницы через Read (lazy-loading).
3. Не загружай все страницы сразу — только релевантные задаче.

## Три операции

- **ingest** — источник -> интеграция в wiki (см. [[contributing.md]])
- **query** — вопрос -> ответ с цитатами
- **lint** — health-check (orphans, drift, gaps, contradictions)

## Cross-references

Страницы связаны через `[[...]]`-ссылки (Obsidian-совместимые). Каждая страница имеет >=1 входящую ссылку.

## Каскад

Глобальная wiki (здесь) -> проектная wiki (`<repo>/docs/wiki/`). Проектная ссылается на глобальную, не дублирует. Глобальная = «как вообще»; проектная = «как у нас и почему».

См. также: [[topics/overview.md]]
