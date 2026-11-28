---
type: concept
title: EndpointBase
description: Абстрактный базовый класс для endpoint discovery. IEndpoint + MapEndpointCore.
tags: [endpoints, endpoint-base, iendpoint, discovery]
updated: 2026-07-17
sources:
  - topics/endpoints.md
---

# EndpointBase

`EndpointBase` — абстрактный базовый класс для автоматического обнаружения endpoint'ов.

## Реализация

```csharp
public abstract class EndpointBase : IEndpoint {
    protected abstract string Name { get; }
    protected abstract RouteHandlerBuilder MapEndpointCore(IEndpointRouteBuilder app);
}
```

## Endpoint Discovery (сканирование сборок)

Если проект использует автоматическое обнаружение endpoint'ов (через Scrutor):

- Каждый endpoint реализует `IEndpoint` (обычно через `EndpointBase`)
- Регистрация: `.FromAssemblies(...).AddClasses(c => c.AssignableTo<IEndpoint>()).AsImplementedInterfaces()`
- Endpoint автоматически маппится — не нужно регистрировать вручную

См. также: [[concepts/validation-filter]], [[entities/scrutor]], [[concepts/vertical-slice]], [[topics/endpoints.md]]
