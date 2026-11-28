---
type: concept
title: Compiled queries
description: Кэширование EF Core запросов для производительности. CompiledQuery.Compile для часто используемых запросов.
tags: [ef-core, performance, compiled-queries, database]
updated: 2026-07-17
sources:
  - topics/database.md
---

# Compiled queries

Compiled queries — кэширование EF Core запросов для производительности.

## Когда использовать

- Часто выполняемые запросы в hot paths
- Когда накладные расходы на query compilation заметны

## Принципы

- EF Core автоматически кэширует скомпилированные запросы
- Явные compiled queries (`EF.CompileAsyncQuery`) — для крайних случаев
- При запросах учитывай tracking/no-tracking, IQueryable vs IEnumerable, N+1 и лишнюю материализацию

## Оптимизация запросов

- `AsNoTracking()` для read-only запросов
- Явные `Include()` или projection для избегания N+1
- Фильтруй на стороне БД (IQueryable), не материализуй раньше времени

См. также: [[entities/ef-core]], [[topics/database.md]]
