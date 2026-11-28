---
type: entity
title: NodaTime
description: Временные типы для PostgreSQL (LocalDateTime, Instant, OffsetDateTime). Замена DateTime в доменной модели.
tags: [nodatime, time, postgresql, domain-model]
updated: 2026-07-17
sources:
  - topics/database.md
  - topics/abdt.md
  - topics/workflow.md
---

# NodaTime

NodaTime — библиотека для работы с временными типами. ABDT-проекты используют NodaTime для маппинга на PostgreSQL типы.

## Использование

```csharp
options.UseNpgsql(dataSource, ob => ob.UseNodaTime());
```

- `LocalDateTime`, `Instant`, `OffsetDateTime` — маппятся на PostgreSQL типы
- **Не используй `DateTime` напрямую** в доменной модели — используй NodaTime типы
- `TimeProvider` — для абстракции времени (тестируемость)

## Связь с TimeProvider

Для доступа ко времени в production — `TimeProvider.System`, для тестов — мокабельный `TimeProvider` через DI. Не используй `DateTime.Now` / `DateTime.UtcNow` напрямую.

См. также: [[entities/npgsql]], [[entities/ef-core]], [[concepts/time-provider]], [[topics/database.md]], [[topics/workflow.md]]
