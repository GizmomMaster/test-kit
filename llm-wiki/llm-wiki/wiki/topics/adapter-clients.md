---
type: topic
title: Адаптер-сервисы — клиенты, Transformation и события
description: Детализация adapter — генерация клиентов REST (OpenAPI) и SOAP (WSDL), изоляция контрактов Transformation, доменные и интеграционные события (Kafka, IEventBus).
tags: [adapter, integration, soap, openapi, kafka, eventbus, transformation]
updated: 2026-11-04
sources:
  - src/Abdt.SomeDomain.AdapterService.Integration/Entry.cs
  - src/Abdt.SomeDomain.AdapterService.Integration/IntegrationHandlers/InvoicePayedEventHandler.cs
  - src/Abdt.SomeDomain.AdapterService.Integration/Clients/PetstoreClient/Entry.cs
  - src/Abdt.SomeDomain.AdapterService.Integration/Clients/SoapClient/Entry.cs
  - src/Abdt.SomeDomain.AdapterService.Integration/Clients/SoapClient/Client/HelloServiceClient.cs
  - src/Abdt.SomeDomain.AdapterService.Integration/Tools/OpenApiGenerator.cmd
  - src/Abdt.SomeDomain.AdapterService.Integration/Tools/SoapServiceGenerator.cmd
  - src/Abdt.SomeDomain.AdapterService.Infrastructure/EventBus/KafkaEventBusAdapter.cs
  - src/Abdt.SomeDomain.AdapterService.Infrastructure/EventBus/SimpleKafka.cs
  - src/Abdt.SomeDomain.AdapterService.Infrastructure/EventBus/Core/KafkaHostedService.cs
  - src/Abdt.SomeDomain.AdapterService.SharedKernel/Abstraction/IEventBus.cs
  - src/Abdt.SomeDomain.AdapterService.SharedKernel/Abstraction/IIntegrationEventMapper.cs
  - src/Abdt.SomeDomain.AdapterService.SharedKernel/Event/DomainEvent.cs
  - src/Abdt.SomeDomain.AdapterService.SharedKernel/Event/DomainEventDispatcher.cs
  - src/Abdt.SomeDomain.AdapterService.Transformation/Mappers/PetShopMapper.cs
---

# Адаптер-сервисы — клиенты, Transformation и события

> Детализация [[topics/adapter]]: интеграционные клиенты (генерация REST/SOAP), изоляция
> внешних контрактов (Transformation) и события (публикация/подписка Kafka). Структура
> решения и composition root — на родительской странице.

## Интеграционные клиенты

Клиенты живут в `Integration/Clients/<NameClient>/`, каждый со своим `Entry.cs` (регистрация в DI) и `Options/`. Инструменты генерации — в `Integration/Tools/` (появляются только при флаге `adapter`).

### REST — генерация из OpenAPI

`Tools/OpenApiGenerator.cmd` запускает `openapitools/openapi-generator-cli` (через docker) с генератором `csharp`:

```cmd
docker run --rm -v "%cd%:/local" openapitools/openapi-generator-cli ^
       generate -g csharp -o /local/Clients/PetstoreClient ^
       -i https://petstore.swagger.io/v2/swagger.json ^
       --additional-properties=targetFramework=net8.0,validatable=false,packageName=Abdt.SomeDomain.AdapterService.Integration.PetstoreClient
```

Регистрация (`Clients/PetstoreClient/Entry.cs`) — через сгенерированный `AddApi(action)` с настройкой `HostConfiguration`: tokens (`OAuthToken`, `ApiKeyToken`), JSON-конвертеры, HttpClient (BaseAddress) + Polly-политики и request logging:

```csharp
options.AddApiHttpClients(client => client.BaseAddress = new Uri(clientOptions.BaseUrl),
    clientBuilder => clientBuilder
        .AddRequestLogging(...)
        .AddRetryPolicy(2)
        .AddTimeoutPolicy(TimeSpan.FromSeconds(5))
        .AddCircuitBreakerPolicy(10, TimeSpan.FromSeconds(30)));
```

