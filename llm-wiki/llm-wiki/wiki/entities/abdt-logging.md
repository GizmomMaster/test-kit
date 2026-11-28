---
type: entity
title: Логирование — Abdt.Infrastructure.Logging
description: Домен логирования ABDT — входящие/исходящие HTTP-запросы, маскирование, сегментный контекст, NLog-провайдер, NetCore-адаптер ILogger.
tags: [abdt, logging, nlog, aspnetcore, http, masking, opentelemetry]
updated: 2026-08-10
sources:
  - gitlab.akbars.tech/sharedprojects/<repo> (id=295, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.Logging.AspNetCore/Entry.cs
  - src/Abdt.Infrastructure.Logging.AspNetCore.HttpExtensions/Entry.cs
  - src/Abdt.Infrastructure.Logging.AspNetCore/Options/ApiRequestLoggingOptions.cs
  - src/Abdt.Infrastructure.Logging.Http/LoggingHandlerOptions.cs
  - changelog.md
  - src/Directory.Build.props
  - topics/abdt.md
---

# Логирование — Abdt.Infrastructure.Logging

Домен логирования ABDT: перехват и логирование входящих/исходящих HTTP-запросов с маскированием персональных данных, сегментный контекст логирования (`SegmentContext`), адаптер к `Microsoft.Extensions.Logging.ILogger` (`NetCoreLogger`) и NLog-провайдер. Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=295), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.Logging` | Ядро логирования, `ILogManager`, `ILogContextProvider`, сегментный контекст | `src/Abdt.Infrastructure.Logging/` |
| `Abdt.Infrastructure.Logging.Http` | Опции исходящих HTTP-запросов (`LoggingHandlerOptions`) | `src/Abdt.Infrastructure.Logging.Http/LoggingHandlerOptions.cs` |
| `Abdt.Infrastructure.Logging.JsonTransformation` | Маскирование/скрытие JSON-полей | `src/Abdt.Infrastructure.Logging.JsonTransformation/Options/TransformerOptions.cs` |
| `Abdt.Infrastructure.Logging.NLog` | NLog-провайдер (`NLogManager`) | `src/Abdt.Infrastructure.Logging.NLog/` |
| `Abdt.Infrastructure.Logging.NetCore.Extensions` | Адаптер к `Microsoft.Extensions.Logging` (`NetCoreLogger`, `NetCoreLoggerProvider`) | `src/Abdt.Infrastructure.Logging.NetCore.Extensions/` |
| `Abdt.Infrastructure.Logging.Ocelot` | Передача контекста логирования в Ocelot | `src/Abdt.Infrastructure.Logging.Ocelot/OcelotLoggingOptions.cs` |
| `Abdt.Infrastructure.Logging.RequestDataTransformation` | Трансформация данных запроса, builder маскирования | `src/Abdt.Infrastructure.Logging.RequestDataTransformation/` |
| `Abdt.Infrastructure.Logging.AspNetCore` | ASP.NET Core: middleware входящих запросов, `AddAbdtLogger` | `src/Abdt.Infrastructure.Logging.AspNetCore/Entry.cs` |
| `Abdt.Infrastructure.Logging.AspNetCore.HttpExtensions` | HttpClient: логирование исходящих запросов | `src/Abdt.Infrastructure.Logging.AspNetCore.HttpExtensions/Entry.cs` |

> Имена уточнены по реальному дереву репо (9 пакетов). Подпространства имён (`Abdt.Infrastructure.Logging.Ndc`, `.JsonTransformation`, `.NetCore.Extensions.Abstractions`, `.NLog`, `.RequestDataTransformation`) — это пространства **внутри** пакетов AspNetCore/HttpExtensions, **не отдельные NuGet-пакеты**. Прежняя wiki ошибочно перечисляла `.NLog`, `.NetCore.Extensions` как пакеты — исправлено.

## Публичное API / DI-регистрация

`[PublicAPI]` extension-методы из `Entry` (AspNetCore):

```
// src/Abdt.Infrastructure.Logging.AspNetCore/Entry.cs
services.AddRequestLogging(configureAction, configureContentTypesAction = null)
app.UseRequestLogging(initContext = false)
builder.AddAbdtLogger() / builder.AddAbdtLogger(Action<NetCoreLoggerOptions> configure)
```

HttpClient (`Entry` из HttpExtensions):

```
// src/Abdt.Infrastructure.Logging.AspNetCore.HttpExtensions/Entry.cs
httpClientBuilder.AddRequestLogging(Action<LoggingHandlerOptions>, Action<...> configureLogging = null)
```

- `AddRequestLogging` — регистрирует `ILogContextProvider` (Singleton), `ILogManager`→`NLogManager`, `ILogVariablesProvider`; конфигурирует `ApiRequestLoggingMiddlewareOptions`.
- **Guard**: `if (options.CategoryName.IsNullOrWhiteSpace()) throw new ArgumentException("options.CategoryName is null")` — `CategoryName` обязателен.
- `AddRequestLogging` (HttpClient) дополнительно требует `ExternalSystemName` и `Origin` (guard выбрасывает `ArgumentException` при пустых значениях).
- `AddAbdtLogger` — регистрирует `NetCoreLoggerProvider` как `ILoggerProvider` (Singleton, `TryAddEnumerable`), адаптирует ABDT-логгер к стандартному `Microsoft.Extensions.Logging.ILogger`.
- Удаляет стандартный `LoggingScopeHttpMessageHandler` (`RemoveAll<IHttpMessageHandlerBuilderFilter>()`) — он пишет URL в scope, URL может содержать ПД.

## Конфигурация

`ApiRequestLoggingOptions` (входящие запросы, `[PublicAPI]`):

- `CategoryName` — категория логирования (обязательна, guard).
- `UseDefaultMasking = true` — применять маскирование по умолчанию.
- `DefaultPrivateProperties` — список ключей для скрытия/маскирования (`StartsWith`): `cookie`, `authorization`, `token`, `secret`, `password`, `access_token`, `refresh_token`, `pan`, `cvc`, `card`, `phone`, `firstName/lastName/middleName`, `base64`, `body`, `pdf` и др.
- `MaxContentSize = 307200` (~300 KB) — лимит размера контента для логирования.
- `IgnoreBody` (`Func<HttpContext, Task<bool>>`) — подавление логирования `Response.Body`.
- `UseExtendedScopeVariables = true` — расширенные scope-переменные из HTTP-заголовков (`UserIP`, `DeviceToken`).
- `OnResponse` — callback перед ответом.

`LoggingHandlerOptions` (исходящие, `IContentLoggingOptions`):

- `PassHeaders = true`, `Origin`, `ExternalSystemName`, `CategoryName`, `LogLevel = Info`.
- `ThreatBadRequestAsError` — логировать ответы `!= 200` как ошибки.
- `MaxContentSize = 307200`, `DoNotLogContent`, `ContentTypesToLog`.
- `[Obsolete]`: `LogUnknownContentType` → `ContentTypesToLog`; `IncludeRequestHeaders` → traceHeaderOptions в `AddRequestLogging`.

## Поведение

- **Режим squash MS-скопов** (`ScopesSegmentSquashMode`): `NoSquash` (по умолчанию с 6.0.1), `SquashMSScopes`, `IgnoreMsScopes`. `NoSquash` создаёт сегмент на каждый MS-скоп; ранее `SquashMsScopes` генерировал неверный `BsnOperationStack` — поэтому откат к `NoSquash`.
- Входящий запрос → `NetCoreRequestLoggingMiddleware` инициализирует контекст, логирует запрос/ответ с маскированием.
- Исходящий запрос → `NetCoreHttpClientLoggingHandler` (DelegatingHandler) формирует контекст запроса.
- Усечение контента происходит **после** маскирования (5.1.1).
- При `MaxContentSize = 0` тело не пишется, но начинают писаться секретные заголовки — грабля (см. changelog 5.5.7).
- `ServiceVersion` берётся из `AssemblyInformationalVersionAttribute` (5.8.0).

## Метрики / наблюдаемость

Логирование не экспортирует OpenTelemetry-метрики само по себе, но формирует контекст (`BsnOperationId`, `RequestId`, `Origin`), используемый трассировкой. Бенчмарки (changelog 6.0.0, BenchmarkDotNet, .NET 8):

| Метод | Mean | Allocated |
|-------|-----:|----------:|
| `Log_IncomingRequestScope` | 209.1 μs | 342.12 KB |
| `Log_IncomingRequestScope_NoSquash` | 33.77 μs | 45.47 KB |
| `Log_IncomingRequestScope_SquashMsScopes` | 29.78 μs | 40.82 KB |
| `Log_IncomingRequestScope_IgnoreMsScopes` | 29.52 μs | 40.51 KB |
| `LogInfo_Simple` | 3.761 μs | 7.38 KB |
| `NetCore_BeginScope_Simple` | 3.659 μs | 5.72 KB |

`NoSquash`/`Squash`/`Ignore` дают ~6× ускорение и ~7.5× меньше аллокаций против базового `IncomingRequestScope`.

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 6.3.0 | 07.07.2026 | Удалены компоненты с уязвимостью, удалён `Abdt.Common` | да |
| 6.2.1 | 28.04.2026 | Откат к 6.1.0; `netstandard` в AspNetCore; TestHost на net8.0; тесты net8/net10 | нет |
| 6.2.0 | 27.01.2026 | [DEPRECATED][REVERTED] большой рефакторинг, убраны netcoreapp3.1/net5, добавлен net10 | да (откат) |
| 6.1.0 | 13.01.2026 | Поддержка net10; NLog 5.3.2 → 6.0.7; удалены EOL-фреймворки | да |
| 6.0.1 | 14.03.2025 | `NoSquash` по умолчанию (вместо `SquashMsScopes`) — фикс неверного `BsnOperationStack` | нет |
| 6.0.0 | 25.12.2024 | Рефакторинг сегментов (удалён `LocalData`, `Merge`); `ScopesSegmentSquashMode`; рудименты → `BshUser`/`BsnOperationId`/`RequestId`/`Origin` | да |
| 5.8.0 | 24.12.2024 | `ServiceVersion` из `AssemblyInformationalVersionAttribute` | нет |
| 5.7.0 | 20.05.2024 | NLog 4.7.15 → 5.3.2; C# 11 → 12; бенчмарки на .NET 8 | нет |
| 5.6.0 | 15.02.2024 | Поддержка .NET 8; переменная `Origin` | нет |
| 5.5.6 | 10.08.2023 | Extended Scope Variables: `UserIP`, `DeviceToken` | нет |
| 5.5.1 | 06.06.2023 | Фикс контекста в pipeline (интеграция с родительским .NET-контекстом) | нет |
| 5.0.15 | 15.12.2022 | Рефакторинг; новые трансформеры маскирования; переименования; `NetCoreLoggingHandlerOptions`/`TraceHeaderOptions` → `[Obsolete]` | да |
| 3.0.1 | 18.02.2019 | Поддержка `Microsoft.Extensions.Logging` (`NetCoreLogger`, middleware, handler) | да |

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[entities/opentelemetry-dotnet]], [[topics/abdt]].
- NLog-зависимость: пакет `Abdt.Infrastructure.Logging.NLog` (NLog 6.0.7 с 6.1.0).
- Адаптер к `Microsoft.Extensions.Logging` — `Abdt.Infrastructure.Logging.NetCore.Extensions`.
- Используется во всех ABDT-сервисах через `AddRequestLogging`/`AddAbdtLogger`; шаблон микросервиса включает домен по умолчанию.

## Грабли

- **Опечатка в дереве**: каталог `src/Abdt.Infrastructure.Logging.AspNetCore/MIddlewares/` (заглавное `I` в `MIddlewares`) — факт раскладки репо; на API не влияет, но при поиске путей учитывать.
- **`MaxContentSize = 0`**: тело не пишется, но пишутся секретные заголовки (changelog 5.5.7) — не задавайте `0` для отключения тела.
- **`IgnoreBody`**: действует только на `Response.Body`, не на `Request.Body` (changelog 5.5.7) — для подавления request-body нужны другие опции.
- **`NoSquash` vs `SquashMsScopes`**: `SquashMsScopes` генерировал неверный `BsnOperationStack`; с 6.0.1 по умолчанию `NoSquash`.
- **Множество `[Obsolete]` API**: `UseRequestLoggingNetCore` → `UseRequestLogging`; `AddNetCoreLogger` → `AddAbdtLogger`; `ConfigureRequestLoggingNetCore`/`ConfigureRequestLogging` → `AddRequestLogging`; `UseLogging` (Don't use). Используйте актуальные имена.
- **Удаление стандартного HTTP-логирования**: `AddRequestLogging` (HttpClient) удаляет `IHttpMessageHandlerBuilderFilter`, чтобы URL с ПД не попадал в scope.

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
