---
type: entity
title: EventBus — Abdt.Infrastructure.EventBus
description: Домен EventBus ABDT — Kafka (Confluent.Kafka), публикация/подписка с JSON/Avro-сериализацией, передача контекста логирования через заголовки, health check.
tags: [abdt, eventbus, kafka, confluent, avro, integration-events, healthcheck]
updated: 2026-08-10
sources:
  - gitlab.akbars.tech/sharedprojects/<repo> (id=1111, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.EventBus.Kafka/Entry.cs
  - src/Abdt.Infrastructure.EventBus.Kafka/Options/KafkaOptions.cs
  - src/Abdt.Infrastructure.EventBus.Kafka/Options/ConsumerOptions.cs
  - src/Abdt.Infrastructure.EventBus.Kafka/Options/ProducerOptions.cs
  - src/Abdt.Infrastructure.EventBus.Kafka/Options/LogOptions.cs
  - changelog.md
  - topics/abdt.md
---

# EventBus — Abdt.Infrastructure.EventBus

Домен интеграционных событий ABDT: публикация/подписка на Apache Kafka (Confluent.Kafka + Chr.Avro), JSON/Avro-сериализация, передача контекста логирования (`RequestId`, `BsnOperationId`, `BsnUser`) через заголовки Kafka, маскирование, health check. Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=1111), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.EventBus.Kafka` | Реализация EventBus на Kafka, Entry, опции, publisher/subscriber, health check | `src/Abdt.Infrastructure.EventBus.Kafka/Entry.cs` |

> Монорепо содержит единственный пакет. Тестовые приложения (`TestApp.Web`, `IntegrationTests`, `UnitTests`) — не пакеты.

## Публичное API / DI-регистрация

`[PublicAPI]` extension-методы из `Entry`:

```
// src/Abdt.Infrastructure.EventBus.Kafka/Entry.cs
services.AddKafkaEventBus<TOptions>(Action<TOptions>)        // обобщённая (рекомендуется)
services.AddKafkaEventBus<TOptions>(TOptions kafkaInstance)  // обобщённая
services.AddKafkaEventBus(Action<KafkaOptions>)              // [Obsolete] устаревшая
services.AddKafkaEventBus(KafkaOptions)                      // [Obsolete] устаревшая
```

- `AddKafkaEventBus<TOptions>` — регистрирует `IKafkaEventBus<TOptions>` (Transient), publisher/subscriber по `SerializationType` (Json/Avro), `IMessageSerializerFactory` (Singleton), `IHeaderEncoding`→`Utf8HeaderEncoding`, `IMessageContextProvider`→`LogContextMessageContextProvider`.
- **Guard**: `if (options == null) throw ArgumentNullException`; `if (services.Any(s => s.ServiceType == typeof(TOptions))) throw InvalidOperationException` — для нескольких подключений используйте разные реализации `IKafkaInstance`.
- При `LogOptions.EnableLogging` publisher декорируется `KafkaPublisherLoggingDecorator` (через `services.Decorate`).
- Health check регистрируется автоматически через `AddHealthChecks().AddCheck<KafkaHealthCheck<TOptions>>()` (если `DisableHealthCheck = false`).
- `[Obsolete]` `AddKafkaEventBus(Action<KafkaOptions>)` — переход на обобщённые версии; `KafkaOptions` будет удалён.

## Конфигурация

`IKafkaInstance` (реализуется сервисом; `KafkaOptions` — устаревшая реализация):

- `BrokerEndpoints` — brokers; `RegistryEndpoints` — Schema Registry (для Avro).
- SASL/SSL: `SaslUsername`, `SaslPassword`, `SaslMechanism` (enum Confluent.Kafka), `SecurityProtocol`, `SslCaPem`, `SslCertificatePem`, `SslKeyPem`, `EnableSslCertificateVerification`.
- `DisableHealthCheck` — отключить health check.
- `Consumer` (`ConsumerOptions`), `Producer` (`ProducerOptions`), `LogOptions`.

`ConsumerOptions`:

- `FetchWaitMaxMs = 100`, `FetchErrorBackoffMs = 500`, `FetchMessageMaxBytes = 1048576`, `QueuedMinMessages = 100000`, `MessageMaxBytes = 1000000`.
- `CountForCommit` (`int?`) — количество обработанных записей до коммита смещения.
- `SerializationType = Json` (или `Avro` — экспериментальный).
- `AutoOffsetReset = Earliest` — чтение с начала лога для новых групп (игнорируется, если есть сохранённый offset).

`ProducerOptions`:

- `QueueBufferingMaxMs = 0`, `QueueBufferingMaxKbytes = 4000000`, `BatchNumMessages = 10000`, `MessageMaxBytes = 1000000`, `MessageTimeoutMs = 5000`.
- `SerializationType = Json`.

`LogOptions`:

- `DebugLogLevel = Debug`, `InformationLogLevel = Information`, `EnableLogging = true`, `MaxLogMessageBodySize = 8192`.
- `UseDefaultMasking = true` + `DefaultPrivateProperties` (cookie, token, password, pan, cvc, ...), `PrivateProperties` — доп. свойства.

## Поведение

- Publisher: `IKafkaPublisher<TOptions>` (`KafkaJsonPublisher`/`KafkaAvroPublisher`). Поддержка отправки с заголовками (`Dictionary<string, string>`), custom factory сериализации (4.2.0).
- Subscriber: `IKafkaSubscriber<TOptions>` (`KafkaJsonSubscriber`/`KafkaAvroSubscriber`). Consumer использует `consumer.Consume(cancellationToken)` (4.3.0, `LongPollingTimeout` больше не используется).
- `IEventHandler<TEvent>`: `Task<EventHandleResult> Handle(TEvent, EventHandleContext, CancellationToken)` (4.3.0, с поддержкой прерывания); прежний метод `[Obsolete]`.
- **Контекст логирования через заголовки Kafka**: `RequestId`, `BsnOperationId`, `BsnUser` передаются и восстанавливаются (3.6.0). `IMessageContextProvider.FillLogHeaders(Dictionary<string, string?>)` (4.3.0, breaking) — добавляет строковые заголовки.
- Заголовки с `null`-значениями фильтруются при отправке (4.3.0).
- Health check: `KafkaHealthCheck<TOptions>` (Scoped); для авто-хелсчеков рекомендуется исключать тег `Kafka`: `.AddAutoHealthChecks(Configuration, opt => opt.ExceptContainsTags.Add("Kafka"))`.

## Метрики / наблюдаемость

Домен не экспортирует OpenTelemetry-метрики. Наблюдаемость — через логирование producer/consumer (`LogOptions`), маскирование полей, передачу trace-контекста через заголовки и health check. Бенчмарков нет.

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 4.4.0 | 09.07.2026 | Confluent.Kafka → 2.14.0 (librdkafka v2.14.0); Chr.Avro 10.13.1 | нет |
| 4.3.0 | 03.07.2026 | `IMessageContextProvider.FillLogHeaders` (breaking); `IEventHandler.Handle` с прерыванием; `AutoOffsetReset`; фильтр null-заголовков; перегрузки с string-заголовками | да |
| 4.2.1 | 07.05.2026 | `Abdt.Infrastructure.Logging` → 6.2.* | нет |
| 4.2.0 | 23.04.2026 | Фабрика сериализации сообщений | нет |
| 4.1.0 | 17.04.2026 | Независимые `IKafkaEventBus<TOptions>` через обобщённый интерфейс | нет |
| 4.0.1 | 19.03.2026 | Фикс завершения цикла обработки при остановке сервиса | нет |
| 4.0.0 | 20.02.2026 | Поддержка .NET 10 | да |
| 3.6.1 | 20.02.2026 | Фикс NRE при логировании сообщений без заголовков | нет |
| 3.6.0 | 06.02.2026 | Логирование producer/consumer; маскирование; контекст через заголовки; ReadMe | нет |
| 3.5.0 | 05.12.2025 | Авто-регистрация health check | нет |
| 3.4.0 | 23.09.2025 | SASL/SSL-настройки (SaslUsername/Password/Mechanism, SecurityProtocol, Ssl*Pem) | нет |
| 3.3.0 | 04.09.2025 | Generic-метод отправки без messageId; `IEventMessage` → `[Obsolete]` | нет |
| 3.2.0 | 31.07.2025 | SASL/SecurityProtocol; заголовки в публикуемые сообщения; опция смены сериализации | нет |
| 3.1.0 | 16.05.2025 | Directory.Packages.props; удалён избыточный проект | нет |
| 3.0.0 | 14.05.2025 | .NET 8; фикс развёртывания в alpine | да |
| 2.2.3 | 27.10.2022 | Заголовки в `EventHandleContext`; `IncludeMessageHeadersToHandleContext` | нет |
| 2.2.0 | 17.12.2021 | .NET 6 | нет |

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[entities/abdt-logging]], [[entities/abdt-monitoring]], [[topics/abdt]].
- Зависит от `Abdt.Infrastructure.Logging` 6.2.* (контекст логирования, маскирование — см. [[entities/abdt-logging]]).
- Health check интегрируется с `Abdt.Infrastructure.Monitoring.HealthCheck` (см. [[entities/abdt-monitoring]]).
- Базируется на `Confluent.Kafka` 2.14.0 + `Chr.Avro.Confluent`/`Chr.Avro.Json` 10.13.1.
- Используется для интеграционных событий: публикуются **после** SaveChanges (в отличие от локальных domain events — см. [[concepts/domain-event-interceptor]]).

## Грабли

- **`KafkaOptions` устарел**: будет удалён; создавайте собственную реализацию `IKafkaInstance` в сервисе. Для нескольких подключений — разные `TOptions : IKafkaInstance`, иначе `InvalidOperationException` «уже зарегистрирована».
- **`IMessageContextProvider.FillLogHeaders` (4.3.0, breaking)**: если реализация была переопределена для фильтрации null-заголовков — можно убрать, теперь это делается автоматически.
- **`LongPollingTimeout` не используется** (4.3.0): перешли на `consumer.Consume(cancellationToken)`.
- **`IEventMessage`-перегрузка отправки устарела** (3.3.0): возможны проблемы с сериализацией — используйте generic-метод без messageId.
- **NRE при логировании сообщений без заголовков**: исправлено в 3.6.1; на старых версиях избегать пустых заголовков.
- **Health check auto-register**: при нескольких регистрациях может дублироваться — исключайте тег `Kafka` из авто-хелсчеков.

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
