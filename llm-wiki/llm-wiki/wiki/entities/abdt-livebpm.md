---
type: entity
title: LiveBPM — Abdt.LiveBpm
description: ABDT SDK для интеграции с Camunda BPM — оркестрация бизнес-процессов: обзор, архитектура, пакеты, DI-регистрация (AddLiveBpm/UseLiveBpm), конфигурация, грабли; хендлеры — abdt-livebpm-handlers, события — abdt-livebpm-events.
tags: [abdt, livebpm, bpm, camunda, rabbitmq, redis, postgresql, sqlserver, orchestration]
updated: 2026-11-04
sources:
  - https://kb.akbars.ru/spaces/LP/pages/152595587/LiveBPM (Confluence, space "Live plus")
  - gitlab.akbars.tech/livebpm/Abdt.LiveBpm (id=909, branch=dev, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.LiveBpm.All/Entry.cs
  - src/Abdt.LiveBpm.All/LiveBpmConfiguration.cs
  - src/Abdt.LiveBpm.Core.Registration/RegistrationEntry.cs
  - samples/QuickStart/src/Abdt.MyDomain.MyApplication.Web/Startup.cs
  - topics/abdt.md
---

# LiveBPM — Abdt.LiveBpm

ABDT SDK для интеграции с **Camunda BPM** (v7.13+). Платформа оркестрации бизнес-процессов: исполнение BPMN-схем, обработка External Tasks, Receive Tasks (сообщения), асинхронных задач, user tasks, деплой BPMN-схем, логирование действий (ActionLogs), распределённые блокировки (Redis) и retry-политики. Исходник — `gitlab.akbars.tech/livebpm/Abdt.LiveBpm` (id=909, branch=`dev`), доступ — skill `abdt-gitlab` (read-only). Документация — Confluence space "Live plus" (`kb.akbars.ru/spaces/LP/pages/152595587`). Версия: **8.1.0**.

> Детальные страницы: [[entities/abdt-livebpm-handlers]] — типы хендлеров, settings (retry/lock), результаты, best practices, performance; [[entities/abdt-livebpm-events]] — старт процесса, trigger message, domain events, EventProducers; [[entities/abdt-livebpm-repo]] — пакеты монорепо, зависимости, CI/CD, тестирование, история версий.

## Назначение и область применения

LiveBPM — система оркестрации вызовов различных сервисов и приложений, в том числе с «ручными» этапами.

**Стоит применять, когда:**
- Нужно в определённой последовательности вызвать несколько систем (напр. заказ карты: проверка по чёрным спискам -> заведение продукта в АБС)
- Процессы могут иметь неограниченную длительность (напр. ипотечный кредит — несколько недель)
- Действия по истечении времени (напр. СМС, если клиент не пришёл в офис за 3 дня)
- Требуется участие человека (проверка сканов, звонок клиенту)

**Рассмотреть применение, если:** операция дольше 30 секунд; нужно дожидаться ответа от внешней системы; асинхронное взаимодействие (ожидание события).

**Компетенции команды:** .NET (интеграционная логика), Pytest (автотесты). Технологические сервисы: платформа оркестрации контейнеров, CI/CD, VCS.

## Глоссарий (BPMN + LiveBPM)

| Термин | Определение |
|--------|-------------|
| **Бизнес-процесс** | Последовательность этапов исполнения бизнес-сервиса (вне систем) |
| **Системный процесс** | Сценарий последовательности вызовов между системами |
| **Рабочий процесс (workflow)** | Исполняемый экземпляр конкретного процесса (BPMN) с текущим состоянием |
| **Контекст процесса** | Минимальный набор переменных для логических решений и запуска этапов |
| **Данные процесса** | Бизнес-значимые данные, срок жизни которых превышает срок жизни экземпляра процесса |
| **Этап процесса** | Атомарный шаг (действие) с точки зрения процесса |
| **External Task** | Внешняя задача (подтип Service Task в BPMN). Ставится BPM-движком, исполняет отдельный .NET-сервис |
| **Receive Task** | Задача на ожидание event-а для продолжения процесса |
| **User Task** | Задача, выполняемая человеком |
| **Handler (обработчик)** | C#-класс для вызова интеграционного кода и/или формирования Variables процесса |
| **Task Handler** | Подтип Handler для исполнения External Task |
| **Event Handler** | Подтип Handler для исполнения Receive Task |
| **Async Task Handler** | Подтип Handler для External Task в асинхронном режиме |
| **Handler Context** | Типизированный набор свойств, необходимый для исполнения обработчика |

## Архитектура

### Компоненты приложения

| Компонент | Назначение |
|-----------|-----------|
| **Entry Point** | Сервис, предоставляющий API для запуска рабочего процесса |
| **Event Reader** | Сервис для чтения событий из шины |
| **Orchestrator** | Сервис, исполняющий рабочие процессы и публикующий задачи (Camunda BPM Engine) |
| **Orchestrator Database** | Хранилище данных рабочих процессов (Camunda DB, Java). PostgreSQL или SQL Server |
| **LiveBpm Workers Database** | Хранилище исполнителей этапов (ActionLogs, .NET). PostgreSQL или SQL Server |
| **UI Adapter** | Сервис, в который обращается АРМ пользователя для обработки «ручных» задач |
| **Integration Service** | Сервисы для интеграции и вызова внешних систем |
| **Storage Provider** | Сервис хранилища сущностей предметной области |

### Интерфейсы системы

- **HTTP REST** — старт процессов, REST API, деплой схем
- **AMQP 0-9-1** — RabbitMQ для event handling
- **Kafka** — планируется (не реализовано)

### Компоненты Camunda

Camunda Modeler (BPMN 2.0, XML), Camunda Admin (администрирование), Camunda Cocktail/Cockpit (управление исполняющимися процессами), Camunda TaskList (базовый интерфейс «ручных» задач).

## Пакеты (монорепо src/)

Состав монорепо — таблица пакетов на странице [[entities/abdt-livebpm-repo]]; для подключения сервиса достаточно метапакета `Abdt.LiveBpm.All`.

## DI-регистрация

### AddLiveBpm / UseLiveBpm (метапакет Abdt.LiveBpm.All)

```csharp
services.AddLiveBpm(c =>
{
    c.AppName = "MyService";                          // required
    c.CamundaUrl = Configuration["App:CamundaUrl"];   // required
    c.DatabaseConnectionString = Configuration["DbConnectionString"];
    c.DatabaseType = DatabaseType.PostgreSql;
    c.EventProducers = Configuration.GetSection("EventProducers").Get<EventProducers>();
    // перекрытие настроек по умолчанию для всех handlers:
    c.ConfigureDefaultTaskHandlerSettings = s => { s.WorkerReplicas = 22; };
    c.ConfigureDefaultEventHandlerSettings = s => { s.ConsumerReplicas = 5; };
});

app.UseLiveBpm(serviceProvider);  // migrate + deploy + register handlers + Application.Configured()
```

`AddLiveBpm` последовательно регистрирует: Utils, MasterData, Metadata, Core, InternalCore, Units, Registration, HttpTaskHandling, RabbitMqEventHandling, CamundaClient, UserTaskHandling (optional), RedisLocks, AsyncOperationStorage, Database (SqlServer/PostgreSql), Deployment.

### Регистрация хендлеров

```csharp
// Простая регистрация
services.AddHandler<TaskHandler1>(topicName: "TaskHandler1");
services.AddEventHandler<EventHandler1>(messageName: "MessageName_EventHandler1");

// С конфигурацией
services.AddHandler<TaskHandler2>(c =>
{
    c.TopicName = "TaskHandler2";
    c.GroupName = "SomeAnotherGroupName";  // группировка в один Worker
    c.Settings = settings => { settings.RetryCount = 5; };
});

// Async-пара
services.AddAsyncHandler<AsyncTaskHandler2>(topicName: "AsyncTaskHandler2");
services.AddAsyncEventHandler<AsyncEventHandler2>();

// EventHandler с каналом RabbitMQ и привязкой к EventProducer
services.AddEventHandler<EventHandler1>(c =>
{
    c.ProducerKey = "CRM";  // ключ из EventProducers
    c.MessageName = "AsyncTaskHandler2";
    c.Channel.ExchangeName = "ExchangeName";
    c.Channel.QueueName = "QueueName";
    c.Channel.RoutingKey = "RoutingKey";
    c.Settings = settings => { settings.ConsumerReplicas = 2; settings.LocalRetryCount = 3; };
});

// Message Triggering (без RabbitMQ, через ITriggerMessageService)
services.AddEventHandler<TriggerMessageEventHandler>(c =>
{
    c.MessageName = "TriggerMessage";
    c.ChannelType = ChannelType.Own;
});
```

### Регистрация в MVC

```csharp
services.AddMvc(opt => { ... }).AddLiveBpm();  // + LiveBpmClientExceptionFilter + API
// или только API:
services.AddMvc().AddLiveBpmApi();
```

### Индивидуальные методы регистрации (вместо Abdt.LiveBpm.All)

| Метод | Назначение |
|-------|-----------|
| `AddLiveBpmCore` | Public зависимости уровня SDK |
| `AddLiveBpmInternalCore` | Внутренние зависимости SDK |
| `AddLiveBpmUnits` | Pipeline (декораторы) |
| `AddHttpTaskHandling` | Workers для TaskHandlers via HTTP |
| `AddRabbitMqEventHandling` | Consumers для EventHandlers via RabbitMQ |
| `AddCamundaAsyncOperationStorage` | Async operation storage via Camunda |
| `AddLiveBpmRegistration` | Сервисы регистрации обработчиков |
| `AddLiveBpmUtils` | Утилиты |
| `AddCamundaClient` | Camunda HTTP Client |
| `AddCamundaMappingProfiles` | Маппинг-профили для Camunda HTTP Client |
| `AddLiveBpmApi` | API от SDK |
| `AddLiveBpmSqlServer` | ActionLogs storage via SQL Server |
| `AddLiveBpmRedisLocks` | Глобальные блокировки via Redis |
| `AddLiveBpmMasterData` / `AddLiveBpmMasterDataJson` | MasterData |

## Конфигурация (LiveBpmConfiguration)

### Обязательные параметры

| Параметр | Описание |
|----------|---------|
| `AppName` | Уникальное имя приложения |
| `CamundaUrl` | URL Camunda engine |
| `EventProducers` | Именованный список EventProducer-ов (ConnectionString к RabbitMQ). Обязательно для Event Handlers |

### Общие настройки

| Свойство | Тип | Default | Описание |
|----------|-----|---------|----------|
| `DatabaseConnectionString` | string | `""` | Коннект к БД (ActionLogs). Пусто = компонент отключён |
| `DatabaseType` | `DatabaseType` | `SqlServer` | `SqlServer` или `PostgreSql` |
| `AutoMigrate` | bool | `true` | Автомиграция БД при старте |
| `RedisConnectionString` | string | `""` | Коннект к Redis (distributed locks). Пусто = отключено |
| `CamundaTimeout` | TimeSpan | 5 min | Timeout Camunda API (long polling) |
| `PrivateFields` | string[] | `null` | Поля для маскирования (default: `cardNumber`, `card`, `cvv`, `cvc`) |
| `LogMaskingEnabled` | bool | `true` | Включить маскирование |
| `AutoDeploySchemes` | bool | `true` | Автодеплой BPMN при старте |
| `DeploySchemesFolder` | string | `resources/bpmn` | Папка с `*.bpmn` (рекурсивный поиск) |
| `DeployChangedOnly` | bool | `true` | Деплоить только изменённые схемы |
| `DeployDuplicateFiltering` | bool | `true` | Фильтр дубликатов |
| `LogLevel` | `LogLevel` | `Debug` | Уровень логирования SDK |
| `WaitUntilHostIsConfigured` | int | 240 | Timeout старта (сек) |
| `CamundaRabbitMqConnectionString` | string | — | Для user task handling |
| `MasterDataJsonDataSet` | `JsonReferenceBooksDataSet` | `new()` | Master data |

Настройки handlers (defaults/override, retry/lock) — [[entities/abdt-livebpm-handlers]]; EventProducers — [[entities/abdt-livebpm-events]].

## Грабли

- **`AppName` и `CamundaUrl` обязательны** — `Guard.NotEmpty` при отсутствии
- **`EventProducers` обязателен для Event Handlers** — Exception `"eventProducer != null"` при отсутствии
- **`MapOut`** — запрашивать сущность заново (не использовать из контекста) для retry
- **Lean `ITaskHandler`** — нельзя запустить вне процесса
- **`ErrorLevel.FatalError`** — завершает процесс; `ErrorLevel.Error` — допускает повторы
- **`WithIncident(true)`** — инцидент немедленно, без повторов
- **Typed variables** (с v3.4.3) — `Dictionary<string, VariableValue>` вместо `Dictionary<string, string>`
- **`ExternalProcessId`** (с 5.0.2) — не генерируется автоматически; устанавливать явно
- **`$LiveBpm:RetryIndex`** — системная переменная External Task (счётчик попыток)
- **Redis и SQL опциональны** (с 3.0.2) — пустые ConnectionString = компонент отключён
- **Camunda long polling** — OpenShift timeout 30s, поэтому default `LongPollingTimeout` = 25s

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[topics/abdt]], [[entities/abdt-lightbpm]], [[entities/abdt-logging]], [[entities/abdt-queue]], [[entities/abdt-caching]], [[entities/abdt-monitoring]].
- **LightBPM** ([[entities/abdt-lightbpm]]): embedded-аналог на Durable Task Framework (in-process, без Camunda) — аналогичный API, бесшовный переход.
- **ABDT-инфраструктура**: Logging (request logging, маскирование), Queue.RabbitMq (event handling), Caching.Redis (distributed locks), Monitoring.HealthCheck (`TaskWorkersHealthCheck`) — версии в [[entities/abdt-livebpm-repo]].
- **Camunda**: v7.13+ (REST API + PostgreSQL support с v5.0.0). Базируется на Camunda External Task API (HTTP long-polling) + RabbitMQ (event handling, user tasks).

См. также: [[entities/abdt-packages]], [[topics/abdt]]
