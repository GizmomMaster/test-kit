---
type: concept
title: Fail fast
description: Подход к ошибкам fail fast: по умолчанию без catch в бизнес-коде, сбой проявляется на границах доверия; легитимные случаи catch, Environment.FailFast, async-валидация.
tags: [error-handling, fail-fast, exceptions, guard, exception-middleware]
updated: 2026-08-21
sources:
  - https://learn.microsoft.com/dotnet/standard/exceptions/best-practices-for-exceptions
  - https://learn.microsoft.com/dotnet/standard/design-guidelines/exception-throwing
  - topics/error-handling.md
---

# Fail fast

Принцип: неисправность, от которой нельзя безопасно восстановиться, не «тащится» дальше — путь исполнения прерывается как можно раньше, чтобы сбой проявился явно, а не спрятался в состоянии системы. Обоснование (Microsoft Docs): упавшее приложение надёжнее и диагностичнее приложения с неопределённым поведением. Скрытая за try/catch ошибка превращает баг в бессрочное undefined behavior.

## Ключевое правило

**По умолчанию в бизнес-коде try/catch не пишется.** Исключение пробегает до ближайшей границы доверия (host, middleware/filter, interceptor), где централизованно превращается в соответствующий ответ. Catch в сервисе/домене/агрегате обязан иметь обоснование из таблицы ниже; без обоснования catch удаляется.

## Когда catch допустим (только эти случаи)

| Случай | Как сделать | Пример |
|------|-------------|--------|
| Компенсация / откат | Ловить конкретный тип -> откатить побочный эффект -> `throw` (rethrow) или обёртка в domain-исключение с `innerException:` | TransferFunds: withdrawal прошёл, deposit упал -> RollbackTransaction(trxID); throw |
| Высвобождение ресурсов | Предпочитать `using`, а не try/finally; finally только для ресурсов без IDisposable | using var conn = ... |
| Ретраи нестабильных внешних зависимостей | Конкретные типы (S3/БД/сеть), ограничено попыток, логирование каждой попытки | Идемпотентный вызов S3/API |
| Супервизия процесса (top-level) | Широкий `catch (Exception)` допустим **только** в корне host: log fatal + ShutdownAsync / ненулевой exit code | Program.cs хостов/воркеров |

Во всех остальных случаях исключение пробегает до границы.

## Границы доверия по слоям

| Слой | Политика catch |
|------|----------------|
| Program.cs / Host startup (супервизор) | Широкий `catch (Exception)` ок: лог + корректный shutdown; не скрывать exit code |
| Exception middleware / filters (composition root) | Центральная точка конвертации: unexpected -> 500 + лог; business-типы -> ProblemDetails (404/409); ошибки аргументов/Guard -> 4xx. HTTP-механика — [[topics/error-handling]] |
| Interceptors (Orleans grain calls и т.п.) | Типизированные catch, трансляция между слоями |
| Бизнес-сервисы / домен | Без catch по умолчанию. Допустимо: компенсация + rethrow |
| Библиотечный код (пакеты Abdt.*) | Не ловить без причины — это design flaw API, которое вызывают |

Правило «исключения не должны проваливаться за пределы приложения» ([[topics/code-review]]) означает именно это: вне host-обработчика ничего нет, а middleware — внутри приложения.

## Environment.FailFast

Для состояний, при которых продолжение выполнения небезопасно (повреждено критическое состояние, потеря консистентности), использовать `Environment.FailFast(message)` вместо исключения: процесс завершается мгновенно, `finally`-обработчики пропускаются, формируется dump/event log entry.

В шаблоне микросервиса: `CriticalHostedService` — критический background service. Его контракт — fail fast: падение сервиса -> лог + немедленная остановка/рестарт контейнера, а не деградация в полубоеспособное состояние.

## Async-код

- Валидация аргументов **синхронно, до первого await**: `ArgumentNullException.ThrowIfNull`, `ArgumentOutOfRangeException.ThrowIf*`, Guard ([[topics/coding-standards]]). Иначе ошибка уходит в Task и всплывает только на await у вызывающего — fail fast ломается.
- Для проверки отмены предпочитать `CancellationToken.ThrowIfCancellationRequested()`, а не ручной `if (ct.IsCancellationRequested)`.
- `OperationCanceledException` / `TaskCanceledException` не ловить и не логировать — это легитимное завершение работы.

## Reserved-типы не бросаем

Не бросать вручную `NullReferenceException`, `IndexOutOfRangeException`, `StackOverflowException`, `AccessViolationException` (CA2201) — это внутренние сигналы runtime. Неправильный аргумент -> семейство `ArgumentException` / Guard; некорректное состояние -> `InvalidOperationException`.

При обёртке в собственный тип сохранять причину: `throw new MyBusinessException("...", innerException: ex)`; при перевыбрасывании без обёртки — голый `throw;` (не `throw ex`).

## Антипаттерны (чек-лист нарушений fail fast)

- Пустой catch / catch-and-log-and-continue («swallow») — запрещён ([[topics/coding-standards]])
- Широкий `catch (Exception)` в бизнес-слое и библиотеках
- `throw ex` (теряет исходный stack trace)
- Использование исключений для нормального потока управления: частые ожидаемые условия -> pre-check / Try*-методы / [[concepts/result-pattern]], а не try/catch
- Валидация аргументов после первого await
- Возврат default/null вместо проброса редкой ошибки

См. также: [[topics/error-handling]], [[topics/coding-standards]], [[concepts/result-pattern]], [[topics/code-review]]
