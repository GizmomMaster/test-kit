---
type: concept
title: TypedResults
description: Строго типизированные HTTP-ответы в Minimal API. Статическая проверка кодов ответа, автогенерация OpenApi.
tags: [endpoints, typed-results, http, openapi, minimal-api]
updated: 2026-07-17
sources:
  - topics/error-handling.md
  - topics/endpoints.md
---

# TypedResults

`TypedResults` — строго типизированные HTTP-ответы в Minimal API.

## Использование

```csharp
private static async Task<Results<Ok<Response>, NotFound, ValidationProblem>> Handle(
    [FromBody] CreateRequest request, ...)
{
    if (!await repo.ExistsAsync(id, ct))
        return TypedResults.NotFound();

    return TypedResults.Ok(new Response(id));
}
```

## Преимущества

- Статическая проверка всех возможных кодов ответа
- Корректные OpenApi-спецификации (`.Produces<>()` выводится автоматически)
- Явный контроль HTTP-статусов

## Связь с ValidationProblem

Валидация через endpoint filter возвращает `TypedResults.ValidationProblem(result.ToDictionary())`. Не используй `ModelState`.

См. также: [[concepts/validation-problem]], [[concepts/openapi]], [[topics/error-handling.md]], [[topics/endpoints.md]]
