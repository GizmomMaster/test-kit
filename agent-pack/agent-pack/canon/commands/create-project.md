---
description: Создание нового сервиса из шаблона Abdt.ServiceTemplate.Template
allowedTools: [shell, read, glob]
---

Создай новый сервис из шаблона ABDT ServiceTemplate.

## Параметры шаблона

| Параметр | Обязательный | Описание |
|----------|:---:|----------|
| `-o <path>` | ✅ | Путь для создания проекта |
| `--app <name>` | ✅ | Полное имя сервиса, например `Abdt.SomeDomain.SomeService` |
| `--project-namespace <ns>` | ✅ | Пространство имён, например `abo` |
| `--service <name>` | ✅ | Короткое имя сервиса, например `some-service` |
| `--efcore` | | EF Core + PostgreSQL |
| `--dapper` | | Dapper + PostgreSQL |
| `--cache` | | Redis кэш |
| `--queue` | | RabbitMQ очередь |
| `--eventBus` | | Kafka EventBus |
| `--hangfire` | | Hangfire фоновые задачи |
| `--netApp` | | AWS S3 хранилище |
| `--liveBpm` | | LiveBpm/Camunda BPM |
| `--adapter` | | Adapter-режим (интеграционный сервис) |
| `--test` | | Включить тестовые проекты |
| `--force` | | Перезаписать существующие файлы |

## Предварительные действия

### 1. Собрать актуальный nupkg
```powershell
build.cmd    # Windows
build.sh     # Linux/Mac
```

### 2. Зарегистрировать шаблон
```powershell
dotnet new install build\Abdt.ServiceTemplate.Template.*.nupkg
```

## Создание проекта

```powershell
dotnet new netcore `
  -o <output_path> `
  --app <Full.Service.Name> `
  --project-namespace <namespace> `
  --service <short-service-name> `
  [--efcore|--dapper] `
  [--cache] [--queue] [--eventBus] [--hangfire] [--netApp] [--liveBpm] [--adapter] [--test] [--force]
```

## Пост-создание

```powershell
cd <output_path>
dotnet restore
dotnet build
dotnet test    # если --test был включён
```

## Частые проблемы

| Проблема | Решение |
|----------|---------|
| `--efcore` и `--dapper` одновременно | Используется EF Core (Dapper игнорируется) |
| `--adapter` + `--efcore` | Adapter-режим исключает Core/Migrator, БД не используется |
| Шаблон не найден | Выполнить `dotnet new install build\*.nupkg` |
| Restore ошибок | Проверить доступ к внутреннему Artifactory `akbars.tech` |
