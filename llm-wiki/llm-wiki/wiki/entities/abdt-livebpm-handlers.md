---
type: entity
title: LiveBPM — хендлеры (Task/Event/Async/UserTask)
description: Детализация Abdt.LiveBpm — типы хендлеров (ITaskHandler, IEventHandler, IAsyncTaskHandler, IUserTaskHandler), декораторы pipeline, Handler Settings (retry/lock), результаты, best practices, performance, known issues Camunda.
tags: [abdt, livebpm, camunda, external-task, handler, retry, redis-lock, performance]
updated: 2026-11-04
sources:
  - gitlab.akbars.tech/livebpm/Abdt.LiveBpm (id=909, branch=dev, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.LiveBpm.Core/Abstractions/ITaskHandler.cs
  - src/Abdt.LiveBpm.Core/Abstractions/IEventHandler.cs
  - src/Abdt.LiveBpm.Core/Abstractions/IAsyncTaskHandler.cs
  - src/Abdt.LiveBpm.Core/Abstractions/IAsyncEventHandler.cs
  - src/Abdt.LiveBpm.Core/Abstractions/IUserTaskHandler.cs
  - src/Abdt.LiveBpm.Core/Abstractions/ITaskHandleContext.cs
  - src/Abdt.LiveBpm.Core/Abstractions/IEventHandleContext.cs
  - src/Abdt.LiveBpm.Core/Abstractions/Settings/ITaskHandlerSettings.cs
  - src/Abdt.LiveBpm.Core/Abstractions/Settings/IEventHandlerSettings.cs
  - src/Abdt.LiveBpm.Core/Abstractions/Settings/IRetrySettings.cs
  - src/Abdt.LiveBpm.Core/Abstractions/Settings/IDistributedLockSettings.cs
  - src/Abdt.LiveBpm.Core/Contracts/HandleResult.cs
  - src/Abdt.LiveBpm.Core/Contracts/ValidateResult.cs
  - src/Abdt.LiveBpm.Core.Units (HandlerExecutor, декораторы)
  - samples/QuickStart/src/Abdt.MyDomain.MyApplication.Handlers/Entry.cs
---

# LiveBPM — хендлеры

> Детализация [[entities/abdt-livebpm]]: написание обработчиков — типы, контракты, настройки
> (retry/локи), результаты, best practices и performance. DI-регистрация — на родительской
> странице; события и старт процессов — [[entities/abdt-livebpm-events]].

## Идеология

**Command Handler Pattern.** Handler — небольшой атомарный код (похож на AWS Lambda), «не знает» про окружение, имеет строго определённый «входящий контракт» и почти всегда «исходящий контракт». Легко покрывается unit- и интеграционными тестами. Возможен запуск «вне-процесса».

## ITaskHandler&lt;TContext&gt; — External Task

```csharp
// src/Abdt.LiveBpm.Core/Abstractions/ITaskHandler.cs
public interface ITaskHandler<TContext>
{
    Task<TContext> MapIn(ITaskHandleContext processContext);           // извлечение параметров из variables + БД
    Task<ValidateResult> Validate(TContext context);                   // валидация
    Task<HandleResult> Handle(TContext context, ITaskHandleContext processContext, CancellationToken ct);
    Task MapOut(TContext context, HandleResult handleResult, CancellationToken ct);  // сохранение во-вне (optional)
}
```

**Lean-версия** `ITaskHandler` (без generic, только `Handle`) — для простых кейсов (нельзя запустить вне процесса).

## IEventHandler&lt;TMessage&gt; — Receive Task / сообщение

```csharp
public interface IEventHandler<in TMessage> where TMessage : class
{
    Task<CorrelateResult> Correlate(TMessage message, IEventHandleContext context); // корреляция с процессом
    Task<HandleResult> Handle(TMessage message, IEventHandleContext context);        // обработка (лёгкий процессинг)
}
```

`CorrelateResult` может вернуть `ProcessId`, либо маркеры `SkipMessage` / `InvalidMessage`.

## IAsyncTaskHandler&lt;TContext&gt; — асинхронная задача

Паттерн «Запрос-Ответ»: Task Handler запускает операцию (генерирует `AsyncOperationId`), процесс ждёт завершения через `IAsyncEventHandler`.

```csharp
public interface IAsyncTaskHandler<TContext>
{
    // ... MapIn, Validate, MapOut — аналогично ITaskHandler
    Task<AsyncHandleResult> Handle(TContext context, ITaskHandleContext processContext, CancellationToken ct); // возвращает AsyncOperationId
}
```

Парный `IAsyncEventHandler<TMessage>` — обработка события завершения (через `AsyncCorrelateResult`).

**Отличия от обычных handlers:**
- В Handle обязательно формируется `AsyncOperationId`
- Вместо `Camunda.Complete` делается `Camunda.Extend_External_Task_Lock`
- На BPMN-схеме отображается как обычный External Task

## IUserTaskHandler — user task lifecycle

```csharp
public interface IUserTaskHandler
{
    Task<UserTaskHandleResult> HandleCreate(IUserTaskHandleContext context, CancellationToken ct);
    Task<UserTaskHandleResult> HandleDelete(IUserTaskHandleContext context, CancellationToken ct);
}
```

## Декораторы и pipeline

Handler «оборачивается» набором декораторов для сквозной функциональности:

```
HandlerExecutor -> Logging -> Lock (optional) -> Execute -> ActionLog (optional) -> Complete
```

| Декоратор | Назначение |
|-----------|-----------|
| **Logging** | Логирование |
| **Lock** (optional) | Глобальная блокировка via Redis (исключение параллельного исполнения этапов одного процесса) |
| **Execute** | Вызов клиентского обработчика |
| **ActionLog** (optional) | Логирование результатов в БД |
| **Complete** | Завершение External Task через Camunda REST API |

> Не рекомендуется вносить в handlers код сквозной функциональности — это задача SDK.

## Handler Settings (с defaults)

Механизмы перекрытия: `DefaultTaskHandlerSettings` / `DefaultEventHandlerSettings` (полное перекрытие) и `ConfigureDefaultTaskHandlerSettings` / `ConfigureDefaultEventHandlerSettings` (override отдельных полей) — задаются в `AddLiveBpm` ([[entities/abdt-livebpm]]).

### ITaskHandlerSettings (defaults)

| Параметр | Default | Описание |
|----------|---------|----------|
| `WorkerReplicas` | 1 | Количество реплик Workers (потоков прослушивания) |
| `MaxExternalTasksPerIteration` | 1 | Макс. задач в параллели за итерацию |
| `LongPollingTimeout` | 25 sec | Long polling timeout (OpenShift 30s - 5s) |
| `ExternalTaskLockDuration` | 5 min | Время жизни блокировки External Task (fetchAndLock) |
| `ExtendExternalTaskLockDuration` | 1 hour | Время жизни блокировки (extendLock) |
| `IdleExponent` | — | Экспонента для Idle (backoff при простое) |
| `MaxHandlerTimeout` | 5 min | Max время исполнения handler (CancellationToken) |
| `RetryCount` | 3 | Количество повторов External Task |
| `RetryTimeout` | 5 min | Таймаут повторов External Task |
| `LocalRetryCount` | 3 | Локальные повторы (Polly) для внешних API |
| `LocalRetryTimeout` | 1 sec | Таймаут локальных ретраев |
| `BpmEngineRetryCount` | 5 | Локальные ретраи вызовов BPM Engine |
| `BpmEngineMinRetryTimeout` | 1 sec | Min timeout BPM Engine ретраев |
| `BpmEngineMaxRetryTimeout` | 5 sec | Max timeout BPM Engine ретраев |
| `DistributedLockEnabled` | false | Глобальные блокировки via Redis |
| `DistributedLockTimeout` | 5 min | Timeout снятия блокировки |
| `DistributedLockWaitTimeout` | 10 sec | Tick для попыток получения блокировки |

### IEventHandlerSettings (defaults)

| Параметр | Default | Описание |
|----------|---------|----------|
| `ConsumerReplicas` | 1 | Количество реплик Consumers |
| `LocalRetryCount` | 10 | Повторные попытки обработки сообщения |
| `LocalRetryTimeout` | 10 sec | Таймаут между повторами |
| `MaxHandlerTimeout` | 5 min | Max время исполнения handler |
| `DistributedLockEnabled` | false | Глобальные блокировки via Redis |
| `RetryCount` / `RetryTimeout` | — | Не используется (будет удалено) |

## Результаты

### HandleResult

```csharp
new HandleResult(request, response, ("Var1", "value1"));
result.Success();
result.Error(errorCode, errorMessage, ErrorLevel.Error);  // Error = повторы, FatalError = завершение процесса
result.WithIncident(true);  // инцидент немедленно
```

### ValidateResult

```csharp
ValidateResult.Success();
ValidateResult.Error("error message");
result.WithIncident(true);
```

### VariableValue

Типизированные переменные процесса Camunda (с v3.4.3). Расширения: `GetVariableValue<T>()`, `AsJsonCollection()`.

## Архитектура обработки

```
Camunda BPM Engine
  |
  |-- External Task (topic) --> ITaskHandler.MapIn -> Validate -> Handle -> MapOut
  |                                ^-- HTTP long-polling (WorkerHostedService)
  |
  |-- Receive Task (message) --> IEventHandler.Correlate -> Handle
  |                                ^-- RabbitMQ consumer (EventConsumersHostedService)
  |
  |-- Async External Task ---> IAsyncTaskHandler.Handle (запуск, AsyncOperationId)
  |     |                         ^-- HTTP long-polling
  |     +-- завершение ---------> IAsyncEventHandler.Correlate -> Handle
  |                                ^-- RabbitMQ (TriggerAsyncMessage)
  |
  |-- User Task (create/delete) -> IUserTaskHandler.HandleCreate/HandleDelete
  |                                ^-- Camunda RabbitMQ
  |
  +-- BPMN deployment ----------> IDeploymentService.Deploy (*.bpmn files)
```

## Best practices

- **Нет зависимостей** на другие handlers
- **Нет шаринга бизнес-логики** между handlers (лучше копипаст)
- Общий интеграционный код (маппинг, HTTP clients) — **можно и нужно шарить**
- **Поддержка retry** (код handler может быть вызван повторно)
- **Single Responsibility Principle** (SRP) — одна атомарная работа
- Поддержка **параллельного исполнения** с другими handlers
- Новая версия handler — через **новый Topic + новый класс**
- «Условный» (на IF-ах) код — разделить на **два handler + routing variable**
- Предпочитайте **вызов адаптеров** прямым вызовам систем
- В `MapOut` — **запрашивать сущность заново** по ID из БД (для retry по database concurrency)
- Внутренний storage provider должен поддерживать **оптимистичную блокировку** (`RowVersion`, EF Core concurrency)
- `DbContext` — `ServiceLifetime.Transient` (исключение ошибок concurrency)
- Вложенные сущности — **JSON в string полях** (не «третьи нормальные формы»)
- Process variables — **временные** данные (время жизни = время жизни процесса)
- Routing-переменные — 100% Process variables
- Большие объёмы данных — **не** в Process variables (хранить в своей БД)

## Anti-patterns

- Зависимость на другие handlers
- Шаринг бизнес-логики между handlers
- Не поддерживает retry
- Выполняет 2+ атомарных работ
- Не поддерживает параллельное исполнение
- Не поддерживает старые версии активных процессов
- Сохранение больших объёмов в Process variables
- Слишком широкий контракт контекста
- Тяжёлый процессинг и вызов внешних систем в Event Handlers
- «Условный» интеграционный код на IF-ах
- Контракт handler = контракт request внешней системы
- AutoMapper для радикально отличающихся контрактов
- Явная обработка exception-ов без необходимости
- Прямой вызов конечной системы без адаптера
- Отсутствие/присутствие оптимистичных/пессимистичных блокировок

## Performance

### Worker pool starvation

Если **один этап «тормозит»** (напр. вызов системы 1 мин) — другие этапы ждут, пул занят, ThreadPool starvation death.

**Решения:**
1. Выделить «тормозящие» топики в **отдельную группу** (`GroupName`)
2. Перевести на **асинхронный режим** (запрос + ответ через очередь)
3. Увеличить `WorkerReplicas` (для одного топика или глобально)
4. Увеличить количество **реплик приложения** (Auto scaling)

### Job Execution tuning (Camunda)

| Параметр | Default | Описание |
|----------|---------|----------|
| `maxJobsPerAcquisition` | 10 | Джоб на исполнение одним пакетом |
| `core-pool-size` / `max-pool-size` / `queue-size` | — | Пул потоков |
| `wait-time-in-millis` / `max-wait` | — | «Отзывчивость» таймеров (уменьшение = рост нагрузки на БД) |

### Camunda History

По умолчанию `Full` — серьёзно влияет на производительность и размер БД. Для нагруженных сервисов рекомендуется `audit` или ниже. **Не понижать на существующей базе!**

## Known issues (Camunda)

- **Multiple Instances & Variables** — баг Camunda
- **Long polling disconnect** — Camunda не сразу разрывает соединение с упавшим Worker, задачи «в пустоту». Фикс: уменьшить `LongPollingTimeout` и `IdleExponent`:
  ```csharp
  c.ConfigureDefaultTaskHandlerSettings = s =>
  {
      s.LongPollingTimeout = TimeSpan.FromSeconds(1);
      s.IdleExponent = new TimeSpan[] { TimeSpan.FromMilliseconds(1) };
  };
  ```
  Refs: [Camunda Forum](https://forum.camunda.org/t/bug-long-polling-request-that-is-canceled-and-then-started-again-causes-camunda-tasks-to-get-stuck/10767/2), [CAM-9562](https://jira.camunda.com/browse/CAM-9562)

## Связанные страницы

- [[entities/abdt-livebpm]] — обзор, DI-регистрация, конфигурация, грабли
- [[entities/abdt-livebpm-events]] — старт процесса, trigger message, domain events, EventProducers
- [[entities/abdt-lightbpm]] — embedded-аналог (in-process, без Camunda)
