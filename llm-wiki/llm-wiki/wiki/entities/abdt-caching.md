---
type: entity
title: Кэш — Abdt.Infrastructure.Caching
description: Домен кэширования ABDT — Redis (StackExchange.Redis), пул мультиплексоров с масштабированием, AspNetCore-интеграция, логирование операций кэша.
tags: [abdt, caching, redis, stackexchange-redis, aspnetcore, scaling]
updated: 2026-08-10
sources:
  - gitlab.akbars.tech/sharedprojects/<repo> (id=559, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.Caching.Redis.AspNetCore/ServiceCollectionExtensions.cs
  - src/Abdt.Infrastructure.Caching.Redis/CacheOptions.cs
  - src/Abdt.Infrastructure.Caching.Redis/Scaling/MultiplexerScalingOptions.cs
  - changelog.md
  - src/Directory.Packages.props
  - topics/abdt.md
---

# Кэш — Abdt.Infrastructure.Caching

Домен кэширования ABDT: абстракция `ICache` над Redis (StackExchange.Redis), пул connection-multiplexer'ов с масштабированием (RoundRobin), online-reconfiguration, логирование операций кэша. Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=559), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.Caching` | Абстракция `ICache` | `src/Abdt.Infrastructure.Caching/` |
| `Abdt.Infrastructure.Caching.Redis` | Реализация на Redis, опции, scaling, logging | `src/Abdt.Infrastructure.Caching.Redis/CacheOptions.cs` |
| `Abdt.Infrastructure.Caching.Redis.AspNetCore` | ASP.NET Core DI-регистрация | `src/Abdt.Infrastructure.Caching.Redis.AspNetCore/ServiceCollectionExtensions.cs` |

## Публичное API / DI-регистрация

`[PublicAPI]` extension-методы из `ServiceCollectionExtensions` (Redis.AspNetCore):

```
// src/Abdt.Infrastructure.Caching.Redis.AspNetCore/ServiceCollectionExtensions.cs
services.AddRedisCache(IConfiguration configSource, ...onReconnecting/onReconnected/logOn*)
services.AddRedisCache(IConfiguration, Action<IConfiguration, CacheOptions> configureCacheOptions, ...)
services.AddRedisCache(CacheOptions cacheOptions, ...)
services.AddRedisCachingCore(IConfiguration, ...) // только core-компоненты без ICache
```

- `AddRedisCache` — регистрирует `ICache` как **Scoped** (фабрика создаёт `RedisCache` с опциями, `IMultiplexerRepository`, callback'ами reconnect/логирования).
- `AddRedisCachingCore` — регистрирует `IMultiplexerFactory`→`StackExchangeRedisMultiplexerFactory` (Singleton), `IMultiplexerPoolFactory`→`MultiplexerPoolFactory`, `IMultiplexerRepository`→`MultiplexerRepository` (Singleton с `OnChange`-reconfigure).
- `AddRedisCache(IConfiguration, Action<...>)` — `PostConfigure` + `ChangeToken.OnChange` для hot-reload опций из конфигурации.
- Колбэки: `onReconnecting`, `onReconnected`, `logOnEntered` (`LogEnterOptions`), `logOnExited` (`LogExitOptions`), `logOnError`.

## Конфигурация

`CacheOptions`:

- `ConnectionString` — connection-string Redis.
- `Prefix` — префикс ключей.
- `CacheOptions.Create(connectionString, prefix)` — factory; `MapFrom(CacheOptions)` — копирование.

`MultiplexerScalingOptions`:

- `MultiplexersCount` — количество мультиплексоров в пуле.
- `SelectMode` — режим выбора (`MultiplexerSelectMode.RoundRobin`).
- `UseMultiplexersOnlineReconfiguration = false` (default; **breaking** в 6.4.0) — online-reconfiguration мультиплексоров.
- `UsePreventThreadTheft`, `UseThreadPoolSocketManager` — фичи StackExchange.Redis.
- `MultiplexerScalingOptions.NoScaling` — синглтон-мультиплексор (1, RoundRobin).

## Поведение

- `ICache` — Scoped; использует `IMultiplexerRepository` для получения пула мультиплексоров.
- `MultiplexerRepository` подписан на `IOptionsMonitor<MultiplexerScalingOptions>.OnChange` → `Reconfigure(options)` — динамическая переконфигурация пула.
- Пул `RoundRobinMultiplexerPoolV2` — round-robin выбор мультиплексора по `MultiplexerSelectMode.RoundRobin`.
- Поддержка reconnect: `onReconnecting`/`onReconnected` прокидываются в `IConnectionMultiplexer`.
- Логирование операций кэша через `LogEnterOptions`/`LogExitOptions` (вход/выход/ошибка).

## Метрики / наблюдаемость

Домен не экспортирует OpenTelemetry-метрики; наблюдаемость — через логирование операций (`LogEnterOptions`/`LogExitOptions`) и reconnect-callback'и. Бенчмарков в changelog нет.

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 7.0.0 | 16.01.2025 | .NET 10; удалены старые фреймворки и Unity IoC; central package management; обновление зависимостей (StackExchange.Redis → 2.10.1) | да |
| 6.5.2 | 16.11.2024 | Code style, file-scoped | нет |
| 6.5.1 | 04.11.2024 | `ImplicitUsings enable`; code style | нет |
| 6.5.0 | 12.03.2024 | .NET 8; StackExchange.Redis 2.6.90 → 2.7.33 | нет |
| 6.4.0 | 19.07.2023 | `RoundRobinMultiplexerPool` (v2); `UseMultiplexersOnlineReconfiguration` (default false) | да (флаг) |
| 6.3.0 | 24.01.2023 | .NET 7; обновление StackExchange.Redis | нет |
| 6.2.1 | 15.04.2022 | Удаление значения из категории | нет |
| 6.2.0 | 17.12.2021 | .NET 6 | нет |
| 6.0.1 | 17.11.2021 | Фикс авторизации при заглавных символах в пароле | нет |
| 6.0.0 | 12.11.2021 | Перенос в новый репозиторий | нет |
| 2.0.1.* | 23.05.2019 | `RedisCache` регистрируется как реализация `ICache` | нет |

> Версии StackExchange.Redis: 2.7.33 (6.5.0) → 2.10.1 (7.0.0, см. `src/Directory.Packages.props`).

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[entities/abdt-logging]], [[topics/abdt]].
- Зависимости (из `Directory.Packages.props`): `Abdt.Common` 2.0.0.41, `Abdt.Infrastructure.Configuration` 1.3.0.22, `Microsoft.Extensions.*` 10.0.2, `StackExchange.Redis` 2.10.1, `Newtonsoft.Json` 13.0.4.
- Использует central package management (CPM, см. [[concepts/central-package-management]]).

## Грабли

- **`UseMultiplexersOnlineReconfiguration = false` по умолчанию (6.4.0, breaking-флаг)**: для online-reconfiguration мультиплексоров нужно явно включить.
- **Авторизация с заглавными в пароле**: до 6.0.1 — ошибка; актуальные версии исправлены.
- **`ICache` — Scoped**: не разрешать из root provider в Singleton-контексте без создания scope.
- **Hot-reload**: вариант `AddRedisCache` с `Action<IConfiguration, CacheOptions>` использует `ChangeToken.OnChange` — конфигурация перечитывается при изменении источника.

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