> Альтернатива — source-генератор `Abdt.Infrastructure.HttpClientGenerator` из `*.openapi` (см. [[entities/abdt-generators]]); в шаблоне по умолчанию используется docker-генератор.

### SOAP — генерация из WSDL

`Tools/SoapServiceGenerator.cmd` запускает `dotnet-svcutil` (WCF, см. `dotnet/wcf`):

```cmd
dotnet-svcutil https://apps.learnwebservices.com/services/hello?WSDL ^
       --outputFile HelloService.cs ^
       -n "*,Abdt.SomeDomain.AdapterService.Integration.HelloService"
```

Сгенерированный `ServiceReference/HelloService.cs` содержит `HelloEndpointClient` (WCF-прокси). Поверх него — тонкая обёртка `IHelloServiceClient` / `HelloServiceClient`, регистрируемая в `Entry.AddSoapHelloServiceClient`:

```csharp
serviceCollection.AddScoped<HelloEndpoint>(sc =>
{
    var client = new HelloEndpointClient(HelloEndpointClient.EndpointConfiguration.HelloEndpointPort);
    client.Endpoint.Address = new EndpointAddress(new Uri(options.Url));
    client.Endpoint.EndpointBehaviors.Add(new EndpointBehavior(
        sc.GetService<IHttpMessageHandlerFactory>(), options.ExternalSystem,
        sc.GetServices<IClientMessageInspector>().ToArray()));
    return client;
});
serviceCollection.AddTransient<IHelloServiceClient, HelloServiceClient>();
```

`EndpointBehavior` (`Integration/Utils/Soap/EndpointBehavior.cs`) прокидывает в WCF-клиент `HttpMessageHandler` из DI (именованный HttpClient) и message inspectors. Утилиты SOAP — в `Integration/Utils/Soap/`: `SoapSecurityHeader` (WS-Security UsernameToken), `MessageInspectors/` (`LoggerMessageInspector`, `AddHeaderMessageInspector`, `AddSoapSecurityHeaderMessageInspector`).

### Прочие Tools

- `Tools/DbScaffold.cmd` — `dotnet linq2db scaffold -i db.json` (реверс-инжиниринг БД, см. `linq2db` CLI).
- `Tools/db.json` — конфиг scaffold.

## Transformation — изоляция контрактов

`Transformation/` хранит внутренние DTO и мапперы, изолирующие сгенерированные внешние типы от публичного API сервиса:

- `Contracts/` — record-DTO ответов (`GetPetResponse`, `SayHelloApiResponse`, enum `Status`, `CategoryDto`, `TagDto`).
- `Mappers/` — статические классы с extension-методами `To*Response` / `To*Request` (`PetShopMapper`, `HelloServiceMapper`).

Маппер читает сгенерированный `IGetPetByIdApiResponse` (через `TryOk`) и собирает внутренний `GetPetResponse`:

```csharp
public static GetPetResponse? ToGetPetResponse(this IGetPetByIdApiResponse response)
    => response.TryOk(out var result)
        ? new GetPetResponse((Status?)result.Status, result.Name, result.PhotoUrls, result.Id,
              new CategoryDto(result.Category?.Id, result.Category?.Name),
              result.Tags?.Select(x => new TagDto(x.Id, x.Name)).ToList())
        : null;
```

Transformation зависит от Integration (мапперы используют сгенерированные типы); Api зависит от Transformation. Внешние контракты не утекают в Api/Contracts.

## Доменные и интеграционные события

Иерархия событий в `SharedKernel/Event/`:

```
IDomainEvent (OccurredOn)
  └─ DomainEventBase (record, OccurredOn internal set)
       └─ IntegrationDomainEventBase (MessageId, Topic — abstract)
```

`DomainEventDispatcher` (см. [[concepts/domain-event-interceptor]]) разделяет два потока:
- **Локальные** (`DispatchAsync`) — обработчики `IDomainEventHandler<>`, регистрируются как **keyed transient** по `EventType.FullName` (сканирование сборок в `SharedKernel/Event/Entry.cs`).
- **Интеграционные** (`DispatchIntegrationAsync`) — публикуются через `IEventBus`.

