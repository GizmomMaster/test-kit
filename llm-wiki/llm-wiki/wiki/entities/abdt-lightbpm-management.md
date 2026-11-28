---
type: entity
title: LightBPM — запуск процессов, Management API, Admin UI
description: Детализация Abdt.LightBpm — программный запуск процесса и endpoint, отправка сообщений (ITriggerMessageService), Management API (REST), веб-интерфейс Admin UI, нефункциональные требования.
tags: [abdt, lightbpm, management-api, rest, admin-ui, start-process, trigger-message]
updated: 2026-11-04
sources:
  - https://kb.akbars.ru/x/qCMpG (Confluence, "Abdt.LightBpm Development Guide", pageId=405349288)
  - https://kb.akbars.ru/spaces/LP/pages/405357265 (Confluence, "LightBpm. UI", pageId=405357265)
  - https://kb.akbars.ru/spaces/LP/pages/387071919 (Confluence, "LightBpm. Нефункциональные требования", pageId=387071919)
  - https://lightbpm-livebpm.dev.akbars.ru/swagger/index.html (Swagger)
---

# LightBPM — запуск процессов, Management API, Admin UI

> Детализация [[entities/abdt-lightbpm]]: эксплуатация и интеграция — программный запуск
> процесса, сообщения, REST Management API, веб-интерфейс, НФТ. Хендлеры —
> [[entities/abdt-lightbpm-handlers]].

## Запуск процесса

### Программный запуск

```csharp
using Abdt.LightBpm.All.Abstraction;
using Abdt.LightBpm.Contracts;

public class OrderService
{
    private readonly IStartProcessService _startProcessService;

    public OrderService(IStartProcessService startProcessService) => _startProcessService = startProcessService;

    public async Task<string> StartOrderProcess(string orderId, decimal amount)
    {
        var document = new DocumentInfo(orderId, orderId);
        var variables = new Dictionary<string, VariableValue>
        {
            ["Amount"] = new VariableValue(amount.ToString()),
            ["Currency"] = new VariableValue("USD")
        };
        var result = await _startProcessService.StartProcess(document, "OrderProcess", variables);
        return result.ProcessId;
    }
}
```

### Запуск через endpoint

```csharp
private static async Task<Results<Ok<StartProcessResponse>, ValidationProblem>> Handle(
    [FromQuery] string schemeKey,
    [FromQuery] string Input,
    IStartProcessService startProcessService,
    CancellationToken cancellationToken)
{
    var document = new DocumentInfo(Guid.NewGuid().ToString());
    var input = new Dictionary<string, VariableValue>
    {
        ["Input"] = new VariableValue(Input.ToJson()),
    };
    var result = await startProcessService.StartProcess(document, schemeKey, input);
    return TypedResults.Ok(result);
}

[UsedImplicitly]
public class Endpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("processes:start", Handle)
            .Produces<StartProcessResponse>()
            .ProducesProblem(StatusCodes.Status500InternalServerError)
            .ProducesValidationProblem()
            .WithName("startProcess")
            .WithTags("Process");
    }
}
```

## Отправка сообщений процессу

Отправка сообщений осуществляется через `ITriggerMessageService` (аналогично LiveBPM). Реализация интеграции с брокерами не предполагается — тривиальная задача.

```csharp
[PublicAPI]
public interface ITriggerMessageService
{
    // Запуск pipeline-а обработчиков для Receive Task (Event Handler)
    Task<TriggerMessageResponse> TriggerMessage(
        string processId,
        string messageName,
        Dictionary<string, VariableValue> variables,
        CancellationToken cancellationToken = default);

    // Запуск для Receive Task в подпроцессе, вызванном через CallActivity
    Task<TriggerMessageResponse> TriggerMessageSubProcess(
        string processId,
        string subProcessId,
        string messageName,
        Dictionary<string, VariableValue> variables,
        CancellationToken cancellationToken = default);
}
```

## Management API (REST)

### Endpoints

| Метод | Endpoint | Описание |
|-------|----------|----------|
| `GET` | `/api/v1/orchestrations` | Список оркестраций |
| `POST` | `/api/v1/orchestrations` | Создание новой оркестрации |
| `GET` | `/api/v1/orchestrations/{instanceId}` | Состояние оркестрации |
| `GET` | `/api/v1/orchestrations/{instanceId}/{executionId}` | Состояние выполнения |
| `GET` | `/api/v1/orchestrations/{instanceId}/{executionId}/history` | История событий |
| `GET` | `/api/v1/orchestrations/{name}/bpmn` | BPMN-диаграмма |
| `POST` | `/api/v1/orchestrations/{instanceId}/terminate` | Завершить оркестрацию |
| `POST` | `/api/v1/orchestrations/{instanceId}/rewind` | Перезапустить |
| `POST` | `/api/v1/orchestrations/{instanceId}/raiseevent/{eventName}` | Отправить событие |
| `DELETE` | `/api/v1/orchestrations/{instanceId}` | Удалить данные (purge) |

### Примеры вызовов

