---
type: topic
title: Endpoints, DTO и валидация
description: EndpointBase, ValidationFilter, FluentValidation, OpenApi, API Versioning
tags: [endpoints, dto, validation, fluentvalidation, openapi, api-versioning, odata]
updated: 2026-08-14
sources: []
---

# 08 — Endpoints, DTO и валидация

При добавлении endpoint-ов не генерируй автоматически DTO, validators и mapping-extensions, если проект так не устроен.

Добавляй их только если:
- это уже принято в проекте
- endpoint не тривиален
- это реально улучшает читаемость, тестируемость и поддержку

## Endpoint Discovery (сканирование сборок)

Если проект использует автоматическое обнаружение endpoint'ов (через Scrutor или аналог):

- Каждый endpoint реализует `IEndpoint` (обычно через `EndpointBase`)
- Регистрация: `.FromAssemblies(...).AddClasses(c => c.AssignableTo<IEndpoint>()).AsImplementedInterfaces()`
- Endpoint автоматически маппится — не нужно регистрировать вручную

```csharp
public abstract class EndpointBase : IEndpoint {
    protected abstract string Name { get; }
    protected abstract RouteHandlerBuilder MapEndpointCore(IEndpointRouteBuilder app);
}
```

## Validation как Endpoint Filter

Если проект использует FluentValidation с endpoint filter:

```csharp
public class ValidationFilter<T>(IValidator<T> validator) : IEndpointFilter {
    public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext ctx, EndpointFilterDelegate next) {
        var result = await validator.ValidateAsync(model);
        return !result.IsValid ? TypedResults.ValidationProblem(result.ToDictionary()) : await next(ctx);
    }
}
```

Применяется через `.AddEndpointFilter<ValidationFilter<TRequest>>()` на route handler.

## FluentValidation правила

- `WithMessage()` обязательна для каждого правила
- Вложенные валидаторы через `SetValidator()`
- `internal sealed` классы валидаторов
- Автоматическая регистрация через `AddValidatorsFromAssemblyContaining<TMarker>()`

## TypedResults

Используй `TypedResults` для возврата результатов:

```csharp
private static async Task<Results<Ok<Response>, ValidationProblem>> Handle(...) {
    return TypedResults.Ok(new Response(id));
}
```

## OpenApi / Swagger

Если проект использует `Microsoft.AspNetCore.OpenApi` (не SwaggerGen):

```csharp
serviceCollection.AddOpenApi();
app.MapOpenApi().WithDocumentPerVersion().CacheOutput("OpenApi");
```

Не добавляй `Swashbuckle/SwaggerGen` если проект уже использует `Microsoft.AspNetCore.OpenApi`.

## API Versioning (Asp.Versioning)

Если проект использует `Asp.Versioning.Http`:

- Версия указывается через `ApiVersionAttribute` или маршрут `/api/v{version:apiVersion}`
- OpenApi генерирует документацию по версиям: `WithDocumentPerVersion()`
- UI — через `Swashbuckle.AspNetCore.SwaggerUI` с версионированием

```csharp
// Регистрация
services.AddApiVersioning(options => {
    options.DefaultApiVersion = new ApiVersion(1);
    options.AssumeDefaultVersionWhenUnspecified = true;
    options.ReportApiVersions = true;
});
services.AddVersionedApiExplorer();

// Маппинг
app.MapEndpoints().WithApiVersioning();
app.MapSwagger().WithDocumentsPerApiVersion().CacheOutput("Swagger");
```

Не смешивай версионирование в URL и в заголовках — используй один подход consistently.

## Коллекции и OData-параметры запроса

Для list-эндпоинтов (коллекций) соблюдай корпоративные правила REST/OData: параметры `filter`/`orderby`/`skip`/`top`/`maxpagesize`/`select`/`expand` **без префикса `$`**, ответ с `hasNextPage`. Подробные правила — в [[topics/rest-api]] (секция «Коллекции и параметры запроса»). Реализация в шаблоне — через `IQueryRepository.QueryWithOData` + `ODataBuilder` (см. [[topics/database]]).

