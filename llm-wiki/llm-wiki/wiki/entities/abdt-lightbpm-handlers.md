---
type: entity
title: LightBPM — хендлеры и лучшие практики
description: Детализация Abdt.LightBpm — ITaskHandler, ITaskHandleContext, HandleResult, ErrorLevel, примеры handler-ов и лучшие практики (идемпотентность, BusinessKey, логирование, валидация, тестирование, переменные).
tags: [abdt, lightbpm, handler, task-handler, best-practices, idempotency]
updated: 2026-11-04
sources:
  - https://kb.akbars.ru/x/qCMpG (Confluence, "Abdt.LightBpm Development Guide", pageId=405349288)
  - https://gitlab.akbars.tech/livebpm/abdt.lightbpm (GitLab, branch=dev)
---

# LightBPM — хендлеры и лучшие практики

> Детализация [[entities/abdt-lightbpm]]: написание обработчиков External Task и лучшие
> практики. BPMN-элементы — [[entities/abdt-lightbpm-bpmn]]; регистрация и запуск —
> [[entities/abdt-lightbpm]] / [[entities/abdt-lightbpm-management]].

## ITaskHandler

Обработка External Task осуществляется через реализацию интерфейса `ITaskHandler` (упрощённая версия для простых кейсов).

```csharp
/// <summary>
/// Lean-Интерфейс исполнителя задачи, упрощенная версия. Для простых кейсов, когда нет желания
/// покрывать тестами сам handler (т.к. например есть функциональные тесты процесса целиком).
/// Вне процесса (т.е. без мокирования TaskHandleContext) уже не запустить handler.
/// </summary>
[UsedImplicitly]
[PublicAPI]
public interface ITaskHandler
{
    Task<HandleResult> Handle(ITaskHandleContext context, CancellationToken cancellationToken = default);
}
```

### ITaskHandleContext

| Свойство | Описание | Статус |
|----------|----------|--------|
| `TopicName` | Имя topic из BPMN-диаграммы | active |
| `Variables` | Переменные процесса | active |
| `DocumentId` | ID документа | active |
| `ProcessId` | ID процесса | active |
| `BusinessKey` | Бизнес-ключ | active |
| `Document` | Исходный документ | active |
| ~~`LoopCounter`~~ | Индекс цикла (для Multiple Instance) | не используется |
| ~~`RetryIndex`~~ | Индекс попытки (для retry) | не используется |
| ~~`IsRetry`~~ | Признак повтора | не используется |
| ~~`Payload`~~ | Дополнительные данные | не используется |

### HandleResult

```csharp
// Успешный результат
return Task.FromResult(new HandleResult().Success());

// Результат с переменными
var vars = new[] { ("Output", "value") };
return Task.FromResult(new HandleResult(vars));

// Результат с request/response
var result = new HandleResult(request: new { }, response: new { }, vars);
return Task.FromResult(result.Success());

// Ошибочный результат
return Task.FromResult(new HandleResult().Error(
    errorCode: 1001,
    errorMessage: "Invalid input",
    errorLevel: ErrorLevel.Error
));
```

### ErrorLevel

| Значение | Описание |
|----------|----------|
| `Error` | Ошибка с возможностью повтора |
| `FatalError` | Критическая ошибка, завершает процесс |
| `NoError` | Нет ошибки (по умолчанию) |

## Примеры Handler-ов

**Простой handler:**
```csharp
[PublicAPI]
public class ReservationRequestHandler : ITaskHandler
{
    public Task<HandleResult> Handle(ITaskHandleContext context, CancellationToken cancellationToken = default)
    {
        var vars = new[] { ("Reserved", true.ToString()) };
        return Task.FromResult(new HandleResult(vars));
    }
}
```

**Handler с логированием:**
```csharp
[PublicAPI]
public class ManufacturingHandler : ITaskHandler
{
    private readonly ILogger<ManufacturingHandler> _logger;

    public ManufacturingHandler(ILogger<ManufacturingHandler> logger) => _logger = logger;

    public async Task<HandleResult> Handle(ITaskHandleContext context, CancellationToken cancellationToken = default)
    {
        _logger.LogInformation("Executing Manufacturing handler");
        await Task.Delay(100, cancellationToken);
        var shipment = new Shipment(Guid.NewGuid(), 30);
        var vars = new[] { ("Shipment", shipment.ToJson()) };
        return new HandleResult(vars);
    }

    private record Shipment(Guid OrderId, int Count);
}
```

