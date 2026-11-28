---
type: entity
title: DomainEventInterceptor
description: SaveChangesInterceptor для диспатча domain events в EF Core (локальные ДО, интеграционные ПОСЛЕ SaveChanges)
tags: [domain-events, ef-core, interceptor, savechanges]
updated: 2026-07-17
sources:
  - topics/database.md
  - topics/architecture.md
---

# DomainEventInterceptor

`DomainEventInterceptor` — `SaveChangesInterceptor` для EF Core, обеспечивающий корректную последовательность domain events.

## Реализация

```csharp
internal sealed class DomainEventInterceptor(DomainEventDispatcher dispatcher)
    : SaveChangesInterceptor
{
    // SavingChangesAsync — диспатчит локальные события ДО SaveChanges
    // SavedChangesAsync — публикует интеграционные события ПОСЛЕ SaveChanges
}
```

## Порядок

1. `SavingChangesAsync` -> диспатч локальных domain events (в той же транзакции)
2. `SaveChanges` -> сохранение в БД
3. `SavedChangesAsync` -> публикация интеграционных событий через EventBus (после коммита)

**Не удаляй interceptor** — он обеспечивает корректную последовательность событий.

См. также: [[concepts/domain-event-interceptor]], [[entities/ef-core]], [[topics/database.md]], [[topics/architecture.md]]
