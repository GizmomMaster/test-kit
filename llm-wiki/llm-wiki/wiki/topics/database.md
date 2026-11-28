---
type: topic
title: База данных и EF Core
description: EF Core, миграции, Migrator, DomainEventInterceptor, Npgsql, NodaTime, репозитории (CQRS)
tags: [database, ef-core, migrations, migrator, domain-events, npgsql, nodatime, repositories, cqrs]
updated: 2026-08-14
sources: []
---

# 07 — База данных и EF Core

При изменениях, связанных с БД:
- сначала определи, как проект организует сущности, конфигурации и миграции
- следуй существующему стилю DbContext, EntityTypeConfiguration, naming conventions и миграций
- не предлагай миграции и обновление БД, если задача этого не требует
- при запросах учитывай tracking/no-tracking, IQueryable vs IEnumerable, N+1 и лишнюю материализацию

## Миграции

dotnet ef migrations add <Name> - добавление миграции
dotnet ef database update - выполняй только если явно запрошено пользователем или безопасно для dev-среды

### Migrator-проект и MigrationsRunner

EF Core-вариант шаблона включает отдельный проект **`*.Migrator`** (console, Sdk.Web), который применяет миграции при деплое:

- `Program.cs` → `MigrationsRunner.ApplyMigrations(logger, serviceProvider, appName)`.
- `Infrastructure/Data/MigrationsRunner.cs` создаёт scope, берёт `AppDbContext` и вызывает `dbContext.Database.MigrateAsync()`; логирует старт/успех/фатальную ошибку.
- `Program.cs` регистрирует `AppDbContext` через `options.UseNpgsql(Configuration["App:DbConnectionString"], ob => ob.CommandTimeout(Configuration.GetValue<int>("App:MigrationTimeoutInSeconds")))`.

Конфигурация: `App:DbConnectionString`, `App:MigrationTimeoutInSeconds`. Миграции создаются в Infrastructure (`add-migrations.cmd` в `Infrastructure/Data/Tools/`), применяются из Migrator-проекта. Не дублируй применение миграций в Web — для этого предназначен Migrator.

## DomainEventInterceptor (EF Core)

Если проект использует domain events через EF Core interceptor:

```csharp
internal sealed class DomainEventInterceptor(DomainEventDispatcher dispatcher)
    : SaveChangesInterceptor
{
    // SavingChangesAsync — диспатчит локальные события ДО SaveChanges
    // SavedChangesAsync — публикует интеграционные события ПОСЛЕ SaveChanges
}
```

Порядок:
1. `SavingChangesAsync` → диспатч локальных domain events (в той же транзакции)
2. `SaveChanges` → сохранение в БД
3. `SavedChangesAsync` → публикация интеграционных событий через EventBus (после коммита)

Не удаляй interceptor — он обеспечивает корректную последовательность событий.

## Npgsql DataSource (connection pooling)

Для PostgreSQL с Npgsql используй `NpgsqlDataSource` как Singleton для общего пула соединений:

```csharp
serviceCollection.AddSingleton<NpgsqlDataSource>(_ =>
    new NpgsqlDataSourceBuilder(connectionString).Build());

serviceCollection.AddDbContext<AppDbContext>((sp, options) => {
    var dataSource = sp.GetRequiredService<NpgsqlDataSource>();
    options.UseNpgsql(dataSource, ob => ob.UseNodaTime());
});
```

Не создавай новые подключения для каждого DbContext — используй общий DataSource.

## Репозитории

- Интерфейс репозитория — в Core/Domain, реализация — в Infrastructure
- `CommitAsync` — явный commit (SaveChangesAsync), вызывается явно в Handle/Service
- Bulk-операции — сразу в БД (без загрузки в память), с XML-комментарием о последствиях
- Eager-loading методы (`GetAllByIdAsync`) — для запросов с нужными include

### CQRS-подобное разделение репозиториев (read/write)

Шаблон ServiceTemplate разделяет доступ к данным на два репозитория (лёгкий CQRS без отдельных handler'ов):

- **`IInvoiceRepository`** (запись, в `Core/InvoiceAggregate/`) — команды: `AddAsync`, `GetByIdAsync`, `BulkDeleteAsync<T>`, `CommitAsync`.
- **`IQueryRepository`** (чтение, в `Core/Abstractions/`) — универсальный generic-read репозиторий:
  - `GetByIdAsync<T>` / `GetByIdAsync<TEntity, TResponse>(projection)` — все запросы на чтение идут через **`AsNoTracking()`**
  - `ListAsync<TEntity, TResponse>(filter, projection, pageNumber, pageSize)` — пагинация, возвращает `(List<TResponse> data, bool hasNextPage)` (запрос берёт `pageSize+1` элементов, лишний отсекается)
  - `QueryWithOData<TEntity, TResponse>(ODataQueryOptions, projection)` — применение OData-запроса (`filter`/`orderby`/`top`/`skip`) через `queryOptions.ApplyTo()`

Реализации — в `Infrastructure/Data/`: `InvoiceRepository` и `QueryRepository` (на EF Core). Абстрактные интерфейсы `IInvoiceRepository`/`IQueryRepository` живут в **Core**. Используй `IQueryRepository` для read-запросов (проекции, пагинация, OData) и конкретный репозиторий агрегата — для команд.

> Правила OData-параметров (`filter`/`orderby`/`top`/`skip` без `$`), пагинации `hasNextPage` и ответа коллекций — см. [[topics/rest-api]].

## NodaTime для PostgreSQL

ABDT-проекты используют NodaTime для работы с временными типами PostgreSQL:

```csharp
options.UseNpgsql(dataSource, ob => ob.UseNodaTime());
```

Это означает:
- `LocalDateTime`, `Instant`, `OffsetDateTime` — маппятся на PostgreSQL типы
- Не используй `DateTime` напрямую в доменной модели — используй `NodaTime` типы
- `TimeProvider` — для абстракции времени (тестируемость)

