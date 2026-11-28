---
type: entity
title: Scrutor
description: Сканирование сборок для DI-регистрации (endpoints, handlers, validators). Автоматическое обнаружение.
tags: [scrutor, di, assembly-scanning, endpoint-discovery]
updated: 2026-07-17
sources:
  - topics/architecture.md
  - topics/endpoints.md
---

# Scrutor

Scrutor — библиотека для сканирования сборок и автоматической DI-регистрации. Используется для endpoint discovery и handler registration.

## Endpoint Discovery

```csharp
// Регистрация всех IEndpoint реализаций
services.Scan(scan => scan
    .FromAssemblies(typeof(Program).Assembly)
    .AddClasses(c => c.AssignableTo<IEndpoint>())
    .AsImplementedInterfaces()
    .WithScopedLifetime());
```

## Vertical Slice

В Vertical Slice Architecture Scrutor обеспечивает:
- Автоматическое обнаружение endpoint'ов (сканирование сборок)
- Endpoint автоматически маппится — не нужно регистрировать вручную
- Handle — статический метод с DI через параметры (не MediatR)

## Domain Events

Обработчики domain events регистрируются через сканирование сборок (keyed DI).

См. также: [[concepts/vertical-slice]], [[concepts/endpoint-base]], [[topics/architecture.md]], [[topics/endpoints.md]]
