---
type: entity
title: RateLimiting — Abdt.Infrastructure.RateLimiting
description: Двухуровневый rate-limiting для ASP.NET Core — general-лимиты (DDoS-защита) + бизнес-лимиты, счётчики в Redis через Lua-скрипты (sliding-window two-bucket), stateless partitioned rate-limiter без memory leak.
tags: [abdt, rate-limiting, redis, aspnetcore, ddos, sliding-window, lua, middleware, kubernetes, stackexchange-redis]
updated: 2026-11-04
sources:
  - gitlab.akbars.tech/sharedprojects/Abdt.Infrastructure.RateLimiting (id=302, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.RateLimiting/Entry.cs
  - src/Abdt.Infrastructure.RateLimiting/RateLimitingSettingsCore.cs
  - src/Abdt.Infrastructure.RateLimiting/Core/RateLimitingMiddleware.cs
  - src/Abdt.Infrastructure.RateLimiting/Core/GeneralRateLimitingMiddleware.cs
  - src/Abdt.Infrastructure.RateLimiting/Core/RedisGeneralRateLimiter.cs
  - src/Directory.Build.props
  - src/Directory.Packages.props
  - Changelog.md
  - Readme.md
  - CLAUDE.md
  - .gitlab-ci.yml
  - topics/abdt.md
  - entities/abdt-packages.md
  - entities/abdt-caching.md
---

# RateLimiting — Abdt.Infrastructure.RateLimiting

Двухуровневый rate-limiting для ASP.NET Core: **general-лимиты** (DDoS-защита) + **бизнес-лимиты** (per-endpoint). Счётчики обоих уровней — в **Redis** через `IRateLimitingRedisConnection` (разделяемые между K8s-подами). Атомарность — через Lua-скрипты (один round-trip), алгоритм sliding-window (two-bucket); форматы ключей Redis и полная конфигурация — [[entities/abdt-rate-limiting-config]]. Версия: **6.0.0**. TFM: `net8.0;net10.0`.

Репозиторий: `gitlab.akbars.tech/sharedprojects/Abdt.Infrastructure.RateLimiting` (id=302, branch=`master`), доступ — skill `abdt-gitlab` (read-only).

## Пакеты

| Пакет | Назначение |
|-------|-----------|
| `Abdt.Infrastructure.RateLimiting.Core` | Доменная логика, контракты, хранилище счётчиков через `IRateLimitingRedisConnection` (прямой `StackExchange.Redis`) |
| `Abdt.Infrastructure.RateLimiting` | Интеграция в ASP.NET Core: middleware бизнес-лимитов, general-лимиты, binders ключей |

> **Namespace-несоответствие (важно).** Проект/пакет `Abdt.Infrastructure.RateLimiting` (AspNetCore-интеграция) использует корневой namespace `Abdt.Infrastructure.RateLimiting.AspNetCore` — историческое имя после переименования 5.2.3 -> 6.0.0. Сборка `Abdt.Infrastructure.RateLimiting.Core` -> namespace `Abdt.Infrastructure.RateLimiting.*`. При `using` ориентируйтесь на namespace, а не на имя проекта.

## Зависимости

Только `Microsoft.*`, `System.*` и `StackExchange.Redis` (3.0.11). Внешние библиотеки (AspNetCoreRateLimit, Polly, ServiceStack.Text, CodeJam, JetBrains.Annotations, Abdt.Infrastructure.*) удалены в 6.0.0. Используется встроенный `System.Threading.RateLimiting`.

Central Package Management: `src/Directory.Packages.props`.

## Архитектура

### Двухуровневая фильтрация

**1-й уровень — General-лимиты (DDoS-защита).** `GeneralRateLimitingMiddleware` + stateless `RedisGeneralRateLimiter` (наследник `System.Threading.RateLimiting.RateLimiter`). Partitioning по IP или ClientId. Stateless-лимитер создаётся на каждый запрос — **нет in-process кэширования партиций** (в отличие от `PartitionedRateLimiter.Create`), что исключает memory leak под DDoS с большим числом уникальных IP. Применяется только **первое активное правило** из `GeneralRules`.

- Режим `All` (по умолчанию) — ко всем запросам.
- Режим `OptIn` — только к эндпоинтам с `[EnableGeneralRateLimit]` (MVC) или `WithMetadata<EnableGeneralRateLimitAttribute>()` (Minimal API).

**2-й уровень — Business-лимиты.** Единый `RateLimitingMiddleware` читает endpoint metadata (работает для MVC-атрибутов и Minimal API через `WithMetadata`). Конфигурация через `[RateLimit]` на controller/action. Счётчики в Redis. Контракт атрибута, enum-ы интервалов и ключи — [[entities/abdt-rate-limiting-config]].

### Поток business-лимита

```
RateLimitingMiddleware
  -> endpoint metadata (DisableRateLimitAttribute, GetOrderedMetadata<RateLimitAttribute>)
  -> IpExtractor (IP/whitelist)
  -> для каждого IRateLimit:
       IRequestCompositeBinder.ExtractCompositeKey
       IRateLimiter.Limit(...)
         -> IRateLimiterManager.Limit(...)
              -> IRateLimiterStore (RedisStore)
  -> при превышении: 429 + FormatClientErrorMessage
```

### Счётчики

Sliding-window (two-bucket): текущее и предыдущее окно, взвешенное приближение `currentCount + prevCount * (1 - (now % interval) / interval)`, TTL = `interval * 2`. Атомарность `INCRBY` в Lua-скрипте исключает race (в отличие от неатомарного read-modify-write через `IDistributedCache`). Скрипт, форматы ключей и санитизация компонентов — [[entities/abdt-rate-limiting-config]]. **Fail-open**: при ошибке Redis или некорректном интервале — запрос пропускается.

### Redis-подключение

`IRateLimitingRedisConnection` — изолированное подключение для счётчиков rate-limiting. Библиотека регистрирует `RateLimitingRedisConnection` по `RateLimitingSettings.RedisConnection` (lazy `ConnectionMultiplexer.ConnectAsync`). Приложение может переопределить регистрацию в DI (несколько подключений к разным инстансам Redis).

`RateLimitingRedisConnection` подписывается на события `ConnectionFailed`/`ConnectionRestored` StackExchange.Redis: при кратковременном пропадании сети SE.Redis автоматически переподключается, потеря (Warning) и восстановление (Information) логируются через `ILogger<RateLimitingRedisConnection>`.

## Подключение

```csharp
// Program.cs
builder.Services.AddRateLimiting(o => builder.Configuration.GetSection("App:RateLimiting").Bind(o));
// или: builder.Services.AddRateLimiting(builder.Configuration.GetSection("App:RateLimiting"));

app.UseRouting();
app.UseRateLimiting();   // GeneralRateLimitingMiddleware + RateLimitingMiddleware; после UseRouting
app.MapControllers();
```

`UseRateLimiting` регистрирует оба middleware: `GeneralRateLimitingMiddleware` (general) + `RateLimitingMiddleware` (business).

### Регистрация сервисов (Entry.cs)

| Сервис | Реализация | Lifetime |
|--------|-----------|----------|
| `IRateLimiterManager` | `RateLimiterManager` | Singleton |
| `IRateLimiter` | `RateLimiter` | Singleton |
| `IRateLimiterStore` | `RedisStore` | Singleton |
| `IRequestCompositeBinder` | `RequestCompositeBinder` | Singleton |
| `IRateLimitingRedisConnection` | `RateLimitingRedisConnection` (lazy `ConnectAsync`) | Singleton |
| `IOptions<RateLimitingSettings>` | резолвится из `IOptions<RateLimitingSettingsCore>` | Singleton |

**Guard**: `UseRateLimiting` проверяет `ClientAppUniqueName` и `RedisConnection` — `Guard.NotEmpty`.

## Тесты

| Проект | Описание | Docker |
|--------|----------|--------|
| `UnitTests` (net10.0) | xUnit + Moq. Binders, `RequestCompositeBinder`, `RateLimiterManager`, `RateLimiter`, `RateLimitAttribute`, `IpExtractor`, утилиты. ~136 тестов. | Нет |
| `IntegrationTests` (net10.0) | End-to-end через `TestServer` + Testcontainers Redis (`artifactory.akbars.tech/docker/redis:7.4-alpine`). ByIp/ByKeySession/ByKeyIpUserAgent, модельные ключи (form/route/query/json/xml), `DisableRateLimit`, whitelist, Minimal API, OptIn. ~37 тестов. | Да |
| `Test.Web` | ASP.NET Core приложение-песочница с контроллерами-примерами и Minimal API. | — |

Изоляция integration-тестов: уникальный суффикс `Guid` к `ClientAppUniqueName` на экземпляр (изолированное пространство ключей `rl:*`). `RedisConnectionReconnectionTests` — проверка авто-переподключения при stop/start контейнера.

```bash
# Все тесты (IntegrationTests требуют Docker)
dotnet test Abdt.Infrastructure.RateLimiting.sln

# Только unit-тесты (без Docker)
dotnet test tests/Abdt.Infrastructure.RateLimiting.UnitTests/Abdt.Infrastructure.RateLimiting.UnitTests.csproj
```

## CI/CD

`.gitlab-ci.yml` подключает корпоративные шаблоны:
```yaml
include:
  - project: 'cicd/gitlabci-templates'
    ref: master
    file:
      - build/build-nuget.yaml
      - tests/dotnet-unittest.yaml
      - checks/appsec.yaml
variables:
  dotNET_VERSION: '10.0'
  PUSH_COMMON_NUGET_ENABLED: true
```

`GeneratePackageOnBuild=true` — `.nupkg` генерируется при сборке. Версия в `<Version>` csproj + `Changelog.md`.

## Стандарты сборки

`src/Directory.Build.props`:
- `TreatWarningsAsErrors=true` + `EnableNETAnalyzers` + `EnforceCodeStyleInBuild` — любой warning ломает сборку.
- `ImplicitUsings=enable`.
- `Version=6.0.0`.

## Грабли

- **`ClientAppUniqueName` и `RedisConnection` обязательны** — `Guard.NotEmpty` при отсутствии.
- **`LimitInterval.None`** — даёт `TimeSpan.Zero` -> деление на ноль. Отсекается валидацией `RateLimitAttribute` + defensive guard в `RedisStore`/`RedisGeneralRateLimiter`.
- **`LimitType.None`** — существует в enum, но валидацией явно не отсекается — не передавайте его.
- **Fail-open** — при ошибке Redis запрос пропускается (не блокируется).
- **Два хэша** — SHA256 для приватных ключей модели, MD5 для User-Agent-сегмента.
- **Namespace-несоответствие** — AspNetCore-слои в namespace `Abdt.Infrastructure.RateLimiting.AspNetCore.*`, не `Abdt.Infrastructure.RateLimiting.*`.
- **Первое active-правило** — `GeneralRules` применяет только первое правило с `Limit > 0`; множественные правила не поддерживаются.
- **Stateless general-лимитер** — создаётся на каждый запрос (нет memory leak, но нет in-process кэша партиций).

## История версий (ключевые)

| Версия | Изменения |
|--------|----------|
| **6.0.0** | Breaking: переименование пакетов, удаление внешних зависимостей, Redis через Lua (вместо `IDistributedCache`), unified middleware (MVC + Minimal API), stateless general-лимиты, `System.Threading.RateLimiting`. |
| 5.2.3 | StackExchange.Redis 2.6.122 (security), Microsoft.Extensions.Caching.Memory 6.0.2. |
| 5.2.2 | `RateLimitingV3Filter`, новая логика IP, `PrivateIpList`, `UnknownIp` (0.0.0.0). |
| 5.2.0 | `IRateLimiter` — `incrementValue`. |
| 5.0.0 | Breaking: учёт времени блокировки для ByKeyIp, ByKeyIpUserAgent, ByKeySession. |
| 4.3.0 | Microsoft.Extensions.Logging, фикс конкурентного `ConnectionMultiplexer`. |

## Связанные страницы

- [[entities/abdt-rate-limiting-config]] — атрибут `[RateLimit]`, интервалы, типы ключей, полная конфигурация, ключи Redis, извлечение IP
- [[entities/abdt-packages]] — ABDT домены (hub)
- [[topics/abdt]] — ABDT-специфика: Quality Gates, CI/CD, PostgreSQL, GitLab
- [[entities/abdt-caching]] — Abdt.Infrastructure.Caching.Redis (Redis-инфраструктура)
- [[concepts/endpoint-base]] — EndpointBase (endpoint discovery)
