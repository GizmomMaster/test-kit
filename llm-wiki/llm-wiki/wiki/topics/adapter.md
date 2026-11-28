---
type: topic
title: Адаптер-сервисы и интеграции
description: Структура адаптер-сервиса из шаблона (флаг adapter) — слои, composition root, endpoint discovery и API Versioning, инфраструктурные адаптеры; клиенты и события — adapter-clients.
tags: [adapter, integration, composition-root, template, kafka, eventbus]
updated: 2026-11-04
sources:
  - src/Abdt.SomeDomain.AdapterService.Web/Startup.cs
  - src/Abdt.SomeDomain.AdapterService.Web/Program.cs
  - src/Abdt.SomeDomain.AdapterService.Web/HostedServices/EventBusHostedService.cs
  - src/Abdt.SomeDomain.AdapterService.Api/EndpointExtensions.cs
  - src/Abdt.SomeDomain.AdapterService.Api/Endpoints/GetPetById.cs
  - src/Abdt.SomeDomain.AdapterService.Infrastructure/EventBus/Entry.cs
  - README.md
---

# 12 — Адаптер-сервисы и интеграции

> Адаптер-сервис — сервис-прослойка между внешними системами (REST/SOAP/очереди) и внутренним доменом. Создаётся из шаблона ABDT ServiceTemplate с флагом `adapter`. Пример ниже — по сгенерированному проекту `Abdt.SomeDomain.AdapterService`.
> Генерация клиентов REST/SOAP, Transformation и доменные/интеграционные события — [[topics/adapter-clients]].

## Назначение

Адаптер:
- вызывает внешние REST/SOAP-сервисы через сгенерированные клиенты;
- принимает входящие интеграционные события (Kafka) и транслирует их во внутренние доменные события;
- публикует исходящие интеграционные события (Kafka) через доменную абстракцию `IEventBus`;
- выставляет собственный HTTP API (Minimal API + API Versioning + OpenApi) для потребителей.

## Структура решения

8 проектов, направление зависимостей:

```
Contracts (netstandard2.1)        ← контракты, публикуемые в NuGet; ни от кого не зависит
SharedKernel (net10.0)            ← абстракции, domain events; ни от кого не зависит
Integration (net10.0)             → Contracts            (клиенты внешних систем, handlers, Tools)
Transformation (net10.0)          → Integration          (мапперы + DTO трансформации)
Infrastructure (net10.0)          → SharedKernel, Contracts  (адаптеры EventBus/Queue/Cache/S3)
Api (net10.0)                     → Integration, SharedKernel, Transformation  (endpoints)
Web (net10.0, Sdk.Web)            → Api, Infrastructure, Integration  (composition root)
UnitTests / IntegrationTests      → тестируемые сборки
```

Ключевое отличие от «обычного» сервиса: **Integration** (клиенты внешних систем + Tools генерации) и **Transformation** (изоляция внешних контрактов от внутренних DTO). Infrastructure реализует абстракции SharedKernel, **не** зависит от Integration.

## Composition root

`Program.cs` строит `WebApplication` через `Startup` (см. [[concepts/entry-pattern]]): конфигурация → логирование → `Startup.ConfigureServices` → `Startup.Configure`.

`Startup.ConfigureServices` собирает подслои цепочкой `Add*`-вызовов (каждый — `Entry.cs` соответствующего слоя):

```csharp
services.AddOpenTelemetrySystemMetrics(...);
services.AddAutoHealthChecks(...).ForwardToMetrics(...);
services.AddRequestLogging(...);
services.AddCorsPolicy(...);
services.AddCache(redisConn, redisPrefix);          // Infrastructure/Cache
services.AddQueue(rabbitConn);                       // Infrastructure/Queue
services.AddHostedService<ConsumerHostedService>();  // Rabbit consumer
services.AddAwsS3Storage(...);                       // Infrastructure/FileStorage
services.AddEventBus(() => new SimpleKafka(...));    // Infrastructure/EventBus
services.AddHostedService<EventBusHostedService>();  // Kafka consumer
services.AddIntegrationEventHandlers([typeof(Integration.Entry).Assembly]);
services.AddSoapHelloServiceClient(...);             // Integration/Clients/SoapClient
services.AddPetStoreClient(...);                     // Integration/Clients/PetstoreClient
services.AddEndpoints([typeof(EndpointExtensions).Assembly]);
```

`Startup.Configure` — middleware-конвейер: path base, health checks, OpenTelemetry endpoints, CORS, routing, OpenApi/Swagger UI, request logging, exception handler.

## Endpoint discovery и API Versioning

- Каждый endpoint реализует `IEndpoint` (обычно через `EndpointBase` — см. [[concepts/endpoint-base]]), `EndpointBase` принуждает задавать `Name`.
- Сканирование сборок через Scrutor (см. [[entities/scrutor]]):

```csharp
serviceCollection.Scan(scan => scan
    .FromAssemblies(assemblies)
    .AddClasses(c => c.AssignableTo<IEndpoint>())
    .AsImplementedInterfaces()
    .WithTransientLifetime());
```

- `MapEndpoints` маппит все `IEndpoint` в route group `api`.
- API Versioning — `Asp.Versioning.Http` по сегменту URL (`UrlSegmentApiVersionReader`, default `v1`), OpenApi — `Microsoft.AspNetCore.OpenApi` + document transformers, документ на версию через `WithDocumentPerVersion()`. См. [[topics/endpoints]], [[entities/asp-versioning]], [[concepts/openapi]].

Пример endpoint-адаптера (вызов внешнего сервиса + маппинг в ответ):

