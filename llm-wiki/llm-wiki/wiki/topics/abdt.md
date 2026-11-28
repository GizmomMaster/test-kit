---
type: topic
title: ABDT-специфика
description: Пакеты, Quality Gates, CI/CD, Docker, PostgreSQL, GitLab
tags: [abdt, quality-gates, ci-cd, docker, postgresql, gitlab, nuget]
updated: 2026-10-29
sources:
  - https://kb.akbars.ru/spaces/CKRENI/pages/118948782/
  - https://kb.akbars.ru/spaces/CKRENI/pages/413123355/
  - https://gitlab.akbars.tech/cicd/gitlabci-templates
---

# 11 — ABDT-специфика

> Этот раздел содержит правила, специфичные для экосистемы Ak Bars Digital Technologies (ABDT).

## Обязательные пакеты (Quality Gates)

Каждый сервис ABDT должен включать следующие NuGet-пакеты для прохождения Quality Gates:

| Пакет | Назначение |
|-------|-----------|
| `Protoobp.Trace.Bundle` | OpenTelemetry трассировка (корпоративный) |
| `Protoobp.Trace` | OpenTelemetry трассировка (библиотека) |
| `Abdt.Infrastructure.OpenTelemetry.Metrics` | Метрики через OpenTelemetry |
| `Abdt.Infrastructure.CodeAnalysis.Configuration` | Статический анализ кода (аналитические правила) |

Не удаляй эти пакеты — они обязательны для CI/CD пайплайна.

> **Версии пакетов в wiki не фиксируй.** Используй последние актуальные версии; эталонный источник версий — `src/Directory.Packages.props` шаблона ServiceTemplate (переменные `AbdtLoggingPackageVersion`, `AbdtProtoPackageVersion`, `MicrosoftPackageVersion` и плавающие версии там, где допустимо). Конкретные версии быстро устаревают — при создании/обновлении сервиса бери актуальные из шаблона, а не из этой страницы.

## ABDT NuGet-пакеты

Корпоративные библиотеки `Abdt.*` используются для стандартизации инфраструктуры. Справочник пакетов вынесен в hub-страницу доменов: [[entities/abdt-packages]] (имена уточнены по реальным деревьям репозиториев). Детальные разборы по доменам:

- Логирование — [[entities/abdt-logging]]
- Очередь (RabbitMQ) — [[entities/abdt-queue]]
- Кэш (Redis) — [[entities/abdt-caching]]
- EventBus (Kafka) — [[entities/abdt-eventbus]]
- Configuration (Validation) — [[entities/abdt-configuration-validation]]
- Мониторинг (HealthCheck, Prometheus) — [[entities/abdt-monitoring]]
- OpenTelemetry (метрики) — [[entities/abdt-opentelemetry]]
- CodeAnalysis (Roslyn-анализатор) — [[entities/abdt-codeanalysis]]

> Configuration (Vault) удалён — пакет устарел и не используется.

Типичные точки регистрации (детали и опции — в entity-страницах):
```csharp
services.AddAbdtLogging(builder.Configuration);          // logging
services.AddRedisCache(configuration, ...);              // caching
services.AddRabbitMqEventQueue(connectionString, opts);  // queue
services.AddKafkaEventBus<TOptions>(opts);               // eventbus
builder.Configuration.WithAbdtValidation(opts);           // validation
services.AddAutoHealthChecks(Configuration);              // monitoring
services.AddOpenTelemetrySystemMetrics(opts);             // opentelemetry
```

- BPM (Camunda) — [[entities/abdt-livebpm]]
- BPM (Embedded, Durable Task) — [[entities/abdt-lightbpm]]
- Generators (OpenAPI → HTTP-клиент) — [[entities/abdt-generators]]

## База данных

ABDT использует **PostgreSQL** как единственную реляционную БД.

> Создание адаптеров и интеграционных сервисов (REST/SOAP-клиенты, Kafka integration events, composition root) — в [[topics/adapter]].
> Создание API-шлюза (YARP, авторизация, transformation downstream) — в [[topics/gateway]].

### Драйверы

| Пакет | Назначение |
|-------|-----------|
| `Npgsql` | ADO.NET драйвер PostgreSQL |
| `Npgsql.EntityFrameworkCore.PostgreSQL` | EF Core провайдер PostgreSQL |
| `Npgsql.EntityFrameworkCore.PostgreSQL.NodaTime` | NodaTime интеграция |

NodaTime интеграция включается через:
```csharp
options.UseNpgsql(dataSource, ob => ob.UseNodaTime());
```

## File Storage (S3)

ABDT использует AWS S3 (или MinIO) для хранилища файлов:

