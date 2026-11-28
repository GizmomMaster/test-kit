---
type: topic
title: API Gateway (шлюз)
description: Создание API-шлюза в ABDT — YARP (reverse proxy), авторизация, transformation downstream, composition root, документация по стандартам ABDT. Шлюз не генерируется из шаблона — пишется вручную как минималистичный Web-проект.
tags: [gateway, yarp, reverse-proxy, authorization, transformation, composition-root, openapi]
updated: 2026-08-12
sources:
  - https://microsoft.github.io/reverse-proxy/articles/direct-forwarding.html
  - https://microsoft.github.io/reverse-proxy/doc/getting-started.html
  - topics/abdt.md
  - concepts/entry-pattern.md
  - concepts/openapi.md
---

# 13 — API Gateway (шлюз)

> Шлюз (reverse proxy) в ABDT — единая точка входа: авторизация, маршрутизация и трансформация запросов к downstream-сервисам. В отличие от обычного/адаптер-сервиса, **шлюз не генерируется из шаблона ABDT ServiceTemplate** (флаг `gateway` отсутствует) — это минималистичный Web-проект, написанный вручную.

## Назначение

Шлюз:
- терминирует авторизацию и проксирует запросы к downstream-сервисам;
- не содержит доменной логики, БД и слоёв (Core/Feature/Infrastructure) — один Web-проект;
- трансформирует запросы/ответы при проксировании (пути, заголовки, тела);
- при необходимости агрегирует документацию downstream.

## Структура решения

Один проект (многослойность не нужна — оправдано природой шлюза):

```
Abdt.<Domain>.ApiGateway/
  Abdt.<Domain>.ApiGateway.Web/        ← единственный проект (Sdk.Web)
    Program.cs                          ← composition root (RunWebApplication)
    Startup.cs                          ← ConfigureServices + Configure
    Configuration/
      Authorization/Entry.cs            ← регистрация авторизации (Entry-паттерн)
      Gateway/
        <Transformers>.cs               ← YARP transforms (request/response)
      Swagger/                          ← агрегация документации downstream
    appsettings.json                    ← маршруты / конфигурация
```

## Reverse proxy — YARP

