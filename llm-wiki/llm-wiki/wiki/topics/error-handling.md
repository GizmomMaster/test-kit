---
type: topic
title: Обработка ошибок
description: TypedResults, ValidationProblem, exception middleware, Guard, fail fast
tags: [error-handling, typed-results, validation-problem, middleware, guard, fail-fast]
updated: 2026-08-21
sources: []
---

# 06 — Обработка ошибок

Следуй существующему подходу проекта к обработке ошибок:
- exceptions + middleware
- result pattern ([[concepts/result-pattern]])
- custom error objects
- early returns

Если подход неочевиден, предпочитай явный и предсказуемый error flow.

Empty catch запрещен. Не скрывай исключения без причины.

## Fail fast (когда catch писать, а когда нет)

Общие правила обработки ошибок: по умолчанию try/catch в бизнес-коде не пишется, exception пробегает до границы доверия (host / middleware / interceptor), где централизованно конвертируется в ответ. Допустимые случаи catch (компенсация/откат, `using`, ретраи идемпотентных внешних вызовов, top-level супервизор) и антипаттерны — [[concepts/fail-fast]].

## TypedResults в Minimal API

В endpoint'ах используй `TypedResults` для строго типизированных HTTP-ответов:

```csharp
private static async Task<Results<Ok<Response>, NotFound, ValidationProblem>> Handle(
    [FromBody] CreateRequest request, ...)
{
    if (!await repo.ExistsAsync(id, ct))
        return TypedResults.NotFound();

    return TypedResults.Ok(new Response(id));
}
```

Это обеспечивает:
- Статическую проверку всех возможных кодов ответа
- Корректные OpenApi-спецификации (`.Produces<>()` выводится автоматически)
- Явный контроль HTTP-статусов

## ValidationProblem

Валидация через endpoint filter возвращает `ValidationProblem`:

```csharp
// В filter:
return TypedResults.ValidationProblem(result.ToDictionary());

// В endpoint signature:
Task<Results<Ok<Response>, ValidationProblem>> Handle(...)
```

Не используй `ModelState` — валидация происходит в filter, результат идёт через `TypedResults.ValidationProblem()`.

## Exception middleware

Если проект использует exception middleware для глобальной обработки:

- Business-ошибки (агрегат в некорректном состоянии) → `ProblemDetails` с подходящим статусом (409 Conflict, 404 NotFound)
- Неожиданные ошибки → 500 Internal Server Error, логирование
- Не лови и не логируй `OperationCanceledException` / `TaskCanceledException` — это легитимное завершение работы

## Guard как early return

Правила Guard-паттерна — в секции [[topics/coding-standards]].
Guard бросает конкретный тип исключения (`ArgumentException`, `ArgumentNullException`), который middleware преобразует в HTTP-ответ.