```bash
# Создание оркестрации
curl -X POST "https://localhost:5001/api/v1/orchestrations" \
  -H "Content-Type: application/json" \
  -d '{"name":"MyProcess","processKey":"MyProcess","variables":{"Amount":{"value":"1500"},"Currency":{"value":"USD"}}}'

# Ответ
# {"instanceId":"order-123","executionId":"abc-123-def","name":"MyProcess","version":"","status":"Running","createdTime":"2024-01-01T12:00:00Z","completedTime":null}

# Состояние
curl -X GET "https://localhost:5001/api/v1/orchestrations/order-123"

# История
curl -X GET "https://localhost:5001/api/v1/orchestrations/order-123/abc-123-def/history"

# Terminate
curl -X POST "https://localhost:5001/api/v1/orchestrations/order-123/terminate" \
  -H "Content-Type: application/json" -d '{"reason":"Order cancelled by user"}'

# Rewind
curl -X POST "https://localhost:5001/api/v1/orchestrations/order-123/rewind" \
  -H "Content-Type: application/json" -d '{"reason":"Recovery after failure"}'

# Raise event
curl -X POST "https://localhost:5001/api/v1/orchestrations/order-123/raiseevent/ApprovalReceived" \
  -H "Content-Type: application/json" -d '{"approved":true,"approvedBy":"user-456"}'

# Purge
curl -X DELETE "https://localhost:5001/api/v1/orchestrations/order-123"

# Список с фильтром
curl -X GET "https://localhost:5001/api/v1/orchestrations?taskName=MyProcess&status=Completed"

# BPMN-диаграмма
curl -X GET "https://localhost:5001/api/v1/orchestrations/MyProcess/bpmn"
```

## Веб-интерфейс (Admin UI)

Стартовая страница: `Abdt.LightBpm`. Предусловие: процесс задеплоен.

### Возможности

- Запуск задеплоенного процесса оркестрации
- Мониторинг истории выполнения процессов

### Запуск процесса

Кнопка «Запустить» -> экран с полями:

| Поле | Описание | Обязательность |
|------|----------|----------------|
| Name | Имя процесса (дублирует `processKey`) | Да |
| Version | Версия процесса | Нет |
| Instance id | ID экземпляра | Нет |
| Input | JSON: `{"processKey":"Имя","variables":{"Var":{"value":"Val"}}}` | Да (`processKey`) |
| Add tag | Ключ-значение | Нет |
| Create | Запускает процесс | Кнопка |
| Reset | Очищает поля | Кнопка |

### Список процессов

| Поле | Описание |
|------|----------|
| InstanceId | ID процесса (генерируется системой, можно задать) |
| ExecutionId | ID запуска (для корреляции логов) |
| Name | Имя процесса (`processKey`) |
| Status | Статус (см. ниже) |
| CreatedTime | Дата запуска |
| LastUpdatedTime | Дата последних изменений |
| Tags | Тэги |

**Статусы процесса:** `Pending` (ожидающий), `Running` (в исполнении), `Completed` (завершён), `ContinuedAsNew` (продолжен как новый), `Failed` (с ошибкой), `Canceled` (завершён), `Terminated` (принудительно завершён).

**Фильтры поиска:** InstanceId, Name, Created Time From/To, Status, Include previous executions, Add tag. Автообновление: 5/10/20/30 сек.

### Детали процесса

| Вкладка | Описание |
|---------|----------|
| **State** | InstanceId, ExecutionId, Name, Version, Tags, Parent (для subprocess), Status, Custom Status, Created/Completed/Last Updated Time |
| **History** | Graph (график процесса), EventType, Timestamp, Target, Data (JSON) |
| **Raise Event** | Отправка сообщения процессу (Event name + Event data JSON) |
| **Terminate** | Остановка процесса (Reason + Terminate) |
| **Rewind** | Перезапуск процесса (Reason + Rewind) |
| **JSON** | История выполнения в формате JSON |
| **BPMN** | Просмотр диаграммы BPMN и информации о каждом элементе |

## Нефункциональные требования

| Параметр | Значение |
|----------|----------|
| IT-сервис | `Abdt.LightBpm.SampleService.Core` |
| Степень критичности | Office productivity (новый сервис, для тестирования) |
| Ожидаемая нагрузка | 200 операций/мин |
| Макс. время отклика | 1000 ms |
| Удовлетворительное время отклика | 300 ms |
| Масштабируемость | Горизонтальная (требует проверки) |
| Backup | Не требуется |
| Риски | Нет (на данный момент) |

**Высоконагруженные сценарии (для нагрузочного тестирования):**

1. `POST /api/{schemeKey}/startProcess` — запуск процесса (имя: Kata)
2. `POST /api/{processId}/triggerMessage/ReservationWaiting` — отправка сообщения через секунду

## Связанные страницы

- [[entities/abdt-lightbpm]] — обзор, конфигурация, FAQ
- [[entities/abdt-lightbpm-handlers]] — хендлеры, лучшие практики
- [[entities/abdt-lightbpm-bpmn]] — BPMN-элементы
