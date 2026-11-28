---
type: entity
title: Asp.Versioning
description: HTTP API versioning. Версионирование по пути/заголовку, OpenApi по версиям.
tags: [api-versioning, asp-versioning, openapi, http]
updated: 2026-07-17
sources:
  - topics/endpoints.md
  - topics/abdt.md
---

# Asp.Versioning

`Asp.Versioning.Http` — HTTP API versioning для ASP.NET Core. В ABDT-сервисах используется для версионирования API.

## Пакеты

| Пакет | Назначение |
|-------|-----------|
| `Asp.Versioning.Http` | HTTP API versioning |
| `Asp.Versioning.Mvc.ApiExplorer` | API Explorer интеграция |
| `Asp.Versioning.OpenApi` | OpenApi версионирование |

## Регистрация

```csharp
services.AddApiVersioning(options => {
    options.DefaultApiVersion = new ApiVersion(1);
    options.AssumeDefaultVersionWhenUnspecified = true;
    options.ReportApiVersions = true;
});
services.AddVersionedApiExplorer();

app.MapEndpoints().WithApiVersioning();
```

## Правила

- Версия указывается через `ApiVersionAttribute` или маршрут `/api/v{version:apiVersion}`
- OpenApi генерирует документацию по версиям: `WithDocumentPerVersion()`
- Не смешивай версионирование в URL и в заголовках — используй один подход consistently

См. также: [[concepts/openapi]], [[concepts/endpoint-base]], [[topics/endpoints.md]], [[topics/abdt.md]]
