---
type: index
title: LLM Wiki Index
description: Контентный каталог wiki — routing-файл. Агент читает первым, маршрутизируется по ссылкам.
tags: [index, routing]
updated: 2026-12-30
sources: []
---

# LLM Wiki Index

> Routing-файл: читай страницу по ссылке через Read, не грузи всё сразу.
> Начало — [overview](topics/overview.md). Детали маршрутизации — wiki_search по description.

## Topics

| Страница | Summary |
|----------|---------|
| [overview](topics/overview.md) | Приоритет правил, базовый стандарт (дефолт проектов), гигиена правок; API-факты — «лестница источников» |
| [language](topics/language.md) | Версии C#/.NET, фичи C# 12-14, MCP microsoft-learn |
| [architecture](topics/architecture.md) | Vertical Slice, Entry-паттерн, зависимости, SharedKernel, CPM, K8s |
| [mapping](topics/mapping.md) | Ручной маппинг, Mapster, AutoMapper — приоритеты |
| [testing](topics/testing.md) | Скоуп тестирования (Регламент АБЦТ), чистота тест-кода, структура |
| [testing-stack](topics/testing-stack.md) | Стек ABDT: xunit.v3+MTP, Moq, AutoFixture, Testcontainers, WAF; perf BDN/k6 |
| [coding-standards](topics/coding-standards.md) | Стиль, naming, .editorconfig, Guard, GeneratedRegex, иммутабельность |
| [error-handling](topics/error-handling.md) | TypedResults, ValidationProblem, exception middleware, Guard |
| [database](topics/database.md) | EF Core, миграции, Migrator, DomainEventInterceptor, Npgsql, NodaTime, CQRS |
| [endpoints](topics/endpoints.md) | EndpointBase, ValidationFilter, FluentValidation, OpenApi, версионирование |
| [documentation](topics/documentation.md) | XML-комментарии, подавление предупреждений |
| [workflow](topics/workflow.md) | CLI, фильтры VSTest/MTP, Build.props, TimeProvider, релиз NuGet (CI/CD) |
| [abdt](topics/abdt.md) | Инфраструктурный стандарт (при старте сервиса): Quality Gates, CI/CD, K8s, Docker, PostgreSQL, GitLab |
| [adapter](topics/adapter.md) | Адаптеры — структура, composition root, endpoint discovery |
| [adapter-clients](topics/adapter-clients.md) | Адаптер: клиенты REST/SOAP, Transformation, события |
| [gateway](topics/gateway.md) | API Gateway — YARP, авторизация, transformation; не из шаблона |
| [rest-api](topics/rest-api.md) | REST API — проектирование: принципы, имена, пагинация, ETag |
| [rest-api-implementation](topics/rest-api-implementation.md) | REST реализация: HTTP/JSON, ProblemDetails, OData, версии, телеметрия |
| [code-review](topics/code-review.md) | Процесс Code Review: workflow, роли, 2 апрува, вердикты |
| [code-review-checklist](topics/code-review-checklist.md) | Критерии качества: SOLID, оформление, ошибки, тесты, безопасность, MR |
| [banking-ru](topics/banking-ru.md) | Банковский домен РФ — платежи, карты, СБП, ЕБС, лимиты |
| [compliance-ru](topics/compliance-ru.md) | Регуляторика РФ — 115-ФЗ, 152-ФЗ, 161-ФЗ, ЦБ, ФСТЭК/ФСБ, PCI DSS |
| [ai-sdlc](topics/ai-sdlc.md) | AI SDLC (aibars) — стадии, шлюзы, роли агентов |
| [ai-sdlc-contracts](topics/ai-sdlc-contracts.md) | AI SDLC: контракт артефактов, GitFlow, CI-контракт, статусы Jira |

## Entities (библиотеки и инструменты)