**Handler с обработкой ошибок:**
```csharp
[PublicAPI]
public class ShipmentRequestHandler : ITaskHandler
{
    private readonly ILogger<ShipmentRequestHandler> _logger;

    public ShipmentRequestHandler(ILogger<ShipmentRequestHandler> logger) => _logger = logger;

    public async Task<HandleResult> Handle(ITaskHandleContext context, CancellationToken cancellationToken = default)
    {
        try
        {
            var response = await CallExternalService(cancellationToken);
            if (response.IsSuccess)
                return new HandleResult(response).Success();
            return new HandleResult(response).Error(500, "External service returned error", ErrorLevel.Error);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Error in ShipmentRequestHandler");
            return new HandleResult().Error(500, ex.Message, ErrorLevel.FatalError);
        }
    }

    private async Task<ShipmentResponse> CallExternalService(CancellationToken ct)
    {
        await Task.Delay(100, ct);
        return new ShipmentResponse(true);
    }

    private record ShipmentResponse(bool IsSuccess);
}
```

## Лучшие практики

### 1. Идемпотентность Handler-ов

Handler-ы должны быть идемпотентными — повторный вызов с теми же данными должен давать тот же результат.

```csharp
public async Task<HandleResult> Handle(ITaskHandleContext context, CancellationToken ct = default)
{
    var orderId = context.BusinessKey;
    if (await IsAlreadyReserved(orderId, ct))
        return new HandleResult().Success();
    await Reserve(orderId, ct);
    return new HandleResult().Success();
}
```

### 2. Использование BusinessKey

Всегда используйте `BusinessKey` для идентификации процессов в бизнес-контексте:

```csharp
var document = new DocumentInfo(orderId, orderId); // documentId = businessKey = orderId
```

### 3. Логирование

Логируйте важные события и ошибки:

```csharp
public async Task<HandleResult> Handle(ITaskHandleContext context, CancellationToken ct = default)
{
    _logger.LogInformation("Starting MyTaskHandler for process {ProcessId}", context.ProcessId);
    try
    {
        await DoWork(ct);
        _logger.LogInformation("Completed MyTaskHandler for process {ProcessId}", context.ProcessId);
        return new HandleResult().Success();
    }
    catch (Exception ex)
    {
        _logger.LogError(ex, "Error in MyTaskHandler for process {ProcessId}", context.ProcessId);
        throw;
    }
}
```

### 4. Валидация входных данных

```csharp
public Task<HandleResult> Handle(ITaskHandleContext context, CancellationToken ct = default)
{
    var amount = context.Variables.GetVariableValue<decimal>("Amount");
    if (amount <= 0)
        return Task.FromResult(new HandleResult().Error(400, "Amount must be greater than 0", ErrorLevel.FatalError));
    return Task.FromResult(new HandleResult().Success());
}
```

### 5. Тестирование

```csharp
public class MyTaskHandlerTests
{
    [Fact]
    public async Task Handle_ShouldReturnSuccess_WhenInputIsValid()
    {
        var handler = new MyTaskHandler();
        var context = new TaskHandlerContext
        {
            TopicName = "MyTask",
            Variables = new Dictionary<string, VariableValue> { ["Input"] = new VariableValue("valid") }
        };
        var result = await handler.Handle(context);
        Assert.True(result.IsSuccessful);
    }
}
```

### 6. Использование переменных

Передавайте данные между задачами через переменные. Старайтесь не использовать большой объём данных — это может сказаться на производительности.

```csharp
// В handler-е
var vars = new[] { ("OrderId", orderId), ("Amount", amount.ToString()), ("Currency", "USD") };
return new HandleResult(vars);

// В следующей задаче
var orderId = context.Variables.GetVariableValue<string>("OrderId");
var amount = context.Variables.GetVariableValue<decimal>("Amount");
```

### 7. Обработка таймаутов

Используйте timer boundary events — XML-пример см. [[entities/abdt-lightbpm-bpmn]] (Timer Boundary Event).

### 8. Мониторинг

Используйте веб-интерфейс ([[entities/abdt-lightbpm-management]]) для мониторинга процессов.

## Связанные страницы

- [[entities/abdt-lightbpm]] — обзор, конфигурация, регистрация handler-а
- [[entities/abdt-lightbpm-bpmn]] — BPMN-элементы (topic serviceTask)
- [[entities/abdt-lightbpm-management]] — запуск процесса, сообщения, Management API
