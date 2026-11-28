---
type: entity
title: Entity Framework Core
description: ORM для .NET — миграции, tracking/no-tracking, N+1, конфигурации сущностей
tags: [ef-core, orm, database, migrations, tracking]
updated: 2026-08-10
sources:
  - topics/database.md
  - topics/abdt.md
---

# Entity Framework Core

EF Core — основной ORM в ABDT-проектах. Используется с PostgreSQL через `Npgsql.EntityFrameworkCore.PostgreSQL`.

## Ключевые практики

- **Tracking/no-tracking**: выбирай `AsNoTracking()` для read-only запросов
- **N+1**: избегай lazy-loading; используй явные `Include()` или projection
- **IQueryable vs IEnumerable**: фильтруй на стороне БД, не материализуй раньше времени
- **Bulk-операции**: сразу в БД (без загрузки в память), с XML-комментарием о последствиях

## Миграции

```bash
dotnet ef migrations add <Name>
# database update — только если явно запрошено
dotnet ef database update
```

## Провайдер PostgreSQL + NodaTime

```csharp
options.UseNpgsql(dataSource, ob => ob.UseNodaTime());
```

См. также: [[entities/npgsql]], [[entities/nodatime]], [[entities/domain-event-interceptor]], [[concepts/compiled-queries]], [[topics/database.md]], [[topics/abdt.md]]
