---
type: concept
title: Entry-паттерн (DI регистрация)
description: Каждый подслой имеет Entry.cs — статический класс с extension-методом для DI-регистрации.
tags: [architecture, di, entry-pattern, composition-root, dependencies]
updated: 2026-08-14
sources:
  - topics/architecture.md
---

# Entry-паттерн

Entry-классы для регистрации зависимостей по подслоям. Composition root собирает всё через цепочку вызовов.

## Реализация

```csharp
// Infrastructure/Data/Entry.cs
public static class Entry {
    public static IServiceCollection AddData(this IServiceCollection services, string connectionString) { ... }
}
```

## Принципы

- Каждый подслой имеет `Entry.cs` — статический класс с extension-методом
- Метод принимает `IServiceCollection` и параметры конфигурации
- Composition root (`Program.cs` / `Startup.cs`) собирает всё через цепочку вызовов

## Направление зависимостей

- SharedKernel -> абстракции/базовые типы; не зависит от Core/Feature/Infrastructure
- Domain/Core -> никогда не зависит от Infrastructure
- Contracts -> не зависит от других проектов (обычно `netstandard2.1`)
- Infrastructure -> зависит от Core/Domain (реализация интерфейсов)
- Application/Feature -> зависит от Core, может от Infrastructure
- Web/API -> зависит от всех слоёв (composition root)

Никогда не создавай обратные зависимости.

> Разведение SharedKernel (framework-абстракции: `IEndpoint`, `EndpointBase`, domain events, OData/OpenApi-хелперы) и Core (бизнес-домен, агрегаты, репозитории) в шаблоне, а также прямые ABDT-зависимости слоя Feature (`Abdt.Infrastructure.Queue`, `Abdt.Infrastructure.EventBus.Kafka`, `Hangfire.Core`/`Hangfire.Console`) — см. [[topics/architecture]] (секции «SharedKernel vs Core» и «Feature → прямые зависимости от ABDT-инфраструктуры»).

См. также: [[concepts/vertical-slice]], [[topics/architecture.md]]
