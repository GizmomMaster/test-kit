---
type: concept
title: OpenApi
description: Microsoft.AspNetCore.OpenApi — генерация OpenAPI-спецификации. Не SwaggerGen.
tags: [openapi, swagger, api-doc, aspnet-core]
updated: 2026-07-17
sources:
  - topics/endpoints.md
  - topics/workflow.md
---

# OpenApi

`Microsoft.AspNetCore.OpenApi` — генерация OpenAPI-спецификации (не SwaggerGen).

## Регистрация

```csharp
serviceCollection.AddOpenApi();
app.MapOpenApi().WithDocumentPerVersion().CacheOutput("OpenApi");
```

## Правила

- Не добавляй `Swashbuckle/SwaggerGen` если проект уже использует `Microsoft.AspNetCore.OpenApi`
- UI — через `Swashbuckle.AspNetCore.SwaggerUI` с версионированием
- OpenApi генерирует документацию по версиям: `WithDocumentPerVersion()`

## Interceptors

Для OpenApi interceptors в `Directory.Build.props`:
```xml
<InterceptorsNamespaces>
  $(InterceptorsNamespaces);Microsoft.AspNetCore.OpenApi.Generated
</InterceptorsNamespaces>
```

См. также: [[entities/asp-versioning]], [[concepts/typed-results]], [[topics/endpoints.md]], [[topics/workflow.md]]
