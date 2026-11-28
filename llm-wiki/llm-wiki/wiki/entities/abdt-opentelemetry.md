---
type: entity
title: OpenTelemetry — Abdt.Infrastructure.OpenTelemetry.Metrics
description: Системные метрики на базе OpenTelemetry — AspNetCore/Http/Runtime/Process instrumentation, Prometheus-экспортер, Quality Gates.
tags: [abdt, opentelemetry, metrics, prometheus, quality-gates, observability]
updated: 2026-08-10
sources:
  - gitlab.akbars.tech/sharedprojects/<repo> (id=2925, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.OpenTelemetry.Metrics/Options/OpenTelemetryMetricsOptions.cs
  - src/Abdt.Infrastructure.OpenTelemetry.Metrics/Options/OpenTelemetryEndpointOptions.cs
  - src/Abdt.Infrastructure.OpenTelemetry.Metrics/Options/SystemMetricsOptions.cs
  - readme.md
  - changelog.md
  - src/Directory.Build.props
  - topics/abdt.md
---

# OpenTelemetry — Abdt.Infrastructure.OpenTelemetry.Metrics

Системные метрики на базе OpenTelemetry: композиция пакетов OpenTelemetry (AspNetCore/Http/Runtime/Process instrumentation) с обёрткой для удобного использования и Prometheus-экспортером. **Обязательный пакет для ABDT Quality Gates.** Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=2925), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.OpenTelemetry.Metrics` | Системные метрики OpenTelemetry + Prometheus-экспортер, опции | `src/Abdt.Infrastructure.OpenTelemetry.Metrics/Options/` |

> Монорепо содержит единственный пакет. `samples/Abdt.Infrastructure.OpenTelemetry.Samples` — пример, не пакет.

## Публичное API / DI-регистрация

Из readme (extension-методы):

```
// регистрация системных метрик + OpenTelemetry
services.AddOpenTelemetrySystemMetrics(Action<SystemMetricsOptions> o)

// проброс health checks в метрики
services.AddHealthChecks().ForwardToMetrics(otelOptions.MeterName)

// эндпоинты сбора метрик
app.UseOpenTelemetryEndpoints(Action<OpenTelemetryEndpointOptions> o)
```

- `AddOpenTelemetrySystemMetrics` — регистрирует instrumentation (AspNetCore, Http, Runtime, Process) + OpenTelemetry + опционально Prometheus-экспортер.
- `ForwardToMetrics(meterName)` — проброс результатов health checks в метрики.
- `UseOpenTelemetryEndpoints` — эндпоинт `/metrics` (по умолчанию); `UsePrometheus`, `MetricsEndpointPath`.

## Конфигурация

`OpenTelemetryMetricsOptions` (секция `OpenTelemetry` в appsettings):

- `MeterName = "*"` — имя измерителей метрик для экспорта (любое имя, затем используется для пользовательского `Meter`).
- `EnableOpenTelemetry = false` — признак использования OpenTelemetry.
- `SystemMetricsTypes = All` — флаги активных системных метрик (`Process`, `Runtime`, `HttpClient`, `AspNetCore`).
- `EnablePrometheus = false` — Prometheus-экспортер и эндпоинт.

`OpenTelemetryEndpointOptions`: `UsePrometheus = false`, `MetricsEndpointPath` (default `/metrics`).

`SystemMetricsOptions`: `SystemMetricsTypes`.

Пример appsettings (из readme):
```json
"OpenTelemetry": {
  "MeterName": "Abdt.Infrustructure.OpenTelemetry.Samples",
  "EnableOpenTelemetry": true,
  "SystemMetricsTypes": "Process,Runtime,HttpClient,AspNetCore",
  "EnablePrometheus": true
}
```

## Поведение

- Композиция пакетов: `OpenTelemetry`, `OpenTelemetry.Exporter.Prometheus.AspNetCore`, `OpenTelemetry.Extensions.Hosting`, `OpenTelemetry.Instrumentation.{AspNetCore,Http,Runtime,Process}`.
- Метрики по умолчанию **отключены** — для активации конфигурировать options с включёнными флагами.
- Эндпоинт `/metrics` (Prometheus scrape) доступен после `UseOpenTelemetryEndpoints`.
- Legacy: `OpenTelemetry Extensions` (трассировка, Jaeger, RedisCache/EventQueue/EF Core instrumentation) — уже не используется в актуальной версии; упоминается в readme как legacy.

## Метрики / наблюдаемость

- Системные метрики: AspNetCore (входящие HTTP), Http (исходящие HTTP), Runtime (.NET), Process.
- Регистрация метрик общих библиотек `Abdt.Infrastructure.*` (1.0.2) — напр. Queue экспортирует `rabbitmq_*_counter_total` (см. [[entities/abdt-queue]]).
- Экспорт через Prometheus на `/metrics`.
- Ограничения (readme): `Microsoft.Extensions.Logging` ≥ 10.0.7, `Microsoft.Extensions.Configuration` ≥ 10.0.7.

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 1.1.0 | 12.2026 | Обновление версии; тестирование вывода метрик с `Abdt.Infrastructure.Queue` | нет |
| 1.0.2 | 24.03.2026 | Регистрация метрик общих библиотек `Abdt.Infrastructure.*` | нет |
| 1.0.1 | 27.04.2026 | Обновление OpenTelemetry (CVE GHSA-g94r-2vxg-569j); обновление Swashbuckle; возвращена поддержка net8.0 | нет |
| 1.0.0 | 26.01.2026 | Убраны .NET 6/.NET 8 (временно); добавлен .NET 10 | да |
| 0.4.13 | 08.04.2025 | Рефакторинг naming к практикам ASP.NET Core middleware | нет |
| 0.4.0 | 08.02.2024 | Инструментарий OpenTelemetry.Metrics (AspNetCore, Http, Runtime, Process) | нет |

> TargetFrameworks: `net8.0;net10.0` (1.0.1+). `VersionPrefix = 1.1.0`.

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[entities/abdt-queue]], [[entities/abdt-monitoring]], [[entities/opentelemetry-dotnet]], [[topics/abdt]].
- **Quality Gates**: `Abdt.Infrastructure.OpenTelemetry.Metrics` — обязательный пакет ABDT (см. [[topics/abdt]]); не удалять.
- **Версионная связь с Queue**: Queue v7.3.0+ требует `Abdt.Infrastructure.OpenTelemetry.Metrics` 1.1.0+ (см. [[entities/abdt-queue]]) — именно 1.1.0 тестировалась с Queue.
- Monitoring ≠ OpenTelemetry: Monitoring (556) = health/prometheus-эндпоинты; OpenTelemetry (2925) = системные метрики (см. [[entities/abdt-monitoring]]).
- Связан с общим [[entities/opentelemetry-dotnet]] (трассировка через `Protoobp.Trace.Bundle`).

## Грабли

- **Метрики отключены по умолчанию**: без явного `EnableOpenTelemetry`/`EnablePrometheus` = true метрики не активны.
- **`MeterName = "*"`**: экспортирует все meter'ы; для пользовательских метрик задавайте конкретное имя и используйте его в `Meter`.
- **`SystemMetricsTypes.All` (default)**: все 4 instrumentation активны; для уменьшения overhead отключить ненужные.
- **Legacy OpenTelemetry Extensions** (трассировка/Jaeger): в актуальной версии не используется; для трассировки — `Protoobp.Trace.Bundle` (Quality Gates).
- **.NET 8 support**: убран в 1.0.0, возвращён в 1.0.1 — на 1.0.0 сервисы на net8 не соберутся.

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
