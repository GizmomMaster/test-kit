---
type: topic
title: Архитектура
description: Vertical Slice, Entry-паттерн, направление зависимостей, SharedKernel/Core, domain events, CPM
tags: [architecture, vertical-slice, entry-pattern, dependencies, sharedkernel, cpm]
updated: 2026-11-16
sources:
  - https://kb.akbars.ru/spaces/CKRENI/pages/118948782/
  - https://kb.akbars.ru/spaces/CKRENI/pages/413123355/
---

# 02 — Архитектура

## Анализ проекта

Сначала анализируй существующую архитектуру репозитория.

## Микросервисная платформа ИС

Информационная система строится как набор микросервисов: сервис — самостоятельная единица сборки и деплоя, разворачивается в Kubernetes; деплой — через CI/CD, контейнеризация и оркестрация — часть инфраструктурного слоя платформы. При проектировании:

- Сервис stateless, конфигурация — снаружи (переменные окружения); собственные данные — в PostgreSQL ([[topics/database]]), чужие данные — только через API владельца, не прямым доступом к его БД.
- Взаимодействие с другими сервисами и внешними системами — через интеграционные механизмы: adapter-сервисы и integration events ([[topics/adapter]]), API-шлюз ([[topics/gateway]]).
- Сервис готов к оркестрации: health-эндпоинты для проб Kubernetes ([[entities/abdt-monitoring]]).
- Сборка и запуск — только на доверенных образах платформы: [[topics/abdt]], раздел «Доверенные образы (Harbor)».

## Поддерживаемые паттерны

Масштаб решения — YAGNI/SRP: дефолт „как в шаблоне“, отклонение — только явное указание в BRD — [[concepts/solution-scale]].

Поддерживай текущие паттерны проекта только если они реально используются:
- layered architecture
- clean/onion
- vertical slice
- services
- repositories
- result pattern
- validators
- mapping extensions
- handlers

## Vertical Slice Architecture

Если проект использует Vertical Slice Architecture:

- Каждая бизнес-фича — самодостаточная «вертикаль» в своей папке
- Фича содержит: Endpoint + Handle + Request DTO + Mapping + Validators
- Endpoint обнаруживается автоматически (сканирование сборок, обычно через Scrutor)
- Handle — статический метод с DI через параметры (не MediatR)

Структура фичи:
```
Feature/
  Invoice/
    Create/
      Create.cs              ← Endpoint + Handle
      Create.InvoiceRequest.cs ← Request DTO
      Create.Mapping.cs      ← Маппинг
      Create.Validators.cs   ← Валидаторы
```

## Entry-паттерн (DI регистрация)

Если проект использует Entry-классы для регистрации зависимостей:

- Каждый подслой имеет `Entry.cs` — статический класс с extension-методом
- Метод принимает `IServiceCollection` и параметры конфигурации
- Composition root (`Program.cs` / `Startup.cs`) собирает всё через цепочку вызовов

```csharp
// Infrastructure/Data/Entry.cs
public static class Entry {
    public static IServiceCollection AddData(this IServiceCollection services, string connectionString) { ... }
}
```

## Направление зависимостей

Следи за направлением зависимостей между проектами:

- SharedKernel → абстракции и базовые типы; **не зависит от Core/Feature/Infrastructure** (см. ниже про реальные пакеты)
- Domain/Core → никогда не зависит от Infrastructure
- Contracts → не зависит от других проектов (обычно `netstandard2.1`)
- Infrastructure → зависит от Core/Domain (реализация интерфейсов)
- Application/Feature → зависит от Core, может от Infrastructure (см. ниже)
- Web/API → зависит от всех слоёв (composition root)

Никогда не создавай обратные зависимости (Infrastructure → Feature, Core → Infrastructure).

### SharedKernel vs Core (разведение нижних слоёв)

Шаблон ServiceTemplate разводит два «нижних» слоя, которые часто путают:

