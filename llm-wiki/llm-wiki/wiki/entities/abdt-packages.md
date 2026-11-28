---
type: entity
title: ABDT домены — hub
description: Hub-обзор 12 доменов корпоративных библиотек Abdt.* со ссылками на детальные разборы; Quality Gates.
tags: [abdt, nuget, packages, quality-gates, hub]
updated: 2026-08-12
sources:
  - topics/abdt.md
  - gitlab.akbars.tech/sharedprojects/ (id=295,2693,559,1111,5079,9319,556,2925,5845; доступ через skill abdt-gitlab, read-only)
  - gitlab.akbars.tech/sharedprojects/Abdt.Infrastructure.Generators (доступ через skill abdt-gitlab, read-only)
---

# ABDT домены — hub

Корпоративные библиотеки `Abdt.*` для стандартизации инфраструктуры. Исходный код — `gitlab.akbars.tech/sharedprojects/`, доступ — skill `abdt-gitlab` (read-only). Имена пакетов уточнены по реальным деревьям репозиториев. Детальные разборы — в entity-страницах ниже.

## Домены

| Домен | Пакеты (кратко) | Детально |
|-------|-----------------|----------|
| Логирование | Logging, Logging.Http, Logging.JsonTransformation, Logging.NLog, Logging.NetCore.Extensions, Logging.Ocelot, Logging.RequestDataTransformation, Logging.AspNetCore, Logging.AspNetCore.HttpExtensions | [[entities/abdt-logging]] |
| Очередь | Queue, Queue.RabbitMq, Queue.RabbitMq.DI | [[entities/abdt-queue]] |
| Кэш | Caching, Caching.Redis, Caching.Redis.AspNetCore | [[entities/abdt-caching]] |
| EventBus | EventBus.Kafka | [[entities/abdt-eventbus]] |
| Configuration (Validation) | Configuration.Validation | [[entities/abdt-configuration-validation]] |
| Мониторинг | Monitoring, Monitoring.HealthCheck, Monitoring.Prometheus (+ суб-репо: HealthCheck.Caching/EF/DI.Unity, Server.NetFx, AspNetCore) | [[entities/abdt-monitoring]] |
| OpenTelemetry | OpenTelemetry.Metrics | [[entities/abdt-opentelemetry]] |
| CodeAnalysis | CodeAnalysis.Configuration | [[entities/abdt-codeanalysis]] |
| BPM (Camunda) | LiveBpm.All, LiveBpm.Core, LiveBpm.Contracts, LiveBpm.Core.Camunda, LiveBpm.Core.EventHandling.RabbitMq, LiveBpm.Core.TaskHandling.Http, LiveBpm.Core.Registration, LiveBpm.Core.Units, LiveBpm.Core.UserTasksHandling.Camunda, LiveBpm.AsyncOperation.Storage.Camunda, LiveBpm.Database.SqlServer, LiveBpm.Database.PostgreSql, LiveBpm.Locks.Redis, LiveBpm.Deployment.Camunda, LiveBpm.MasterData, LiveBpm.MasterData.Json, LiveBpm.Api, LiveBpm.Utils, LiveBpm.LiveSpace | [[entities/abdt-livebpm]] |
| BPM (Embedded) | LightBpm.Core, LightBpm.Contracts, LightBpm.Worker, LightBpm.Engine, LightBpm.EFCore, LightBpm.EFCore.PostgreSQL, LightBpm.Api, LightBpm.Server, LightBpm.Server.Grpc, LightBpm.Client, LightBpm.Ui, LightBpm.BpmnAnalyzer, LightBpm.All | [[entities/abdt-lightbpm]] |
| RateLimiting | RateLimiting.Core, RateLimiting | [[entities/abdt-rate-limiting]] |
| Generators | HttpClientGenerator, NSwagClientGenerator | [[entities/abdt-generators]] |

> Ранее в этой странице и в `topics/abdt.md` пакеты перечислялись справочными таблицами с расхождениями (напр. `.NLog`, `.NetCore.Extensions` указывались как отдельные пакеты — на деле подпространства имён внутри AspNetCore/HttpExtensions). Имена уточнены по реальным `src/*.csproj` деревьев репозиториев; единственный источник истины — детальные entity-страницы.

## Quality Gates (обязательные)

Каждый сервис ABDT должен включать пакеты для прохождения Quality Gates (см. [[topics/abdt]]):

| Пакет | Назначение | Детально |
|-------|-----------|----------|
| `Protoobp.Trace.Bundle` | OpenTelemetry трассировка (корпоративный) | [[entities/opentelemetry-dotnet]] |
| `Abdt.Infrastructure.OpenTelemetry.Metrics` | Системные метрики | [[entities/abdt-opentelemetry]] |
| `Abdt.Infrastructure.CodeAnalysis.Configuration` | Roslyn-анализатор appsettings.json | [[entities/abdt-codeanalysis]] |

Не удалять эти пакеты — обязательны для CI/CD пайплайна.

## Связанные страницы

- [[topics/abdt]] — ABDT-специфика: Quality Gates, CI/CD, Docker, PostgreSQL, GitLab.
- [[entities/opentelemetry-dotnet]] — OpenTelemetry .NET (трассировка).
- [[entities/abdt-generators]] — Abdt.Infrastructure.Generators (source-генераторы HTTP-клиентов из OpenAPI).

См. также: детальные entity-страницы доменов выше.