Основная технология — [`Yarp.ReverseProxy`](https://microsoft.github.io/reverse-proxy/). Шлюз может использовать **любой режим проксирования YARP**:

- **Direct Forwarding** (`AddHttpForwarder` + `MapForwarder`) — маршрутизация прямо в коде/middleware. **Желательный вариант, когда проксирование простое** (конечный набор маршрутов, минимум трансформаций).
- **Full Reverse Proxy** (`AddReverseProxy().LoadFromConfig(...)`) — конфигурация через `ReverseProxy`-секцию (routes, clusters, transforms). Подходит для сложной маршрутизации, кластеров, балансировки.

```csharp
// Direct Forwarding (простое проксирование)
services.AddHttpForwarder();

endpoints.MapForwarder(routeKey, destination, b =>
{
    b.AddRequestTransform(...);   // transformation запроса
    b.AddResponseTransform(...);  // transformation ответа
}).RequireAuthorization(...);

// Full Reverse Proxy (сложная маршрутизация)
services.AddReverseProxy()
    .LoadFromConfig(Configuration.GetSection("ReverseProxy"));
app.MapReverseProxy();
```

Маршруты могут быть как конфигурационными (секция appsettings), так и в коде.

## Авторизация

Авторизация — любой сервер авторизации, поддерживающий ASP.NET Core (OIDC/JWT Bearer). Регистрируется через Entry-паттерн (см. [[concepts/entry-pattern]]):

```csharp
// Configuration/Authorization/Entry.cs
public static IServiceCollection AddAuthorization(this IServiceCollection services, IConfiguration configuration)
{
    services.AddAuthentication(...)
        .AddJwtBearer(...);          // или AddOpenIdConnect
    services.AddAuthorizationBuilder()
        .AddPolicy(GatewayPolicy, policy => policy.RequireAuthenticatedUser());
    return services;
}
```

- Каждый форвард защищён через `RequireAuthorization(GatewayPolicy)`.
- Настройки валидации токена (issuer, audience, lifetime, signing key) — согласно серверу авторизации.

> Безопасность: не отключайте валидацию подписи/сертификата в production. Настройте JWKS/сертификаты сервера авторизации корректно.

## Transformation downstream

YARP [transforms](https://microsoft.github.io/reverse-proxy/doc/transforms.html) позволяют трансформировать **любые части** проксируемого запроса/ответа — шлюз не обязан только пробрасывать заголовки:

- **Пути** — `AddPathRouteValues`, `AddPathPrefix`, `AddPathRemovePrefix` (замена/перезапись path при проксировании).
- **Заголовки** — `AddRequestHeader`, `AddResponseHeader`, копирование claims/identity в заголовки для downstream.
- **Тела запросов/ответов** — `AddRequestTransform`/`AddResponseTransform` с чтением и перезаписью body.
- **Query** — `AddQuery`, модификация строки запроса.

```csharp
endpoints.MapForwarder(routeKey, destination, b =>
{
    b.AddRequestTransform(async ctx =>
    {
        // произвольная трансформация запроса: пути, заголовков, тела
        ctx.ProxyRequest.Headers.Add("X-Correlation-Id", ctx.HttpContext.TraceIdentifier);
        return new ValueTask();
    });
    b.AddResponseTransform(ctx =>
    {
        // произвольная трансформация ответа
        return new ValueTask();
    });
});
```

> Пример из проекта — копирование JWT-claims в downstream-заголовки. Это лишь один из вариантов transformation; набор и вид трансформаций определяются требованиями шлюза.

## Документация (по стандартам ABDT)

Документация шлюза — по стандартам ABDT (см. [[concepts/openapi]], [[entities/asp-versioning]]):

- Генерация OpenAPI — **`Microsoft.AspNetCore.OpenApi`** (не Swashbuckle/SwaggerGen).
- UI — `Swashbuckle.AspNetCore.SwaggerUI`.
- Версионирование — `Asp.Versioning.Http`, документ по версиям — `WithDocumentPerVersion()`.

```csharp
services.AddOpenApi();
app.MapOpenApi().WithDocumentPerVersion().CacheOutput("OpenApi");
```

> Специфика шлюза: собственных endpoints обычно нет. Если шлюз экспонирует только proxy-маршруты — генерация собственного OpenApi не нужна. Агрегация downstream-документации под единой точкой — отдельная задача (парсинг downstream-спецификаций через `Microsoft.OpenApi`); решается при необходимости и не является обязательной частью шлюза.

## Composition root

`Program.RunWebApplication` строит `WebApplication` через `Startup` (см. [[concepts/entry-pattern]]): конфигурация → логирование → `Startup.ConfigureServices` → `Startup.Configure`.

`Startup.ConfigureServices`:
- `AddOpenTelemetrySystemMetrics` — метрики (см. [[entities/abdt-opentelemetry]])
- `AddAutoHealthChecks(...).ForwardToMetrics(...)` — health checks (см. [[entities/abdt-monitoring]])
- `AddRequestLogging(...)` — логирование запросов (см. [[entities/abdt-logging]])
- YARP (`AddHttpForwarder` или `AddReverseProxy`)
- Авторизация (Entry)
- CORS, лимиты (`FormOptions`, Kestrel)

`Startup.Configure` — middleware-конвейер: CORS → health checks → OpenTelemetry endpoints → request logging → path base → forwarded headers → authentication → routing → authorization → проксирование (`MapForwarder`/`MapReverseProxy`).

## Конфигурация

`appsettings.json`, секция `App` (или `ReverseProxy` для full-режима):
- параметры авторизации (сервер, authority)
- лимиты (`MaxRequestBodySize`, `MultipartBodyLengthLimit`)
- маршруты / clusters / transforms

Дополнительно: `OpenTelemetry`, `Logging`, `Cors`, `GlobalPrefix`, `Kestrel`.

> Best practice: валидировать конфигурацию через `WithAbdtValidation` (см. [[entities/abdt-configuration-validation]]) — ранний fail при ошибках (отсутствующий authority/маршруты).

## ABDT-инфраструктура и Quality Gates

Шлюз использует стандартные ABDT-пакеты (см. [[topics/abdt]]):
- Логирование — `Abdt.Infrastructure.Logging.*` (NLog, request logging)
- Метрики — `Abdt.Infrastructure.OpenTelemetry.Metrics` + `Protoobp.Trace.Bundle` (Quality Gates)
- Health — `Abdt.Infrastructure.Monitoring.HealthCheck`
- Анализ — `Abdt.Infrastructure.CodeAnalysis.Configuration` (Quality Gates)

Обязательные пакеты Quality Gates на месте. CPM через `Directory.Packages.props` (см. [[concepts/central-package-management]]). .NET 10 / C# 14, `TreatWarningsAsErrors`.

## Пошаговый рецепт создания шлюза

1. **Создать пустой Web-проект** (не из шаблона): `Abdt.<Domain>.ApiGateway.Web` (Sdk.Web). Многослойность не нужна.
2. **Добавить пакеты**: `Yarp.ReverseProxy`, ABDT-инфраструктура (logging/otel/health/codeanalysis), Quality Gates, авторизация, `Microsoft.AspNetCore.OpenApi` + `Swashbuckle.AspNetCore.SwaggerUI` (для документации).
3. **Composition root**: `Program.RunWebApplication` + `Startup` (см. [[concepts/entry-pattern]]).
4. **Reverse proxy**: YARP — Direct Forwarding (простое проксирование) или full `AddReverseProxy` (сложная маршрутизация).
5. **Авторизация**: Entry-метод, policy, `RequireAuthorization` на форвардах.
6. **Transformation**: YARP transforms (пути, заголовки, тела) по требованиям.
7. **Документация**: `AddOpenApi`/`MapOpenApi` + SwaggerUI, при необходимости агрегация downstream.
8. **Конфигурация**: `appsettings.json`, при необходимости `WithAbdtValidation`.
9. **Тесты**: см. [[topics/testing]].

## Отличия от обычного/адаптер-сервиса

| Аспект | Шлюз | Сервис / Адаптер ([[topics/adapter]]) |
|--------|------|--------------------------------------|
| Источник | вручную (нет флага шаблона) | ABDT ServiceTemplate (`--adapter`) |
| Слои | один Web-проект | 6-8 проектов (Core/Feature/Infrastructure/...) |
| БД | нет | PostgreSQL (EF Core/Dapper) |
| Логика | проксирование + авторизация + transformation | доменная/интеграционная |
| Endpoints | `MapForwarder`/`MapReverseProxy` (proxy) | EndpointBase + Scrutor + API Versioning |

## Связанные страницы

- [[topics/architecture]] — Vertical Slice, направление зависимостей, Entry-паттерн
- [[topics/adapter]] — адаптер-сервисы (контраст: шлюз vs адаптер)
- [[topics/abdt]] — ABDT-пакеты, Quality Gates
- [[topics/endpoints]] — EndpointBase, OpenApi, API Versioning
- [[concepts/entry-pattern]] — Entry-классы для DI-регистрации
- [[concepts/openapi]] — Microsoft.AspNetCore.OpenApi
- [[entities/asp-versioning]] — API Versioning
- [[entities/abdt-logging]] — логирование
- [[entities/abdt-opentelemetry]] — метрики
- [[entities/abdt-monitoring]] — health checks
- [[entities/abdt-configuration-validation]] — валидация конфигурации
- [[concepts/central-package-management]] — CPM
