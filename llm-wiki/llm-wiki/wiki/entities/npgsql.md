---
type: entity
title: Npgsql
description: ADO.NET драйвер PostgreSQL. NpgsqlDataSource для connection pooling.
tags: [npgsql, postgresql, database, connection-pooling]
updated: 2026-07-17
sources:
  - topics/database.md
  - topics/abdt.md
---

# Npgsql

Npgsql — ADO.NET драйвер PostgreSQL. В ABDT-проектах используется как `NpgsqlDataSource` (Singleton) для общего пула соединений.

## NpgsqlDataSource (connection pooling)

```csharp
serviceCollection.AddSingleton<NpgsqlDataSource>(_ =>
    new NpgsqlDataSourceBuilder(connectionString).Build());

serviceCollection.AddDbContext<AppDbContext>((sp, options) => {
    var dataSource = sp.GetRequiredService<NpgsqlDataSource>();
    options.UseNpgsql(dataSource, ob => ob.UseNodaTime());
});
```

Не создавай новые подключения для каждого DbContext — используй общий DataSource.

## Пакеты

| Пакет | Назначение |
|-------|-----------|
| `Npgsql` | ADO.NET драйвер |
| `Npgsql.EntityFrameworkCore.PostgreSQL` | EF Core провайдер |
| `Npgsql.EntityFrameworkCore.PostgreSQL.NodaTime` | NodaTime интеграция |

См. также: [[entities/ef-core]], [[entities/nodatime]], [[topics/database.md]], [[topics/abdt.md]]
