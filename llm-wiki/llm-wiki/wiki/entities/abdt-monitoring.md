---
type: entity
title: Abdt.Infrastructure.Monitoring — HealthCheck, health checks (хелсчеки) /health*
description: Health checks (хелсчеки) ABDT — пакет Monitoring («Monitoring» — историческое имя, содержимое — health checks): автогенерация по IConfiguration, эндпоинты /health /health/full /health/zabbix, readiness/liveness, Prometheus-метрики, проверки БД/Redis/Rabbit/Kafka/S3/HTTP.
tags: [abdt, monitoring, healthcheck, health-checks, healthcheck-endpoint, liveness, readiness, zabbix, prometheus, aspnetcore, kafka, redis, s3, хелсчек, хелсчеки]
updated: 2026-11-24
sources:
  - https://kb.akbars.ru/spaces/BACKEND/pages/379149417 (Abdt.Infrastructure.Monitoring, v30)
  - gitlab.akbars.tech/sharedprojects/<repo> (id=556, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.Monitoring.HealthCheck/Entry.cs
  - src/Abdt.Infrastructure.Monitoring.HealthCheck/HealthCheckConfiguration.cs:16-63
  - src/Abdt.Infrastructure.Monitoring.HealthCheck/Models/AddHealthChecksOptions.cs
  - src/Abdt.Infrastructure.Monitoring.HealthCheck/Models/HealthCheckOptions.cs
  - README.md
  - changelog.md
  - topics/abdt.md
---

# Abdt.Infrastructure.Monitoring — HealthCheck, health checks (хелсчеки) /health*

> Имя пакета («Monitoring») не отражает содержание: ядро библиотеки — health checks (хелсчеки) и их автоматическое подключение; Prometheus-метрики — дополнительный пакет.

Домен мониторинга ABDT: автоматическая генерация health checks по `IConfiguration` (БД, Redis, RabbitMQ, Kafka, S3, HTTP, IdentityProvider), стандартные эндпоинты `/health/*`, поддержка Prometheus-метрик и SOAP-endpoints. Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=556) + суб-репозитории (557/560/561/5620), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/, id=556)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.Monitoring` | Ядро, helpers, enums, `HealthResourceType` | `src/Abdt.Infrastructure.Monitoring/` |
| `Abdt.Infrastructure.Monitoring.HealthCheck` | Auto-health-checks, `Entry`, генератор, опции | `src/Abdt.Infrastructure.Monitoring.HealthCheck/Entry.cs` |
| `Abdt.Infrastructure.Monitoring.Prometheus` | Prometheus-метрики | `src/Abdt.Infrastructure.Monitoring.Prometheus/` |

### Суб-репозитории (дополнительные пакеты)

По плану проверены суб-репо Monitoring; содержат пакеты, не входящие в 556:

| Repo id | Пакет | Назначение |
|---------|-------|-----------|
| 557 | `Abdt.Infrastructure.Monitoring.HealthCheck.Caching` | Health check кэша |
| 557 | `Abdt.Infrastructure.Monitoring.HealthCheck.EF` | Health check EF Core |
| 557 | `Abdt.Infrastructure.Monitoring.HealthCheck.DI.Unity` | DI через Unity (legacy) |
| 560 | `Abdt.Infrastructure.Monitoring.Server.NetFx` | Сервер мониторинга .NET Framework (legacy) |
| 561 | `Abdt.Infrastructure.Monitoring.AspNetCore` | ASP.NET Core интеграция мониторинга |
| 5620 | `Abdt.Infrastructure.Monitoring.Metrics` | (репо содержит только README; пакет не опубликован/перенесён) |

> TestHost-проекты в 556 (`testHost/...Cache/Queue/Storage.AwsS3/Storage.PostgreSql/Controllers/Web`) — демонстрационные, не пакеты.

## Публичное API / DI-регистрация

`[PublicAPI]` extension-методы из `Entry` (HealthCheck):

```
// src/Abdt.Infrastructure.Monitoring.HealthCheck/Entry.cs
services.AddAutoHealthChecks(IConfiguration, Action<AddHealthChecksOptions> optionsAction)
services.AddAutoHealthChecks(IConfiguration, params string[] exceptKeys)
IHealthChecksBuilder.AutoHealthChecks(IConfiguration, ...)
app.UseAutoHealthChecks(string serviceName = null)
```

- `AddAutoHealthChecks` — автогенерация health checks по `IConfiguration`; регистрирует `HealthCheckSingletonDisposer` (Singleton), `IgnoreCertValidationHttpHandler` (Transient); `HealthCheckGenerator.AddHealthChecks(builder, configuration, options)`.
- `UseAutoHealthChecks` — middleware-эндпоинты:
  - при `GlobalPrefix`: `/{prefix}/health`, `/{prefix}/health/full`, `/{prefix}/health/zabbix`
  - иначе: `/health`, `/health/full`, `/health/zabbix`
  - правила: `HealthCheckConfiguration.DefaultRules`/`FullRules`/`ZabbixFullRules` (с `serviceName`).
- `UseAutoHealthChecks` возвращает `IApplicationBuilder` (с 4.0.4).
- Порядок middleware: `app.UseAutoHealthChecks()` ставится **до** `app.UseLogging()` — вызовы `/health*` не логируются (Confluence v30).

## Конфигурация

`AddHealthChecksOptions` (record, `[PublicAPI]`):

- `ServiceName`, `GlobalPrefix`, `Logger`, `DebugLogLevel = Debug`, `InfoLogLevel = Information`.
- `ExceptKeys = ["App"]` — игнорируемые ключи IConfiguration.
- `ExceptStartTags` (`Kestrel`, `Logging`, `UseSwagger`, `GlobalPrefix`, `RateLimiting`), `ExceptContainsTags` (`RateLimiting`, `HttpStatusCode`, `Header`, `Cors`, ...).
- Теги авто-определения ресурса по имени ключа: `HttpResourcesKeyTags` (`Url`, `Uri`, `Http`, `Address`, `Endpoint`), `RedisKeyTags` (`Redis`, `Cache`), `RabbitKeyTags` (`Rabbit`, `Queue`, `EventBus`), `KafkaKeyTags` (`Kafka`, `EventBus`), `S3KeyTags` (`S3`, `Minio`, `FileStorage`, `Blob`, `Storage`), `DatabaseKeySuffixes` (`DbConnectionString`, `ConnectionString`, ...).
- SQL-специфика: `PostgreSqlKeyTags`, `SqlServerSqlKeyTags`, `OracleSqlKeyTags` + value-tags (напр. `User ID=`/`Host=`/`Database=` для PG, `Data Source=`/`Initial Catalog=` для SqlServer, `Address_List=`/`Port=1521` для Oracle).
- `IdentityProvider*`: `Authority`/`Identity`/`IDS4`, prefixes, `/.well-known/openid-configuration`, `MaxContentSize = 64`.
- `OnResourceRegistration` — `Action<string, HealthResourceInfo>` для кастомизации.

`HealthCheckOptions` (record, `IHealthCheckOptions`):

- `ResourceType` (`HealthResourceType`), `Key`, `Value`, `ConnectionString`, `S3Connection`.
- HTTP: `HttpHealthEndpoint = "/health"`, `ValidHttpCodes` (OK/Accepted/NoContent/3xx/BadRequest/Unauthorized/Forbidden/NotFound — 404 добавлен в 4.6.4), `IgnoreCertValidation`, `MaxContentSize = 255`, `Timeout = 10s`.
- Kafka: `KafkaBrokerHealthTopic = "healthchecks-topic"`, `KafkaRegistryHealthSubject`, `KafkaRegistryHealthSchema`.

## Поведение

- `HealthCheckGenerator` сканирует `IConfiguration`, по тегам определяет тип ресурса (HTTP/Redis/Rabbit/Kafka/S3/БД/IdentityProvider) и регистрирует соответствующие health checks.
- Проверки компонентов выполняются **параллельно** (2.0.1).
- HTTP-check: запрос к `HttpHealthEndpoint`, валидация по `ValidHttpCodes`, опционально `IgnoreCertValidation`.
- S3: `ForcePathStyle = true` в `AmazonS3Config` (4.8.0) — иначе бакет подставляется как субдомен и DNS инфры не резолвит.
- Kafka: broker + registry health checks (4.2.0), topic `healthchecks-topic`.
- Удалены проверки Memory и ThreadPool (4.9.0).

### HTTP-семантика /health эндпоинтов (для тестов и проверок живости)

Из `HealthCheckConfiguration.cs` (DefaultRules/FullRules/ZabbixFullRules) — что реально вернет каждый эндпоинт:

| Эндпоинт | Правила | Predicate | HTTP-коды | Тело |
|----------|---------|-----------|-----------|------|
| `/health` | DefaultRules | `_ => false` — проверки не выполняются и не репортятся | Healthy→200, Degraded→**200**, Unhealthy→**500** | plain text `Healthy` — стандартный writer ASP.NET Core, **не JSON** |
| `/health/full` | FullRules | `_ => true` — все проверки | любой статус → **200** (Unhealthy переопределён на 200) | JSON через кастомный `ResponseWriter` (+ BUILD_VERSION, BUILD_DATE, TEAMCITY_PROJECT_NAME, ASPNETCORE_ENVIRONMENT из env) |
| `/health/zabbix` | ZabbixFullRules | `_ => true` | любой статус → **200** | Zabbix-формат (`{#COMPONENTNAME}`, `{#DATAFIELD}`, …) |

Грабли для тестов:

- Деградация по `/health` **не видна**: Degraded → 200; состояние компонент — только через `/health/full`.
- Назначение по Confluence v30: `/health` — readiness/liveness probes (только факт старта web-сервиса, проверок внутри нет); `/health/full` — **вызов из других сервисов (через их хелсчеки) запрещён** — зацикливание и лавина хелсчеков; только вручную или системой мониторинга.
- `/health` не включает отчёт по отдельным проверкам (`Predicate = _ => false`) — факт регистрации check'а там не проверить.
- `/health` пишет plain text статуса, не JSON — в тестах парсить как строку.
- Исходники monorepo: **теги версий не публикуются** (тега 5.0.1 нет; master ≈ новейший релиз) — для точной версии сверяться с nuget-пакетом (XML-doc) или пробным проектом.

## Кастомизация и вклад (Confluence v30)

- Исключить ресурс: `OnResourceRegistration` → `info.HealthCheckOptions.ResourceType = HealthResourceType.Skipped` (по точному ключу или `key.StartsWith(...)`).
- Отключить проверку сертификата точечно: `info.HealthCheckOptions.IgnoreCertValidation = true` для конкретного ключа.
- Переопределить путь проверки HTTP-ресурса: `info.HealthCheckOptions.HttpHealthEndpoint` (напр. `"?wsdl"` для SOAP).
- Свой хелсчек: класс с `IHealthCheck.CheckHealthAsync` + `.AddCheck<T>("name")` после `AddAutoHealthChecks` (пример — `OrleansSiloHealthCheck`).
- Вклад в либу: MR в `Abdt.Infrastructure.Monitoring` (ветка по умолчанию `master`) + UP версии в `Directory.Build.props` + запись в `changelog.md` + обновить ServiceTemplate, чтобы новые сервисы ссылались на новую версию.

## Метрики / наблюдаемость

- Поддержка Prometheus-метрик (пакет `Monitoring.Prometheus`, с 4.5.0).
- Health checks экспонируются через `/health/*` эндпоинты; Zabbix-формат (`/health/zabbix`).
- Бенчмарков нет.

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 5.0.2 | 13.07.2026 | Удалён `Abdt.Common`; удалён CodeJam | нет |
| 5.0.1 | 24.02.2026 | Поддержка SOAP endpoints | нет |
| 5.0.0 | 21.01.2026 | .NET 10; Confluent.Kafka/SchemaRegistry → 2.10.1 | да |
| 4.9.0 | 27.05.2025 | Удаление проверок Memory и ThreadPool | да |
| 4.8.2 | 15.05.2025 | Проверка Oracle | нет |
| 4.8.1 | 08.04.2025 | Confluent.Kafka/SchemaRegistry → 1.8.2 (совместимо с EventBus.Kafka) | нет |
| 4.8.0 | 22.11.2024 | `ForcePathStyle = true` для S3; обновление библиотек | нет |
| 4.7.0 | 12.03.2024 | .NET 8 | да |
| 4.6.4 | 28.02.2024 | `System.Data.SqlClient` (CVE-2024-0056); `HttpStatusCode.NotFound` в валидные коды | нет |
| 4.6.0 | 24.01.2023 | .NET 7 | да |
| 4.5.10 | 13.01.2022 | `UnhealthyChecks` | нет |
| 4.5.0 | 13.01.2022 | `GlobalPrefix`; Prometheus-метрики | нет |
| 4.4.0 | 16.12.2021 | .NET 6 | да |
| 4.3.1 | 12.10.2021 | HTTP client factory; фикс redis-check | нет |
| 4.2.0 | 12.10.2021 | Kafka broker & registry health checks | нет |
| 4.0.4 | 12.10.2021 | `UseAutoHealthChecks` возвращает `IApplicationBuilder` | нет |
| 4.0.3 | 12.10.2019 | Полный рефакторинг и реимплементация | да |
| 2.0.1 | 06.07.2019 | Параллельные проверки компонентов | нет |

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[entities/abdt-opentelemetry]], [[entities/abdt-eventbus]], [[entities/abdt-caching]], [[topics/abdt]].
- Kafka health check совместим с `Abdt.Infrastructure.EventBus.Kafka` (Confluent 1.8.2 в 4.8.1, 2.10.1 в 5.0.0 — см. [[entities/abdt-eventbus]]).
- S3/Redis/Rabbit health checks интегрируются с одноимёнными доменами ([[entities/abdt-caching]], [[entities/abdt-queue]]).
- Monitoring (health/prometheus) ≠ OpenTelemetry (metrics/trace) — разные домены; cross-link [[entities/abdt-opentelemetry]].

## Грабли

- **`ExceptKeys` по умолчанию `["App"]`**: вся секция `App` исключается из авто-health-checks; при необходимости переопределить.
- **S3 `ForcePathStyle`**: без него (до 4.8.0) бакет подставляется как субдомен → DNS не резолвит; актуальные версии включают автоматически.
- **404 в валидных кодах** (4.6.4): некоторые сервисы возвращают 404 на `/health` и считаются живыми — учитывать при интерпретации.
- **Удалены Memory/ThreadPool checks** (4.9.0): если сервис полагался на них — больше не проверяются.
- **Суб-репо 5620 (Metrics)**: содержит только README, пакет не опубликован — не использовать как зависимость; метрики — через [[entities/abdt-opentelemetry]].
- **Unity DI (557)**: `HealthCheck.DI.Unity` — legacy; в современных сервисах на Microsoft DI не нужен.

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
