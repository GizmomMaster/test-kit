---
type: concept
title: Domain Event Interceptor (pattern)
description: Паттерн dispatching domain events через EF Core SaveChangesInterceptor. Локальные ДО, интеграционные ПОСЛЕ.
tags: [domain-events, ef-core, interceptor, pattern, savechanges]
updated: 2026-07-17
sources:
  - topics/database.md
  - topics/architecture.md
---

# Domain Event Interceptor (pattern)

Паттерн dispatching domain events через EF Core `SaveChangesInterceptor`.

## Порядок dispatch

1. `SavingChangesAsync` -> диспатч **локальных** domain events (в той же транзакции)
2. `SaveChanges` -> сохранение в БД
3. `SavedChangesAsync` -> публикация **интеграционных** событий через EventBus (после коммита)

## Принципы

- События — `record`-типы, наследующие базовый класс
- Обработчики регистрируются через сканирование сборок (keyed DI)
- Dispatcher — кастомный класс, работающий через `IServiceProvider`
- Не вводи MediatR, если события реализованы без него

## Реализация

См. entity-страницу [[entities/domain-event-interceptor]] для конкретной реализации `DomainEventInterceptor` класса.

См. также: [[entities/domain-event-interceptor]], [[entities/ef-core]], [[topics/database.md]], [[topics/architecture.md]]
