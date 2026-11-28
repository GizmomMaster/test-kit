---
type: concept
title: Result pattern
description: Явный error flow без exceptions. Возврат результата операции с ошибкой.
tags: [error-handling, result-pattern, error-flow]
updated: 2026-08-21
sources:
  - topics/architecture.md
  - topics/error-handling.md
  - concepts/fail-fast.md
---

# Result pattern

Result pattern — явный и предсказуемый error flow без исключений для ожидаемых ошибок.

## Когда использовать

Следуй существующему подходу проекта:
- exceptions + middleware
- result pattern
- custom error objects
- early returns

Если подход неочевиден — предпочитай явный и предсказуемый error flow.

Критерий выбора механизма: частые ожидаемые условия -> предварительная проверка / Try*-методы / Result pattern; редкие реальные ошибки -> исключения (пополняет правила из [[concepts/fail-fast]]).

## Совместимость с другими подходами

- Exception middleware: business-ошибки -> `ProblemDetails` (409 Conflict, 404 NotFound); неожиданные -> 500
- Guard как early return: бросает `ArgumentException`/`ArgumentNullException`, который middleware преобразует в HTTP-ответ
- Empty catch запрещён — не скрывай исключения без причины

См. также: [[concepts/typed-results]], [[concepts/fail-fast]], [[topics/error-handling.md]], [[topics/architecture.md]]