### Исходящие события (publish)

`IEventBus` (SharedKernel-абстракция) реализован в Infrastructure адаптером `KafkaEventBusAdapter` поверх `IKafkaEventBus<SimpleKafka>` (из `Abdt.Infrastructure.EventBus.Kafka`, см. [[entities/abdt-eventbus]]):

```csharp
internal sealed class KafkaEventBusAdapter(IServiceProvider serviceProvider) : IEventBus
{
    public async Task PublishAsync<TEvent>(TEvent domainEvent, CancellationToken ct = default)
        where TEvent : IntegrationDomainEventBase
    {
        var kafkaBus = serviceProvider.GetRequiredService<IKafkaEventBus<SimpleKafka>>();
        var payload = ResolvePayload(domainEvent);
        await kafkaBus.PublishAsync(payload, domainEvent.MessageId, domainEvent.Topic);
    }

    private object ResolvePayload<TEvent>(TEvent domainEvent) where TEvent : IntegrationDomainEventBase
    {
        var mapper = serviceProvider.GetService<IIntegrationEventMapper<TEvent>>();
        return mapper is null ? domainEvent : mapper.ToContract(domainEvent);
    }
}
```

`IIntegrationEventMapper<TIntegration>` (`SharedKernel/Abstraction/`) маппит интеграционное доменное событие в **публичное контрактное** событие из `Contracts/Events/` для публикации. Если маппер не зарегистрирован — публикуется само событие.

`SimpleKafka` (`Infrastructure/EventBus/SimpleKafka.cs`) — record-конфигурация `IKafkaInstance` (BrokerEndpoints, Schema Registry, SASL, SSL/mTLS, LogOptions). Регистрация: `AddEventBus(() => new SimpleKafka(...))` → `AddKafkaEventBus` + `AddSingleton<IEventBus, KafkaEventBusAdapter>()`.

### Входящие события (subscribe)

Обработчик внешнего события реализует `IEventHandler<T>` (из `Abdt.Infrastructure.EventBus.Kafka.Abstractions`), живёт в `Integration/IntegrationHandlers/`:

```csharp
public class InvoicePayedEventHandler(ILogger<InvoicePayedEventHandler> logger)
    : IEventHandler<InvoicePayedEvent>
{
    public Task<EventHandleResult> Handle(InvoicePayedEvent message, EventHandleContext context)
    {
        // Рекомендуется транслировать во внутреннее доменное событие
        logger.LogInformation("Счёт {InvoiceId} ... оплачен", message.InvoiceId);
        return Task.FromResult(EventHandleResult.Ok());
    }
}
```

Регистрация — сканирование сборок через Scrutor в `Integration/Entry.AddIntegrationEventHandlers`:

```csharp
serviceCollection.Scan(scan => scan
    .FromAssemblies(assemblies)
    .AddClasses(c => c.AssignableTo(typeof(IEventHandler<>)))
    .AsSelf()
    .WithTransientLifetime());
```

Подписка — в `Web/HostedServices/EventBusHostedService` (наследник `KafkaHostedService` → `CriticalHostedService`):

```csharp
protected override Task StartAsyncCritical(CancellationToken cancellationToken)
{
    _kafkaEventBus.Subscribe<InvoicePayedEvent, InvoicePayedEventHandler>(
        topicName: "Abdt.SomeDomain.SomeService.Contracts.Events.InvoicePayedEvent",
        groupName: "Abdt.SomeDomain.SomeService.Contracts.Events.InvoicePayedEvent.group");
    return Task.CompletedTask;
}
```

> Рекомендация: во входящем обработчике транслировать внешнее событие во внутреннее доменное событие (через `DomainEventDispatcher`), а не выполнять бизнес-логику напрямую.

## Связанные страницы

- [[topics/adapter]] — структура решения, composition root, пошаговый рецепт
- [[entities/abdt-eventbus]] — Abdt.Infrastructure.EventBus.Kafka
- [[entities/abdt-generators]] — source-генераторы HTTP-клиентов из OpenAPI (альтернатива docker-генератору)
- [[concepts/domain-event-interceptor]] — domain event dispatching
