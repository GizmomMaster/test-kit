---
type: entity
title: LightBPM — Abdt.LightBpm
description: Встраиваемый (Embedded) BPMN-движок на базе Durable Task Framework — оркестрация процессов без внешнего BPM-сервера: обзор, архитектура, конфигурация, сравнение с LiveBPM; диаграммы — abdt-lightbpm-bpmn, хендлеры — abdt-lightbpm-handlers, управление — abdt-lightbpm-management.
tags: [abdt, lightbpm, bpm, bpmn, durable-task, embedded-engine, postgresql, ef-core, orchestration]
updated: 2026-11-04
sources:
  - https://kb.akbars.ru/x/_zCZFg (Confluence, space "Live plus", pageId=379138299)
  - https://kb.akbars.ru/x/qCMpG (Confluence, "Abdt.LightBpm Development Guide", pageId=405349288)
  - https://gitlab.akbars.tech/livebpm/abdt.lightbpm (GitLab, branch=dev)
  - https://github.com/Azure/durabletask (Durable Task Framework)
  - https://lightbpm-livebpm.dev.akbars.ru/ (Demo)
  - topics/abdt.md
  - entities/abdt-livebpm.md
---

# LightBPM — Abdt.LightBpm

Встраиваемый (Embedded) движок BPMN (Business Process Model and Notation) на основе **Durable Task Framework**. Позволяет создавать и выполнять бизнес-процессы, описанные в BPMN-диаграммах, с поддержкой долгоживущих оркестраций, обработки внешних событий и интеграции с внешними системами. LightBpm разработан с прицелом на совместимость с [[entities/abdt-livebpm|LiveBPM]] и имеет аналогичный API. Рекомендуется первоначальное ознакомление с документацией LiveBPM для более глубокого погружения в предметную область.

> Детальные страницы: [[entities/abdt-lightbpm-bpmn]] — BPMN-элементы и XML-примеры; [[entities/abdt-lightbpm-handlers]] — ITaskHandler, результаты, лучшие практики; [[entities/abdt-lightbpm-management]] — запуск процесса, сообщения, Management API, Admin UI, НФТ.

Репозиторий: `gitlab.akbars.tech/livebpm/abdt.lightbpm` (branch=`dev`). Demo: `lightbpm-livebpm.dev.akbars.ru`.

## Назначение и область применения

При интеграциях систем с LBpm (Camunda) необходимо затрачивать большие ресурсы — при небольшом количестве процессов системам приходится затаскивать «тяжёлую» Camunda. Разработка своего сервиса оркестрации с использованием собственного движка при небольшом количестве процессов даёт экономию ресурсов для интегрируемых систем.

**Плюсы библиотеки:**
- Унификация
- Сокращение времени на разработку для интегрирующихся систем
- «Бесшовный» переход от LightBpm к Camunda и обратно при изменении количества процессов

**Функциональное назначение:** оркестрация бизнес-процессов. Сервис должен заменить Camunda при небольшом количестве процессов.

## Архитектура

### Технологический стек

| Компонент | Назначение |
|-----------|-----------|
| **Durable Task Framework** | Основа для долгоживущих оркестраций |
| **Entity Framework Core** | Работа с реляционными БД (PostgreSQL) |
| **ASP.NET Core** | REST API и веб-интерфейс |
| **gRPC** | Распределённое взаимодействие (опционально) |
| **PostgreSQL** | Хранилище состояния процессов |

### Архитектурные варианты deployment

1. **Микросервисы с оркестратором (gRPC)** — движок работает как отдельный сервис, worker-ы подключаются через gRPC
2. **Микросервисы с общей БД** — несколько сервисов разделяют одну БД PostgreSQL
3. **Отдельный сервис (Embedded)** — движок встроен в .NET-сервис (in-process), пример: `gitlab.akbars.tech/livebpm/abdt.lightbpm/-/tree/dev/sample`

### Структура проектов библиотеки

| Проект | Описание |
|--------|----------|
| `Abdt.LightBpm.Core` | Ядро движка, базовые интерфейсы и абстракции |
| `Abdt.LightBpm.Contracts` | Контракты и модели данных |
| `Abdt.LightBpm.Worker` | Базовые классы для оркестраций и активностей |
| `Abdt.LightBpm.Engine` | BPMN-движок, стратегии выполнения элементов |
| `Abdt.LightBpm.EFCore` | Хранилище на основе EF Core |
| `Abdt.LightBpm.EFCore.PostgreSQL` | Расширение для PostgreSQL |
| `Abdt.LightBpm.Api` | REST API для управления процессами |
| `Abdt.LightBpm.Server` | Серверная часть для распределённого хранения |
| `Abdt.LightBpm.Server.Grpc` | gRPC реализация сервера |
| `Abdt.LightBpm.Client` | Клиент для программного управления |
| `Abdt.LightBpm.Ui` | Веб-интерфейс для мониторинга |
| `Abdt.LightBpm.BpmnAnalyzer` | Анализатор и валидатор BPMN-диаграмм |
| `Abdt.LightBpm.All` | Метапакет (объединяет все модули) |

### Основные возможности

- Выполнение BPMN-диаграмм с поддержкой всех основных элементов (startEvent, endEvent, serviceTask, receiveTask, gateway, subProcess, callActivity)
- Поддержка граничных событий (timer, error, escalation) — на данный момент только прерывающих
- Механизм handler-ов для выполнения внешних задач
- Механизм отправки сообщений процессу
- Служебный REST API для управления процессами
- Веб-интерфейс для мониторинга и отладки
- Поддержка PostgreSQL через EF Core в качестве хранилища
- Встроенный валидатор BPMN-диаграмм
- Auto-purge: автоматическая очистка истории завершённых процессов (по умолчанию раз в сутки, старше 30 дней)