| Пакет | Назначение |
|-------|-----------|
| `AWSSDK.S3` | AWS S3 SDK |
| `AWSSDK.Extensions.NETCORE.Setup` | .NET Core интеграция |

## CI/CD (GitLab)

> Архитектура самих шаблонов (слои Components/Templates/Project, агрегаторы подключения, helm-шаблон OCOD/RCOD, правила переменных) — [[entities/gitlabci-templates]].

CI/CD пайплайн использует корпоративные GitLab-шаблоны:

```yaml
include:
  - project: 'cicd/gitlabci-templates'
    ref: master
    file:
      - gitlabci/deploy_k8s.yaml
```

### Пайплайн сервиса (deploy_k8s.yaml)

Агрегатор подключает тесты, проверки и деплой. Основные стадии: `dotnet_unittest` → `quality_gate` → `appsec_prepare`/`appsec_gate`/`appsec_tests` (SAST) → `build` (kaniko) → `sign_verify` → `deploy` (GitOps) → `after_deploy`.

- По умолчанию: юнит-тесты (`UNITTESTS_ENABLED: 'true'`, coverlet + junitxml), quality gate, SAST (`SECURITY_CHECK_ENABLED: 'true'`), megalinter, code review. Интеграционные тесты и автотесты — включаются флагами `INTEGRATION_TESTS_ENABLED` / `AUTOTESTS_ENABLED` (testcontainers: postgres/rabbitmq/redis из `common-docker-local/testcontainers/*`, внешние docker-образы — через `${IMG_HUB_URL}/docker-hub`).
- Сборка — kaniko; образ сервиса: `harbor.akbars.tech/<tenant>-docker-local/<tenant>/<сервис>/<среда>/<имя>:<короткий SHA>`; после сборки образ подписывается (стадия `sign_verify`).
- Builder/runtime по умолчанию — доверенные образы (`trustedimages/dotnet/sdk`, `trustedimages/dotnet/aspnet`, тег `<dotNET_VERSION>-alpine-abdt`); `LIBC_RUNTIME` выводится автоматически: alpine → `linux-musl-x64`, иначе `linux-x64`. При `USE_UNIVERSAL_DOCKERFILE: 'true'` (дефолт платформы; ProtoOBP уже встроен) джоба `download_dockerfile` скачивает `dockerfiles/<UNIVERSAL_DOCKERFILE>` (дефолт `dotnet-universal`) из мастера шаблона и **перезаписывает им Dockerfile чекаута** — проектный Dockerfile в таком конвейере не участвует. Переменная `UNIVERSAL_DOCKERFILE_NAME` — мёртвая (легаси шаблона 2.x; мастер читает `UNIVERSAL_DOCKERFILE`). Проектный Dockerfile — только при острой необходимости (рантам-зависимость вне шаблонного образа; решение владельца): тогда удалите `USE_UNIVERSAL_DOCKERFILE` (отсутствие = дефолт `'false'` → джоба `when: never` → kaniko берёт `./Dockerfile` из чекаута); откат — вернуть строку. Имя универсального файла сверяйте с мастером шаблона, не по памяти. Ловушки перехода и локальная предпроверка сборки — скилл `local-container-smoke` (agent-pack).
- Деплой — GitOps-компоненты с rollback-джобами по стендам dev / dev-base / stage / prod; DMZ и card-dmz — флагами `DEPLOY_RELEASE_TO_DMZ`, `DEPLOY_RELEASE_TO_CARD_DMZ`, `DEPLOY_TO_BASE`; для prod — проверка релизного окна (`RELEASE_CHECK_ENABLED`).
- Секреты джоб — из Vault (`vault.akbars.tech`) через общий `.vault`-шаблон; NuGet-фид в пайплайне — Nexus (`nexus.akbars.tech`, `repository/nuget-group`).
- Секреты локальной разработки — не в `appsettings.json`, а в `appsettings.Development.json` (каноничный паттерн ServiceTemplate): анализатор `Abdt.Infrastructure.CodeAnalysis.Configuration` ([[entities/abdt-codeanalysis]]) проверяет пустоту секретных ключей только в `appsettings.json`.
- Диагностика CI через GitLab API (curl + jq): при ошибке запроса (403 на закрытые variables, 404 при неверном ref/теге) GitLab возвращает JSON-объект `{"message": "..."}` вместо ожидаемого массива — `jq '.[] | \(.field)'` падает на нём с криптикой `Cannot index string with string` (это не несовместимость jq — свежая версия; парсится error-envelope). Защита: первый вызов эндпоинта — сырой ответ через `head -c 300` или `jq -e 'type=="array"'` перед `.[]`-фильтром; 404 на ref — проверьте написание тега/ветки (список tags).


