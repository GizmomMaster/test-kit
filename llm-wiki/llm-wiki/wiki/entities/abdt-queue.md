---
type: entity
title: Очередь — Abdt.Infrastructure.Queue
description: Домен очередей ABDT — RabbitMQ через EasyNetQ, DI-фабрика очередей, retry-политика, error-стратегии, метрики OpenTelemetry.
tags: [abdt, queue, rabbitmq, easynetq, opentelemetry, metrics, di]
updated: 2026-08-10
sources:
  - gitlab.akbars.tech/sharedprojects/<repo> (id=2693, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.Queue.RabbitMq.DI/Entry.cs
  - src/Abdt.Infrastructure.Queue.RabbitMq/EventQueueCoreOptions.cs
  - src/Abdt.Infrastructure.Queue.RabbitMq/Metrics/MetricsOptions.cs
  - changelog.md
  - src/Directory.Build.props
  - topics/abdt.md
---

# Очередь — Abdt.Infrastructure.Queue

Домен очередей ABDT: абстракция `IEventQueue`/`IEventQueueFactory` над RabbitMQ (EasyNetQ), DI-регистрация, retry-политика, обработка ошибочных очередей, маскирование и OpenTelemetry-метрики. Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=2693), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.Queue` | Абстракции очереди (`IEventQueue`, `IEventQueueFactory`) | `src/Abdt.Infrastructure.Queue/` |
| `Abdt.Infrastructure.Queue.RabbitMq` | Реализация на RabbitMQ/EasyNetQ, опции, retry, метрики | `src/Abdt.Infrastructure.Queue.RabbitMq/EventQueueCoreOptions.cs` |
| `Abdt.Infrastructure.Queue.RabbitMq.DI` | DI-регистрация через `Entry` | `src/Abdt.Infrastructure.Queue.RabbitMq.DI/Entry.cs` |

## Публичное API / DI-регистрация

`[PublicAPI]` extension-методы из `Entry` (RabbitMq.DI):

```
// src/Abdt.Infrastructure.Queue.RabbitMq.DI/Entry.cs
services.AddRabbitMqEventQueue(connectionString, Action<EventQueueCoreOptions> optionsAction)
services.AddRabbitMqEventQueue(connectionString, EventQueueCoreOptions options)
services.AddRabbitMqEventQueueFactory(Action<IEventQueueFactoryBuilder> configure, EventQueueCoreOptions options)
```

- `AddRabbitMqEventQueue` — регистрирует `IMessageContextProvider` (Transient), `IEventQueue` (Transient), `IBus` (Transient), `IEventQueueConfiguration` (Singleton); оборачивает в фабрику с дефолтной именованной очередью.
- `AddRabbitMqEventQueueFactory` — регистрирует `EventQueueFactory` (Singleton) + `IEventQueueFactory`, `IMetrics` (Singleton, через `IMeterFactory`); поддерживает несколько очередей через `IEventQueueFactoryBuilder.AddQueue(...)`.
- `[Obsolete]`: `AddRabbitMqEventQueue(connectionString, bool useLegacyTypeSerializer)` → версия с `EventQueueCoreOptions`; `AddRabbitMq` → `AddRabbitMqEventQueue`; `AddNamedRabbitMq` → `AddRabbitMqEventQueueFactory`.
- EasyNetQ использует логирование из DI (с 5.0.0), отдельная настройка не нужна.

## Конфигурация

`EventQueueCoreOptions` (`[PublicAPI]`):

- `WithRetries = false` — очередь с поддержкой повторной обработки.
- `RetryPolicy` — параметры retry: `MaxRetries = 3`, `TimeoutType = Increasing`, `InitialTimeout = 30` (сек). `TimeoutType` может быть `Constant`.
- `UseLegacyTypeSerializer` — старая сериализация типов (по умолчанию лучше `false`).
- `UseExtMessageSerializationStrategy`, `UseDefaultMasking = true`, `UseRawConsuming`, `RawSerializationType = Json`.
- `LogLevel = Information`, `MaxLogMessageBodySize = 8192` (1024×8).
- `Metrics = new MetricsOptions()` — опции метрик.
- `DefaultPrivateProperties` — список ключей маскирования (как в Logging: `cookie`, `token`, `password`, `pan`, `cvc`, ...).
- `ConfigureLogging` — `Action<IServiceProvider, RequestLoggingDataTransformerBuilder>` (использует `Abdt.Infrastructure.Logging.RequestDataTransformation`).

`MetricsOptions`: `Enable = true`.

## Поведение

- Consumer возвращает `ConsumeResult.Done` (успех) или `ConsumeResult.MustBeRepeated` (повторная обработка).
- **Error-стратегия** (включена по умолчанию с 7.1.0): при ошибке создаётся очередь `Abdt_Default_Error_Queue` (переименована с `EasyNetQ_Default_Error_Queue` в 7.3.1) с обменником `ErrorExchange_{QueueName}` (`fanout`). При удалении ошибочной очереди удаляются связанные обменники. Время жизни очереди ограничено (ранее 14 дней через `ExpiredErrorPolicy.Expires`; класс удалён в 7.3.1).
- Стратегии `ExpiredErrorStrategy` и `RetryToFailErrorStrategy` instrumented метриками (7.4.0).
- `IEventQueue.OnDisconnect` — подписка на прекращение прослушивания (для авто-переподключения, 7.2.0).
- `IEventQueue.GetQueueStatistics(queueName, ct)` — статистика очереди (подписчики, сообщения, 7.2.0).
- `SubscribeConfiguration` требует явного `ExchangeType` и `Routing Key` (6.0.0, breaking).
- Поддержка `x-single-active-consumer` (5.6.0), отложенных сообщений (`DelayedExchange`, `PublishChannelInfo.Delay`, 5.2.0), custom headers на publish (5.1.2).

## Метрики / наблюдаемость

OpenTelemetry-метрики (с 7.3.0, требует `Abdt.Infrastructure.OpenTelemetry.Metrics` 1.1.0+). **Labels**: `exchange`, `routing_key`, `queue`, `consume_result` (`Done`/`MustBeRepeated`), `message_type`.

| Метрика | Labels |
|---------|--------|
| `rabbitmq_received_messages_counter_total` | exchange, routing_key, queue, message_type |
| `rabbitmq_consumed_messages_counter_total` | exchange, routing_key, queue, consume_result, message_type |
| `rabbitmq_consume_errors_counter_total` | exchange, routing_key, queue, message_type |
| `rabbitmq_published_messages_counter_total` | exchange, routing_key, message_type |
| `rabbitmq_publish_errors_counter_total` | exchange, routing_key, message_type |

> `message_type` нужен, когда имя обменника генерируется из имени типа (тогда `exchange` пуст).

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 7.4.0 | 15.06.2026 | Метрики в `ExpiredErrorStrategy`/`RetryToFailErrorStrategy` | нет |
| 7.3.1 | 10.06.2026 | Error-очередь → `Abdt_Default_Error_Queue`; удалён `ExpiredErrorPolicy` | да |
| 7.3.0 | 12.05.2026 | `MetricsOptions`; метрики OpenTelemetry (требует OTel.Metrics 1.1.0+) | нет |
| 7.2.0 | 16.04.2026 | `IEventQueue.OnDisconnect`, `GetQueueStatistics` | нет |
| 7.1.0 | 01.04.2026 | Error-стратегия по умолчанию (`Abdt_Default_Error_Queue`, `ErrorExchange_{Queue}`) | да |
| 7.0.0 | 13.02.2026 | .NET 10 + netstandard2.1; обновление зависимостей | да |
| 6.0.0 | 18.10.2025 | `ExchangeType` enum; `SubscribeConfiguration`/`PublishChannelInfo` требуют явный Exchange type/Routing Key | да |
| 5.6.0 | 18.09.2024 | `x-single-active-consumer` | нет |
| 5.5.0 | 12.03.2024 | .NET 8; обновление EasyNetQ | нет |
| 5.2.0 | 21.12.2023 | `DelayedExchange`, `PublishChannelInfo.Delay` | нет |
| 5.0.0 | 12.09.2022 | Миграция на EasyNetQ 7.0.4; логирование из DI; `PrefetchCount`; удалён `LoggingExtension`; .NET 5 не поддерживается | да |
| 4.6.0 | 27.04.2022 | Retry-обработка (`WithRetries`, `RetryPolicy`); `ConsumeResult.MustBeRepeated` | нет |
| 4.4.0 | 17.12.2021 | .NET 6 | нет |

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[entities/abdt-opentelemetry]], [[entities/abdt-logging]], [[topics/abdt]].
- **Версионная зависимость**: Queue v7.3.0+ требует `Abdt.Infrastructure.OpenTelemetry.Metrics` 1.1.0+ (см. [[entities/abdt-opentelemetry]]).
- Маскирование переиспользует `Abdt.Infrastructure.Logging.RequestDataTransformation` (см. [[entities/abdt-logging]]).
- Базируется на EasyNetQ 7.0.4+.

## Грабли

- **Error-очередь переименована**: с 7.3.1 — `Abdt_Default_Error_Queue`, а не `EasyNetQ_Default_Error_Queue`. `ExpiredErrorPolicy` и кастомное время жизни удалены.
- **`SubscribeConfiguration` без `ExchangeType`/`RoutingKey`**: с 6.0.0 — ошибка компиляции/времени выполнения; требуется явное указание.
- **`ConsumeResult.MustBeRepeated`**: для повторной обработки consumer должен вернуть именно это значение, а не бросать исключение.
- **`UseLegacyTypeSerializer`**: по умолчанию лучше `false` (раньше `true`) — несогласованность сериализации между сервисами.
- **Множественные `AddRabbitMqEventQueueFactory`**: поддерживается, но все очереди регистрируются через `IEventQueueFactory` (4.6.0).

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
