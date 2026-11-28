---
type: concept
title: ValidationFilter
description: Endpoint filter для FluentValidation. Перехватывает запрос, валидирует, возвращает ValidationProblem при ошибке.
tags: [endpoints, validation, fluentvalidation, endpoint-filter]
updated: 2026-07-17
sources:
  - topics/endpoints.md
---

# ValidationFilter

`ValidationFilter<T>` — endpoint filter для FluentValidation.

## Реализация

```csharp
public class ValidationFilter<T>(IValidator<T> validator) : IEndpointFilter {
    public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext ctx, EndpointFilterDelegate next) {
        var result = await validator.ValidateAsync(model);
        return !result.IsValid ? TypedResults.ValidationProblem(result.ToDictionary()) : await next(ctx);
    }
}
```

## Применение

Через `.AddEndpointFilter<ValidationFilter<TRequest>>()` на route handler.

## FluentValidation правила

- `WithMessage()` обязательна для каждого правила
- Вложенные валидаторы через `SetValidator()`
- `internal sealed` классы валидаторов
- Автоматическая регистрация через `AddValidatorsFromAssemblyContaining<TMarker>()`

См. также: [[concepts/validation-problem]], [[concepts/endpoint-base]], [[topics/endpoints.md]]
