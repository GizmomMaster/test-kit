---
type: concept
title: TimeProvider
description: Абстракция времени для тестируемости. TimeProvider.System для production, мокабельный для тестов.
tags: [time-provider, testing, time, abstraction]
updated: 2026-07-17
sources:
  - topics/workflow.md
  - topics/database.md
---

# TimeProvider

`TimeProvider` — абстракция времени для тестируемости.

## Принципы

- Не используй `DateTime.Now` / `DateTime.UtcNow` напрямую — используй `TimeProvider.GetUtcNow()`
- `TimeProvider.System` — production
- Мокабельный `TimeProvider` через DI — для тестов

## Связь с NodaTime

ABDT-проекты используют NodaTime для работы с временными типами PostgreSQL. `TimeProvider` обеспечивает абстракцию для тестируемости, а NodaTime — корректные типы для маппинга на БД.

См. также: [[entities/nodatime]], [[topics/workflow.md]], [[topics/database.md]]