- Полная таблица переменных — автогенерируемый README репозитория шаблонов (ссылка в `sources[]`).

## Docker

### Dockerfile

Двухэтапный билд:

1. `builder` — restore + publish
2. `base` — runtime image

### Корпоративная инфраструктура

- **NuGet-источники** — корпоративный Nexus (`nexus.akbars.tech`). CI-фид — `nuget-group` (группа: enterprise `common-nuget-local` + публичный `nuget.org-proxy`), требует платформенных NEXUS-кредов из Vault — персональный 403 на него не ошибка Dockerfile; локальная реплика — пара фидов `common-nuget-local` (креды из `NuGet.Config`, секция `packageSourceCredentials`) + `nuget.org-proxy` (анонимный). Упоминания Artifactory в именах переменных шаблонов CI/CD — наследие
- **Docker registry (базовые образы)** — Harbor, только доверенные (`trustedimages`, см. «Доверенные образы» ниже)
- **NuGet.org** — удаляется из билда (`dotnet nuget remove source nuget.org`)

### Доверенные образы (Harbor)

Сборка и запуск сервисов — только на доверенных образах микросервисной платформы. Признак доверенного образа — `trustedimages` в имени: `harbor.akbars.tech/common-docker-local/trustedimages/...`, суффикс тега `-abdt`. Базовые образы .NET-сервиса:

```
harbor.akbars.tech/common-docker-local/trustedimages/dotnet/aspnet:10.0-alpine-abdt
harbor.akbars.tech/common-docker-local/trustedimages/dotnet/sdk:10.0-alpine-abdt
```

- Runtime — `dotnet/aspnet`, сборка — `dotnet/sdk`; полный каталог (.NET 10/8, Alpine, Debian, Ubuntu, Nginx, Node, Java, Python) — в источнике (Confluence 118948782, ссылки в `sources[]`).
- Предпочитай Alpine-варианты: уязвимости в них закрываются раньше и в большем объёме. Multistage-сборка — один дистрибутив во всех стадиях: Alpine использует musl, а не glibc.
- Рантайм-зависимости, которых нет в доверенном образе (например, git в `dotnet/aspnet:*-alpine-abdt`), доставляются сборкой образа в CI; целевая база — Alpine (пакетный менеджер apk, musl): `apt-get` в рантайм-слое не работает. Проверяй, какой Dockerfile реально собирает CI: при `USE_UNIVERSAL_DOCKERFILE: true` — шаблонный Dockerfile платформы, а не Dockerfile репозитория сервиса.
- Внутренние сертификаты уже добавлены в `/etc/ssl/certs/ca-certificates.crt`; если не хватает — проверь пакет `ca-certificates` и `/usr/local/share/ca-certificates`.
- Конвейер образов: Dockerfile-ы — в GitLab-репозитории доверенных образов (единый источник правды, GitFlow); сборка и скан — корпоративный CI (шаблон `build/trusted-images.yaml` в cicd/gitlabci-templates: kaniko → Trivy → подпись → ретаг в `common-docker-local/<tenant>/<имя>`), CRITICAL-уязвимость останавливает публикацию; аудит — DefectDojo.
- Базовые образы вне доверенного каталога не используй; путь доверенных образов через Artifactory устарел.

### Артефакты

| Переменная | Назначение |
|------------|-----------|
| `SERVICE_NAME` | Имя сервиса |
| `SERVICE_POSTFIX` | Суффикс (по умолчанию `Web`) |
| `LIBC_RUNTIME` | Runtime identifier (linux-x64 и т.д.) |
| `BUILD_VERSION` | Версия сборки |
| `BUILD_DATE` | Дата сборки |

### ProtoOBP

Корпоративный трейсинг ProtoOBP требует директорию для логов:
```dockerfile
RUN mkdir -p /var/log/protoobp/dotnet && chmod a+rwx /var/log/protoobp/dotnet
```

## API Versioning

ABDT-сервисы используют `Asp.Versioning.*` для версионирования API:

| Пакет | Назначение |
|-------|-----------|
| `Asp.Versioning.Http` | HTTP API versioning |
| `Asp.Versioning.Mvc.ApiExplorer` | API Explorer интеграция |
| `Asp.Versioning.OpenApi` | OpenApi версионирование |

Версионирование по заголовку или пути:
```csharp
// /api/v1/invoices, /api/v2/invoices
app.MapEndpoints().WithApiVersioning();
```

## GitLab (корпоративный)

GitLab репозитории: `gitlab.akbars.tech`

### Абдт-библиотеки

Исходный код NuGet-пакетов `Abdt.*` доступен через корпоративный GitLab:
`gitlab.akbars.tech/sharedprojects/`

Для доступа к исходникам используй skill `abdt-gitlab`.

