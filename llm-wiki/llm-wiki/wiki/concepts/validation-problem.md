---
type: concept
title: ValidationProblem
description: Возврат ошибок валидации из endpoint filter. TypedResults.ValidationProblem(result.ToDictionary()).
tags: [endpoints, validation, fluentvalidation, validation-problem]
updated: 2026-07-17
sources:
  - topics/error-handling.md
  - topics/endpoints.md
---

# ValidationProblem

`ValidationProblem` — возврат ошибок валидации из endpoint filter.

## Использование

```csharp
// В filter:
return TypedResults.ValidationProblem(result.ToDictionary());

// В endpoint signature:
Task<Results<Ok<Response>, ValidationProblem>> Handle(...)
```

## Правила

- Не используй `ModelState` — валидация происходит в filter
- Результат идёт через `TypedResults.ValidationProblem()`
- `WithMessage()` обязательна для каждого правила FluentValidation
- Вложенные валидаторы через `SetValidator()`
- `internal sealed` классы валидаторов
- Автоматическая регистрация через `AddValidatorsFromAssemblyContaining<TMarker>()`

См. также: [[concepts/typed-results]], [[concepts/validation-filter]], [[topics/endpoints.md]], [[topics/error-handling.md]]
