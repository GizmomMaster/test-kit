---
type: entity
title: LiveBPM — зависимости, CI/CD, тестирование, версии
description: Детализация Abdt.LiveBpm для сопровождения SDK — зависимости (Directory.Packages.props), CI/CD GitLab, тестирование, история версий из changelog.
tags: [abdt, livebpm, dependencies, ci-cd, testing, versions, changelog]
updated: 2026-11-04
sources:
  - gitlab.akbars.tech/livebpm/Abdt.LiveBpm (id=909, branch=dev, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.LiveBpm.All/Abdt.LiveBpm.All.csproj
  - src/Directory.Build.props
  - src/Directory.Packages.props
  - .gitlab-ci.yml
  - changelog.md
---

# LiveBPM — зависимости, CI/CD, тестирование, версии

> Детализация [[entities/abdt-livebpm]] для сценария обновления/сопровождения SDK: состав монорепо,
> версии пакетов, CI-пайплайн, тестовые сюиты, история версий. Подключение сервиса — на родительской
> странице.

## Пакеты (монорепо src/)

| Пакет | Назначение |
|-------|-----------|
| `Abdt.LiveBpm.Contracts` | Публичные контракты: абстракции (`IDocument`, `IProcessInfo`), модели (`VariableValue`, `DocumentInfo`), enums (`DatabaseType`, `ErrorLevel`, `ProcessStatus`, `VariableValueType`) |
| `Abdt.LiveBpm.Core` | Ядро: абстракции хендлеров, контексты, settings, `Application`, `MainRegistry`, dummy-хендлеры, domain events |
| `Abdt.LiveBpm.Core.Internal` | Внутренние контракты и сервисы SDK (не для клиентского кода) |
| `Abdt.LiveBpm.Core.Camunda` | Camunda HTTP REST-клиент (`ICamundaMediatorProvider`), маппинги |
| `Abdt.LiveBpm.Core.EventHandling.RabbitMq` | Event handling через RabbitMQ: hosted services для consumer-ов |
| `Abdt.LiveBpm.Core.TaskHandling.Http` | Task handling через HTTP (Camunda External Task API long-polling) |
| `Abdt.LiveBpm.Core.Registration` | Регистрация и discovery хендлеров: реестры (`TaskHandlersRegistry`, `EventHandlersRegistry` и др.) |
| `Abdt.LiveBpm.Core.Units` | Unit-абстракции, pipeline (HandlerExecutor, декораторы) |
| `Abdt.LiveBpm.Core.UserTasksHandling.Camunda` | User task lifecycle через Camunda RabbitMQ |
| `Abdt.LiveBpm.AsyncOperation.Storage.Camunda` | Storage для асинхронных операций (via Camunda variables) |
| `Abdt.LiveBpm.Database.SqlServer` | ActionLog storage на SQL Server (EF Core + миграции) |
| `Abdt.LiveBpm.Database.PostgreSql` | ActionLog storage на PostgreSQL (FluentMigrator + Dapper) |
| `Abdt.LiveBpm.Locks.Redis` | Распределённые блокировки через Redis |
| `Abdt.LiveBpm.Deployment.Camunda` | Деплой BPMN-схем (`*.bpmn`) в Camunda |
| `Abdt.LiveBpm.MasterData` / `.Json` | MasterData абстракции + JSON-реализация (`JsonReferenceBooksDataSet`) |
| `Abdt.LiveBpm.Api` | LiveBpm API: MVC-фильтры (`LiveBpmClientExceptionFilter`), контроллеры, REST endpoints |
| `Abdt.LiveBpm.Utils` | Утилиты: `Guard`, `Http`, `Exceptions` |
| `Abdt.LiveBpm.All` | **Мета-пакет**: агрегирует все зависимости, `AddLiveBpm` / `UseLiveBpm` |
| `Abdt.LiveBpm.LiveSpace` | LiveSpace integration (user tasks handlers) |

## Зависимости (Directory.Packages.props)

| Категория | Пакеты |
|-----------|--------|
| **ABDT Infrastructure** | Logging 6.2.1, Queue 7.3.0, Caching.Redis 7.0.0, Monitoring.HealthCheck 4.7.0 |
| **База данных** | Npgsql 10.0.2, Microsoft.Data.SqlClient 7.0.1, EF Core 10.0, FluentMigrator 8.0.1, Dapper 2.1.79 |
| **HTTP** | Polly 8.6.6, Microsoft.Extensions.Http 10.0 |
| **Serialization** | Newtonsoft.Json 13.0.4, System.Text.Json 10.0 |
| **Other** | CodeJam 4.1.0, JetBrains.Annotations, Abdt.Ok.Integration.Contracts 2.0.0, Abdt.LiveSpace.Arm.Tasks.Client 3.7.2 |
| **Target** | `net10.0;netstandard2.1` |
| **LangVersion** | `14.0` (C# 14) |
| **CPM** | `ManagePackageVersionsCentrally=true` |

## CI/CD

```yaml
include:
  - project: 'cicd/gitlabci-templates'
    ref: master
    file:
      - build/build-nuget.yml
      - test/dotnet-unittest.yml
variables:
  dotNET_VERSION: '10.0'
  PUSH_COMMON_NUGET_ENABLED: true
```

## Тестирование

| Тип | Кто | Что | Где |
|-----|-----|-----|-----|
| Unit | Разработчик | Компоненты (классы) SDK | Локально + CI/CD |
| API SDK | Разработчик + QA | Обратная совместимость контрактов | Локально + CI/CD |
| Интеграционное | Разработчик + QA | Связка SDK с ядром оркестратора | DEV-ветка + CI/CD |
| Нагрузочное | QA | Производительность, блокировки | — |

Интеграционные тесты: Testcontainers (с 6.10.0). Результаты: Allure.

## Версии (из changelog.md)

| Версия | Суть |
|--------|------|
| 8.1.0 | .NET 10 support |
| 8.0.4 | Queue 6.0.0 upgrade, RabbitMQ config fix |
| 8.0.3 | netstandard2.1, CPM |
| 8.0.0 | .NET 8 support |
| 6.11.0 | `CorrelateMessage` в `CamundaMediatorProvider` |
| 6.10.0 | Удаление static state из `MainRegistry`, Testcontainers |
| 6.9.0 | UserTasks handlers через `Abdt.LiveBpm.LiveSpace` |
| 6.6.1 | Удалены AutoMapper и MediatR зависимости |
| 6.6.0 | .NET 6 support |
| 5.0.0 | Camunda 7.13 + PostgreSQL support |
| 4.1.0 | `MaxHandlerTimeout` (default 5 мин) |
| 4.0.1 | Переход на `Microsoft.Extensions.Logging` + `Abdt.Infrastructure.Logging`, `TaskWorkersHealthCheck` |
| 3.4.3 | Typed variables (`VariableValue`), breaking changes контрактов |
| 3.0.2 | `AddLiveBpm` / `UseLiveBpm`, async External Task, Redis/SQL опциональны |

## Связанные страницы

- [[entities/abdt-livebpm]] — обзор, DI-регистрация, конфигурация
- [[entities/abdt-livebpm-handlers]] — хендлеры
- [[entities/abdt-livebpm-events]] — события и старт процессов
- [[entities/gitlabci-templates]] — CI-шаблоны