| Страница | Summary |
|----------|---------|
| [ef-core](entities/ef-core.md) | Entity Framework Core — ORM, миграции, tracking, N+1 |
| [npgsql](entities/npgsql.md) | Npgsql — драйвер PostgreSQL, NpgsqlDataSource pooling |
| [nodatime](entities/nodatime.md) | NodaTime — временные типы для PostgreSQL |
| [domain-event-interceptor](entities/domain-event-interceptor.md) | SaveChangesInterceptor для domain events |
| [xunit-v3](entities/xunit-v3.md) | xUnit v3 — 3.2.2/4.0.1, MTP, динамический skip |
| [mtp](entities/mtp.md) | Microsoft.Testing.Platform — раннер вместо VSTest; CS1705 |
| [coverlet](entities/coverlet.md) | Coverlet + ReportGenerator — coverage, runsettings, CI/CD |
| [autofixture](entities/autofixture.md) | AutoFixture + AutoMoq — тест-данные и моки |
| [testcontainers](entities/testcontainers.md) | Testcontainers — Docker для интеграционных тестов |
| [web-application-factory](entities/web-application-factory.md) | WebApplicationFactory — ASP.NET Core in-memory |
| [mapster](entities/mapster.md) | Mapster — маппинг (опционально) |
| [automapper](entities/automapper.md) | AutoMapper — маппинг (существующий код) |
| [scrutor](entities/scrutor.md) | Scrutor — сканирование сборок для DI |
| [opentelemetry-dotnet](entities/opentelemetry-dotnet.md) | OpenTelemetry .NET — трассировка, метрики |
| [asp-versioning](entities/asp-versioning.md) | Asp.Versioning — API versioning, OpenApi по версиям |
| [dotnet](entities/dotnet.md) | Целевой стек net10.0 + LangVersion 14, фичи C# 12-14 |
| [abdt-packages](entities/abdt-packages.md) | ABDT домены — hub-обзор |
| [abdt-logging](entities/abdt-logging.md) | Abdt.Infrastructure.Logging — логирование, Ndc/NLog |
| [abdt-queue](entities/abdt-queue.md) | Abdt.Infrastructure.Queue — RabbitMQ, DI, метрики |
| [abdt-caching](entities/abdt-caching.md) | Abdt.Infrastructure.Caching — Redis, scaling |
| [abdt-eventbus](entities/abdt-eventbus.md) | Abdt.Infrastructure.EventBus — Kafka, integration events |
| [abdt-configuration-validation](entities/abdt-configuration-validation.md) | Configuration.Validation — валидация конфигов |
| [abdt-monitoring](entities/abdt-monitoring.md) | Monitoring — HealthCheck (/health*), Prometheus |
| [abdt-opentelemetry](entities/abdt-opentelemetry.md) | OpenTelemetry — метрики (Quality Gates) |
| [abdt-codeanalysis](entities/abdt-codeanalysis.md) | CodeAnalysis — Roslyn-анализаторы (Quality Gates) |
| [abdt-livebpm](entities/abdt-livebpm.md) | Abdt.LiveBpm — SDK Camunda BPM: обзор, DI, конфигурация, грабли |
| [abdt-livebpm-handlers](entities/abdt-livebpm-handlers.md) | LiveBPM хендлеры: Task/Event/Async, retry/lock, perf |
| [abdt-livebpm-events](entities/abdt-livebpm-events.md) | LiveBPM: старт процесса, trigger message, domain events |
| [abdt-livebpm-repo](entities/abdt-livebpm-repo.md) | LiveBPM: пакеты монорепо, зависимости, CI/CD, версии |
| [abdt-lightbpm](entities/abdt-lightbpm.md) | Abdt.LightBpm — embedded BPMN (Durable Task): обзор, vs LiveBPM |
| [abdt-lightbpm-bpmn](entities/abdt-lightbpm-bpmn.md) | LightBPM: BPMN-элементы, XML-примеры |
| [abdt-lightbpm-handlers](entities/abdt-lightbpm-handlers.md) | LightBPM: ITaskHandler, HandleResult, лучшие практики |
| [abdt-lightbpm-management](entities/abdt-lightbpm-management.md) | LightBPM: запуск процессов, Management API, Admin UI |
| [abdt-rate-limiting](entities/abdt-rate-limiting.md) | RateLimiting — DDoS + business, Redis sliding-window: обзор, грабли |
| [abdt-rate-limiting-config](entities/abdt-rate-limiting-config.md) | RateLimiting: [RateLimit], интервалы, ключи Redis |
| [abdt-generators](entities/abdt-generators.md) | Generators — source-генераторы HTTP-клиентов из OpenAPI: подключение |
| [abdt-generators-architecture](entities/abdt-generators-architecture.md) | Generators: устройство (Scriban/NSwag), контракт, тесты, packable |
| [gitlabci-templates](entities/gitlabci-templates.md) | GitLab CI Templates — deploy_k8s/stageless, helm |

## Concepts

| Страница | Summary |
|----------|---------|
| [vertical-slice](concepts/vertical-slice.md) | Vertical Slice — фича = самодостаточная вертикаль |
| [grasp](concepts/grasp.md) | GRASP — распределение ответственностей в VSA |
| [solution-scale](concepts/solution-scale.md) | YAGNI/SRP — масштаб решения: дефолт „как в шаблоне“, чек-лист |
| [test-case-coverage](concepts/test-case-coverage.md) | Покрытие кейсов TestRail автотестами: шкала по шагам, приёмка, flaky/карантин, контракт матрицы |
| [entry-pattern](concepts/entry-pattern.md) | Entry-классы для DI-регистрации по подслоям |
| [result-pattern](concepts/result-pattern.md) | Result pattern — error flow без exceptions |
| [fail-fast](concepts/fail-fast.md) | Fail fast — без catch в бизнес-коде, границы доверия |
| [configure-await](concepts/configure-await.md) | ConfigureAwait(false) — когда нужен и когда шум |
| [typed-results](concepts/typed-results.md) | TypedResults — типизированные HTTP-ответы |
| [validation-problem](concepts/validation-problem.md) | ValidationProblem — ошибки валидации из filter |
| [endpoint-base](concepts/endpoint-base.md) | EndpointBase — базовый класс endpoint discovery |
| [validation-filter](concepts/validation-filter.md) | ValidationFilter — filter для FluentValidation |
| [domain-event-interceptor](concepts/domain-event-interceptor.md) | Domain event dispatching через EF interceptor |
| [compiled-queries](concepts/compiled-queries.md) | Compiled queries — кэширование EF запросов |
| [generated-regex](concepts/generated-regex.md) | GeneratedRegex — source-generated regex |
| [openapi](concepts/openapi.md) | Microsoft.AspNetCore.OpenApi — генерация спеки |
| [time-provider](concepts/time-provider.md) | TimeProvider — абстракция времени |
| [central-package-management](concepts/central-package-management.md) | CPM — Directory.Packages.props, уязвимости |
| [story-decomposition](concepts/story-decomposition.md) | Story Decomposition — нарезка эпика, артефакты agent-pack |
| [story-decomposition-techniques](concepts/story-decomposition-techniques.md) | T-сплит, WAHZUR, карпаччо, risk-first, INVEST |
| [cross-platform](concepts/cross-platform.md) | Кроссплатформенность — Windows → Linux, чек-лист |
| [code-smells](concepts/code-smells.md) | Запахи кода — каталог, чек-лист ревьюера |
| [mechanical-quality-gates](concepts/mechanical-quality-gates.md) | Механические гейты — правило, проверяемое тулом |

## Meta

- [overview](overview.md) — wiki-level обзор, как пользоваться
- [contributing](contributing.md) — ingest, конвенции, бюджеты