```csharp
public class GetPetById : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("v1/pet/{id:long}", async ([FromServices] IPetApi client, long id) =>
            {
                var response = await client.GetPetByIdAsync(id);
                return TypedResults.Ok(response.ToGetPetResponse());
            })
            .Produces<GetPetResponse>()
            .WithName("GetPetByIdAsync")
            .WithTags("Pets");
    }
}
```

## Инфраструктурные адаптеры

Каждый слой Infrastructure имеет `Entry.cs` (см. [[concepts/entry-pattern]]):

| Слой | Entry-метод | Пакет | Назначение |
|------|-------------|-------|-----------|
| EventBus | `AddEventBus` | `Abdt.Infrastructure.EventBus.Kafka` | `IEventBus` → Kafka, `KafkaHostedService` |
| Queue | `AddQueue` | `Abdt.Infrastructure.Queue.RabbitMq.DI` | RabbitMQ, `RabbitHostedService` |
| Cache | `AddCache` | `Abdt.Infrastructure.Caching.Redis.AspNetCore` | Redis, scaling (multiplexers) |
| FileStorage | `AddAwsS3Storage` | `AWSSDK.S3` + `AWSSDK.Extensions.NETCORE.Setup` | S3/MinIO, `LoggingHttpHandler` |

`CriticalHostedService` (`SharedKernel/Services/`) — базовый класс для hosted services, требующих корректного запуска/остановки (scope-фабрика, logging). `ConsumerHostedService` (Rabbit) и `EventBusHostedService` (Kafka) наследуются от него.

## Конфигурация

`appsettings.json`, секция `App`: `SoapClientOptions`, `PetStoreClientOptions`, `RedisCacheConnection`/`RedisCachePrefix`, `RabbitConnectionString`, `Storage*` (S3), `Kafka` (BrokerEndpoints, Schema Registry, SASL, SSL). Дополнительно: `CorsOrigins`, `GlobalPrefix`, `RabbitOptions`, `Logging`, `OpenTelemetry`, `UseSwagger`.

Конфигурация валидируется через `WithAbdtValidation` (см. [[entities/abdt-configuration-validation]]), `RabbitOptions` — `ValidateDataAnnotations` + `ValidateOnStart`.

## CPM и Quality Gates

Версии пакетов централизованы в `Directory.Packages.props` (см. [[concepts/central-package-management]]), переменные `AbdtLoggingPackageVersion`, `AbdtProtoPackageVersion`, `MicrosoftPackageVersion`. Обязательные пакеты Quality Gates (см. [[topics/abdt]], [[entities/abdt-packages]]) не удалять: `Protoobp.Trace.Bundle`, `Abdt.Infrastructure.OpenTelemetry.Metrics`, `Abdt.Infrastructure.CodeAnalysis.Configuration`.

## Пошаговый рецепт создания нового адаптера

1. **Создать проект** из шаблона с флагом `adapter` (см. `template-scaffolder`, команду `create-project`).
2. **REST-клиент**: отредактировать `Tools/OpenApiGenerator.cmd` (URL спецификации, `packageName`), запустить, добавить `Entry.cs` по примеру `Clients/PetstoreClient/Entry.cs`, зарегистрировать в `Startup`. Детали генерации — [[topics/adapter-clients]].
3. **SOAP-клиент**: отредактировать `Tools/SoapServiceGenerator.cmd` (URL WSDL, namespace), запустить, реализовать обёртку по примеру `Clients/SoapClient/Client/HelloServiceClient.cs`, зарегистрировать через `AddSoapHelloServiceClient`-аналог. Детали — [[topics/adapter-clients]].
4. **Transformation**: в `Transformation/Contracts/` описать внутренние DTO ответов, в `Transformation/Mappers/` — extension-методы маппинга из сгенерированных типов ([[topics/adapter-clients]]).
5. **Endpoints**: в `Api/Endpoints/` добавить `IEndpoint`-классы, вызывающие клиенты и маппящие ответы.
6. **Входящие события**: в `Integration/IntegrationHandlers/` добавить `IEventHandler<T>`, в `EventBusHostedService` — `Subscribe<TEvent, THandler>` с topic/group ([[topics/adapter-clients]]).
7. **Исходящие события**: в `Contracts/Events/` — публичное событие, в домене — `IntegrationDomainEventBase` с `MessageId`/`Topic`, `IIntegrationEventMapper<T>` для маппинга, публиковать через `IEventBus`/`DomainEventDispatcher` ([[topics/adapter-clients]]).
8. **Конфигурация**: заполнить `appsettings.json` (`App:Kafka`, `App:SoapClientOptions`, `App:PetStoreClientOptions`, `App:RabbitConnectionString`, `App:RedisCacheConnection`, `Storage*`).
9. **Тесты**: UnitTests (логика мапперов/handlers), IntegrationTests (`WebApplicationFactory`, см. [[entities/web-application-factory]], [[topics/testing]]).

## Связанные страницы

- [[topics/adapter-clients]] — генерация клиентов REST/SOAP, Transformation, доменные и интеграционные события
- [[topics/architecture]] — Vertical Slice, направление зависимостей, Entry-паттерн
- [[topics/endpoints]] — EndpointBase, ValidationFilter, OpenApi, API Versioning
- [[topics/abdt]] — ABDT-специфика, Quality Gates, CI/CD
- [[concepts/entry-pattern]] — Entry-классы для DI-регистрации
- [[concepts/endpoint-base]] — EndpointBase
- [[concepts/central-package-management]] — CPM
- [[entities/abdt-configuration-validation]] — валидация конфигурации
