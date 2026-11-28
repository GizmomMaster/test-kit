---
type: entity
title: LiveBPM — события и старт процессов
description: Детализация Abdt.LiveBpm — ключевые сервисы (IStartProcessService, ITriggerMessageService, IDeploymentService), domain events SDK, EventProducers (RabbitMQ).
tags: [abdt, livebpm, camunda, rabbitmq, domain-events, process-start, trigger-message]
updated: 2026-11-04
sources:
  - gitlab.akbars.tech/livebpm/Abdt.LiveBpm (id=909, branch=dev, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.LiveBpm.Core/Abstractions/Common/IStartProcessService.cs
  - src/Abdt.LiveBpm.Core/Abstractions/Common/ITriggerMessageService.cs
  - src/Abdt.LiveBpm.Core.EventHandling.RabbitMq/Entry.cs
  - src/Abdt.LiveBpm.Deployment.Camunda/Entry.cs
---

# LiveBPM — события и старт процессов

> Детализация [[entities/abdt-livebpm]]: сервисы взаимодействия с процессом (старт, сообщения,
> деплой), подписка на события SDK и конфигурация EventProducers (RabbitMQ). Хендлеры —
> [[entities/abdt-livebpm-handlers]].

## Ключевые сервисы

### IStartProcessService

```csharp
Task<StartProcessResponse> StartProcess(DocumentInfo document, string schemeKey, ...);
Task<StartProcessResponse> StartProcess(string documentId, string schemeKey, ...);
Task<StartProcessResponse> StartProcess(string documentId, string businessKey, string schemeKey, ...);
```

Старт BPMN-процесса по документу. `schemeKey` = Process-definition's Version Tag.

### ITriggerMessageService

```csharp
Task<TriggerMessageResponse> TriggerMessageRaw(string processId, string messageName, ...);  // без Event Handler
Task<TriggerMessageResponse> TriggerMessage<TMessage>(TriggerMessageRequest<TMessage> request, ...);
Task<TriggerMessageResponse> TriggerAsyncMessage<TMessage>(TriggerAsyncMessageRequest<TMessage> request, ...);
```

REST API: `api/liveBpm/core/triggerMessage/{processId}/{messageName}/triggerMessageRaw`.

### IDeploymentService / IDatabaseMigrationsRunner

Деплой BPMN-схем и миграции БД. Вызываются автоматически в `UseLiveBpm` (если `AutoDeploySchemes` / `AutoMigrate` = true).

## Domain Events (SDK)

Подписка на события SDK (через MediatR-подобный механизм, `INotificationHandler<T>`):

| Событие | Описание |
|---------|----------|
| `IncidentEvent` | Событие об инциденте |
| `MediatorTimeoutEvent` | TimeoutException на FetchAndLock (Camunda недоступна) |
| `MessageNotHandledEvent` | Невозможность обработать Event |
| `ProcessFinalizedEvent` | Завершение процесса (отправляется обработчиком финального этапа, не автоматически) |
| `SupportErrorEvent` | Ошибка для Support (отправляется обработчиком, не автоматически) |

Регистрация: `services.AddIncidentHandler<T>()`, `AddMediatorTimeoutHandler<T>()`, `AddTaskFailHandler<T>()`, `AddMessageHandleErrorHandler<T>()`, `AddSupportErrorHandler<T>()`.

## EventProducers (RabbitMQ)

Именованный список ConnectionStrings к RabbitMQ:

```json
{
  "EventProducers": {
    "ConnectionStrings": {
      "default": "host=127.0.0.1:5672;publisherConfirms=true;username=rabbit;password=rabbit;requestedHeartbeat=3600",
      "CRM": "host=127.0.0.1:5672;..."
    }
  }
}
```

Каждый EventHandler привязывается к Producer через `ProducerKey` (по умолчанию `"default"`). При отсутствии зарегистрированного EventProducer — Exception.

## Связанные страницы

- [[entities/abdt-livebpm]] — обзор, DI-регистрация, конфигурация, грабли
- [[entities/abdt-livebpm-handlers]] — типы хендлеров, settings, best practices
- [[entities/abdt-queue]] — Abdt.Infrastructure.Queue (RabbitMQ)