## Конфигурация

В `Startup.cs` / `Program.cs`:

```csharp
using Abdt.LightBpm.All;

// Настройка LightBpm
builder.Services.AddLightBpm(options =>
{
    options.AppName = "MyBpmService";
    options.UseUI = true;                                    // Включить веб-интерфейс
    options.EnableServer = true;                             // Включить серверный режим
    options.UseDatabaseConnectionString = builder.Configuration.GetConnectionString("DefaultConnection");
    options.AutoPurgeConfiguration = builder.Configuration
        .GetSection("LightBpm:AutoPurge").Get<AutoPurgeConfiguration>(); // не обязательно, включено по умолчанию
    options.UseGrpcServerUrl = builder.Configuration["App:GrpcServerUrl"]; // адрес сервера (не совместим с EnableServer)
});

// Использование LightBpm
app.UseLightBpm(app.Services);
```

**Опции `AddLightBpm`:**

| Опция | Описание |
|-------|----------|
| `AppName` | Имя сервиса |
| `UseUI` | Включить веб-интерфейс мониторинга |
| `EnableServer` | Включить серверный режим (in-process) |
| `UseDatabaseConnectionString` | Строка подключения к БД |
| `AutoPurgeConfiguration` | Настройка автоочистки (null для отключения) |
| `UseGrpcServerUrl` | Адрес gRPC-сервера (микросервисный режим, не совместим с `EnableServer`) |

Регистрация handler-а: `builder.Services.AddHandler<MyTaskHandler>(topicName: "MyTask");`

## LightBPM vs LiveBPM + Camunda

### Используйте LightBPM, когда:

1. **Нужен встроенный (Embedded) движок** — BPMN-движок работает внутри .NET-сервиса (in-process), без отдельного внешнего сервера.
2. **Важна простота инфраструктуры** — снижение нагрузки, отсутствие отдельной БД Camunda, кластеров Java. LightBPM использует существующую БД (PostgreSQL) и Durable Task Framework.
3. **Сценарий локален для сервиса** — процессы описывают логику внутри одного сервиса или группы тесно связанных сервисов (микросервисы с оркестратором через gRPC/общую БД), не требуется глобальная корпоративная шина.
4. Достаточно поддерживаемых на данный момент элементов BPMN 2.0.
5. Для быстрого старта с дальнейшим быстрым переходом на LiveBPM + Camunda.

### Используйте LiveBPM + Camunda, когда:

1. Требуется полная поддержка BPMN 2.0 нотации.
2. Нужна централизация — есть или планируется единый кластер Camunda для множества систем.
3. Требуются специфические интеграции — готовые решения для RabbitMQ и диспетчера задач LiveSpace.
4. Распределённая архитектура — менеджмент процессами отделён от бизнес-логики, процессы живут независимо от жизненного цикла .NET-сервисов.

### Резюме

| | LightBPM | LiveBPM + Camunda |
|---|---|---|
| Тип | Embedded, in-process | External engine, enterprise scale |
| Деплой | Проще (Durable Task) | Отдельный сервер Camunda |
| Хранилище | Существующая PostgreSQL | Отдельная БД Camunda |
| BPMN 2.0 | Подмножество элементов | Полная поддержка |
| Интеграции | Самостоятельно | Готовые (RabbitMQ, LiveSpace) |
| Переход | Быстрый старт -> возможен переход на Camunda | Enterprise scale |

## FAQ

**Как обновить BPMN-диаграмму?** Обновите файл в `resources/bpmn/`, перезапустите приложение. Новые процессы будут использовать обновлённую диаграмму.

**Как отладить процесс?** Используйте веб-интерфейс для просмотра состояния процесса и логи для отладки handler-ов.

**Как перезапустить процесс?** `POST /api/v1/orchestrations/{instanceId}/rewind` с `{"reason":"Recovery"}`.

**Как завершить процесс с ошибкой?** `POST /api/v1/orchestrations/{instanceId}/terminate` с `{"reason":"Error"}`.

**Как отправить сообщение процессу?** `POST /api/v1/orchestrations/{instanceId}/raiseevent/{eventName}` с JSON-данными.

## Jira-задачи

LP-3838, OEIR-7899, OEIR-8246, LP-4636, LP-4668, OEIR-8475, LP-4729, LP-4926, LP-4936, LP-4871 (team.akbars.ru).

## Связанные страницы

- [[entities/abdt-lightbpm-bpmn]] — поддерживаемые BPMN-элементы, XML-примеры
- [[entities/abdt-lightbpm-handlers]] — ITaskHandler, HandleResult, лучшие практики
- [[entities/abdt-lightbpm-management]] — запуск процесса, сообщения, Management API, Admin UI, НФТ
- [[entities/abdt-livebpm]] — LiveBPM SDK для Camunda BPM (внешний движок, enterprise scale)
- [[entities/abdt-packages]] — ABDT домены (hub)
- [[topics/abdt]] — ABDT-специфика: Quality Gates, CI/CD, PostgreSQL, GitLab
- [[entities/ef-core]] — EF Core (хранилище LightBPM)
- [[entities/npgsql]] — Npgsql (PostgreSQL драйвер)