- **SharedKernel** — framework-абстракции и переиспользуемые хелперы, **без бизнес-логики**:
  - `Abstraction/`: `IEndpoint`, `EndpointBase`, `IAggregateRoot`, `IEventBus`, `IIntegrationEventMapper`, `IDomainEventHandler<>`, `IJob`, `IUpdateCommand`, `IAwsS3Service`
  - `Event/`: `IDomainEvent`, `DomainEventBase`, `IntegrationDomainEventBase`, `EntityWithDomainEvents`, `DomainEventDispatcher`
  - `Entity/`, `Exceptions/`, `Extensions/`, `Helpers/` (`ODataBuilder`, `PredicateBuilder`), `OpenApi/` (трансформеры `ConfigDocument`, `LoggingHeadersParameters`, `SchemaIdsHelper`), `Services/` (`CriticalHostedService`)
  - Проект `SharedKernel.csproj` ссылается на: `Abdt.Infrastructure.Queue` (только **абстракции** очереди — `IConsumer<>`, `IEventQueue`, `SubscribeConfiguration`), `Microsoft.AspNetCore.OData`, `Microsoft.OData.Client`, `Microsoft.AspNetCore.OpenApi`, `Microsoft.OpenApi`, `FrameworkReference Microsoft.AspNetCore.App`. То есть **SharedKernel не «ни от кого не зависит»** — он тянет ABDT-абстракции Queue и ASP.NET/OData/OpenApi-типы.
- **Core** — бизнес-домен сервиса:
  - `InvoiceAggregate/` (агрегаты, сущности, value objects), `Abstractions/` (`IQueryRepository`, `IUpdateCommand`), `Events/` (доменные события), `Options/` (`AppOptions`, `HangfireJobsOptions`)
  - Проект `Core.csproj`: `FrameworkReference Microsoft.AspNetCore.App` + `Abdt.Infrastructure.Logging.NetCore.Extensions` + `CommunityToolkit.Diagnostics`

Разделение: **SharedKernel** не знает о бизнес-домене, **Core** строится поверх SharedKernel и содержит доменные агрегаты/репозитории.

### Feature → прямые зависимости от ABDT-инфраструктуры

Прикладной слой (`Feature`) в шаблоне **напрямую** ссылается на конкретные ABDT-пакеты, а не только на абстракции Core:

- `Abdt.Infrastructure.Queue` (очередь, `IConsumer<>`, `IEventQueue`)
- `Abdt.Infrastructure.EventBus.Kafka` (integration events, `IEventHandler<>`)
- `Hangfire.Core`, `Hangfire.Console` (фоновые recurring-задачи)

Это осознанное решение шаблона: фичи вертикального среза подписываются на консьюмеры/события и регистрируют Hangfire-джобы прямо в `Feature/Entry.cs` (`AddConsumers`, `AddEventHandlers`, `UseJobs`). Следуй этому стилю в проектах шаблона; не вводи промежуточные абстракции поверх ABDT-пакетов без явной необходимости.

> Структура адаптер-сервиса (клиенты внешних систем, слой Transformation, integration events) — в [[topics/adapter]].
> Создание API-шлюза (YARP reverse proxy, авторизация, transformation downstream) — в [[topics/gateway]].

## Не создавай автоматически

- DTO
- validators
- mapping extensions
- interfaces
- services
- handlers
- слои
- abstractions

Добавляй их только если:
- это уже принято в проекте
- это нужно по сложности задачи
- без этого решение будет хуже по читаемости или сопровождению

> Распределение ответственностей внутри среза (кому отдать логику/создание/обработку — Information Expert, Creator, Controller и др.) — см. [[concepts/grasp]]. Преждевременное извлечение общих сервисов («Pure Fabrication») — главная ловушка VSA.

## Архитектурные ограничения

Не добавляй MediatR, CQRS handlers, request/response abstractions или новые application-layer паттерны, если проект ранее их не использовал.

### Domain Events без MediatR

Если проект использует domain events:

- События — `record`-типы, наследующие базовый класс
- Обработчики регистрируются через сканирование сборок (keyed DI)
- Dispatcher — кастомный класс, работающий через `IServiceProvider`
- Локальные события диспатчатся ДО SaveChanges, интеграционные — ПОСЛЕ

Не вводи MediatR в проект, где события реализованы без него.

## Central Package Management

Если проект использует `Directory.Packages.props`:

- Версии пакетов определяются централизованно
- Не добавляй версии в `.csproj` — только в `Directory.Packages.props`
- Используй `<PackageVersion Include="..." Version="..." />`
- Переменные для группировки версий: `<MicrosoftPackageVersion>10.0.*</MicrosoftPackageVersion>`

## API Versioning

Правила API Versioning (регистрация `Asp.Versioning.Http`, версионирование по пути/заголовку, OpenApi по версиям) — в секции [[topics/endpoints]].

