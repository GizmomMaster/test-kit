---
type: entity
title: WebApplicationFactory
description: Тестирование ASP.NET Core in-memory. Удаление IHostedService, специальный environment.
tags: [webapplicationfactory, testing, integration-tests, aspnet-core]
updated: 2026-07-17
sources:
  - topics/testing.md
---

# WebApplicationFactory

`WebApplicationFactory<T>` — тестирование ASP.NET Core in-memory. Пакет: `Microsoft.AspNetCore.Mvc.Testing`.

## Паттерн ApplicationFactory

```csharp
public class ApplicationFactory : WebApplicationFactory<Program>, IAsyncLifetime
{
    private readonly InfrastructureForTest _infrastructure = new();

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.ConfigureServices(services => services.RemoveAll<IHostedService>());
        builder.UseEnvironment("IntegrationTests");
    }

    public async ValueTask InitializeAsync() => await _infrastructure.InitializeAsync();
}
```

## Ключевые правила

- Все `IHostedService` удаляются в тестовой фабрике
- Используется специальный environment (`IntegrationTests`)
- Инфраструктура (БД, очереди) создаётся через Testcontainers

## BaseApiTest паттерн

```csharp
public class BaseApiTest : IAsyncDisposable
{
    protected readonly HttpClient ApiClient;
    protected readonly IServiceScope Scope;

    public BaseApiTest(ApplicationFactory factory)
    {
        ApiClient = factory.CreateClient();
        Scope = factory.Services.CreateScope();
    }
}
```

См. также: [[entities/testcontainers]], [[topics/testing.md]]
