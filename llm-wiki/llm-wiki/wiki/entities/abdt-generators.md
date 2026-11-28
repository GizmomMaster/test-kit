---
type: entity
title: Generators — Abdt.Infrastructure.Generators
description: Source-генераторы Roslyn (IIncrementalGenerator) для генерации HTTP-клиентов и контрактов из OpenAPI (*.openapi как AdditionalFiles) — подключение, опции, диагностики; внутренности — abdt-generators-architecture.
tags: [abdt, source-generator, roslyn, openapi, http-client, scriban, nswag, code-generation]
updated: 2026-11-04
sources:
  - gitlab.akbars.tech/sharedprojects/Abdt.Infrastructure.Generators (branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.HttpClientGenerator/GeneratorOptions.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/DiagnosticDescriptors.cs
  - src/Abdt.Infrastructure.NSwagClientGenerator/GeneratorOptions.cs
  - README.md
  - CLAUDE.md
  - topics/abdt.md
  - entities/abdt-packages.md
---

# Generators — Abdt.Infrastructure.Generators

Source-генераторы Roslyn (`IIncrementalGenerator`) для генерации HTTP-клиентов и контрактов из спецификаций OpenAPI. Файлы `*.openapi` подключаются в проект-потребитель как `AdditionalFiles`; генератор читает их на этапе компиляции и эмитит C#-код. Два движка: **HttpClientGenerator** (Microsoft.OpenApi + Scriban) и **NSwagClientGenerator** (NSwag). Устройство генераторов, контракт генерируемого кода и тестовая инфраструктура — [[entities/abdt-generators-architecture]].

Репозиторий: `gitlab.akbars.tech/sharedprojects/Abdt.Infrastructure.Generators` (branch=`master`), доступ — skill `abdt-gitlab` (read-only).

## Пакеты

| Пакет | Версия | TFM | Назначение |
|-------|--------|-----|-----------|
| `Abdt.Infrastructure.HttpClientGenerator` | 1.0.1 | netstandard2.0 | Source-генератор HTTP-клиента из OpenAPI (Microsoft.OpenApi 3.9.0 + Scriban 7.2.6). Analyzer-пакет. |
| `Abdt.Infrastructure.NSwagClientGenerator` | 1.0.4 | netstandard2.0 | Source-генератор клиента на базе NSwag 14.7.1. Analyzer-пакет. |

> **NSwag-генератор вынесен из scope текущей работы** (см. `CLAUDE.md`) — не модифицировать без явного задания.

## Состав решения

`Abdt.Infrastructure.HttpClientGenerator` и `Abdt.Infrastructure.NSwagClientGenerator` (netstandard2.0, packable analyzer-пакеты), `Abdt.Infrastructure.HttpClientGenerator.TestApp` (net10.0, тестовое ASP.NET Core-приложение с примером подключения + Swagger), `Abdt.Infrastructure.HttpClientGenerator.Tests` (net10.0, xUnit: запуск генератора in-memory + компиляция сгенерированного кода).

> Генераторы нацелены на `netstandard2.0` (требование Roslyn-analyzer), поэтому в коде встречаются ручные полифилы; C# `LangVersion` 12 в генераторах, 14 — в TestApp/Tests.

## Как использовать

1. Добавьте пакет `Abdt.Infrastructure.HttpClientGenerator` в проект.
2. В отдельную директорию проекта (например `Clients`) добавьте файлы спецификации, скачанные из Swagger нужного сервиса.
3. Имя файла должно соответствовать имени сервиса (например `SomeService`).
4. Расширение файла должно быть `.openapi` (например `SomeService.openapi`).
5. Файл должен быть добавлен в проект как `AdditionalFiles`.

Будут сгенерированы:
- интерфейс `I{ИмяФайла}Client` и его реализация `{ИмяФайла}Client` (в namespace `{ИмяФайла}Client.Client`);
- модели/контракты из `components/schemas` (в namespace `{ИмяФайла}Client` и подпространствах по префиксу имени схемы).

### Регистрация клиента в DI

```csharp
// Program.cs
builder.Services.AddHttpClient<ISomeServiceClient, SomeServiceClient.Client.SomeServiceClient>(client =>
{
    client.BaseAddress = new Uri("http://localhost:3000");
});
```

## Опции генератора (build_property)

Объявляются в `.csproj`-потребителе через `<CompilerVisibleProperty>`.

### Abdt.Infrastructure.HttpClientGenerator

| Свойство | Назначение | По умолчанию |
|----------|-----------|--------------|
| `UseFilePrefix` | Префикс имени сервиса для файлов моделей (`enable`/`true`/`enabled`) | `false` |
| `DateTimeType` | Тип для `date-time` (`DateTime` / `DateTimeOffset`) | `DateTime` |
| `UseJsonPropertyName` | `[JsonPropertyName]` с оригинальным именем OpenAPI (актуально для не-camelCase API) | `true` |
| `DisableSchemaKeyValidation` | Отключить проверку имён ключей `components/schemas` регулярным выражением `^[a-zA-Z0-9\.\-_]+$` (правило `KeyMustBeRegularExpression`). Для .NET-имён схем от Swashbuckle (`List<T>`, `Nullable<T>`, `IDictionary<K,V>`, `T[]`) даёт ложный `ID007`; генератор корректно их обрабатывает. Точечно убирает правило из `ValidationRuleSet`, остальные валидации сохраняются (`enable`/`true`/`enabled`) | `false` |

Пример настройки в `.csproj`:

```xml
<PropertyGroup>
  <UseFilePrefix>true</UseFilePrefix>
  <DateTimeType>System.DateTimeOffset</DateTimeType>
  <DisableSchemaKeyValidation>true</DisableSchemaKeyValidation>
</PropertyGroup>
<ItemGroup>
  <CompilerVisibleProperty Include="UseFilePrefix" />
  <CompilerVisibleProperty Include="DateTimeType" />
  <CompilerVisibleProperty Include="DisableSchemaKeyValidation" />
</ItemGroup>
```

### Abdt.Infrastructure.NSwagClientGenerator

| Свойство | Назначение | По умолчанию |
|----------|-----------|--------------|
| `DateTimeType` | Тип для `date-time` (`System.DateTime` / `System.DateTimeOffset`) | `System.DateTime` |
| `GenerateOptionalPropertiesAsNullable` | Генерировать опциональные (не required) свойства как допускающие null (`enable`/`true`/`enabled`) | `false` |

## Маппинг типов OpenAPI → C# (`ToCsharpType`)

| OpenAPI | C# |
|---------|-----|
| `string` + `date-time` | `DateTime` (или `DateTimeOffset` по опции) |
| `string` + `date` | `DateTime` |
| `string` + `date-span` | `TimeSpan` |
| `string` + `binary` | `IFormFile` |
| `string` + `uuid` | `Guid` |
| `integer` + `int64` | `long` |
| `integer` | `int` |
| `number` + `float` | `float` |
| `number` + `double` | `double` |
| `number` | `double` |
| `string` | `string` |
| `boolean` | `bool` |
| `array` | `List<T>` |
| `object` + `additionalProperties` | `IDictionary<string, T>` |
| `$ref` на модель | Имя модели (через using) |
| `$ref` на примитив | Встроенный C#-тип |
| fallback | `object` |

## Диагностики

### HttpClientGenerator

| Код | Severity | Описание |
|-----|----------|----------|
| `ID001` | Error | Непредвиденная ошибка генератора |
| `ID003` | Error | Файл спецификации расположен вне каталога проекта |
| `ID004` | Error | Не удалось определить пространство имён |
| `ID006` | Error | Не удалось определить имя класса клиента |
| `ID007` | Warning | Обнаружены ошибки в спецификации OpenApi |
| `ID008` | Error | Не удалось сгенерировать код из спецификации |

### NSwagClientGenerator

> Коды `ID001`–`ID008` выровнены с HttpClientGenerator для консистентности, но **семантика различается**: `ID007` здесь — ошибка генерации (`Error`), а не предупреждение о спецификации; код `ID008` отсутствует.

| Код | Severity | Описание |
|-----|----------|----------|
| `ID001` | Error | Непредвиденная ошибка генератора |
| `ID003` | Error | Файл спецификации расположен вне каталога проекта |
| `ID004` | Error | Не удалось определить пространство имён |
| `ID006` | Error | Не удалось определить имя класса клиента |
| `ID007` | Error | Не удалось сгенерировать код из спецификации |

## Грабли (потребителю)

- **Два генератора, разные семантики ID007** — в `HttpClientGenerator` это `Warning` (ошибки в спецификации), в `NSwagClientGenerator` — `Error` (ошибка генерации). Не путать.
- **NSwag-генератор out of scope** — `CLAUDE.md` явно требует не модифицировать без задания.
- **Ложный ID007 от Swashbuckle** — .NET-имена схем (`List<T>`, `Nullable<T>`, `IDictionary<K,V>`, `T[]`) не проходят regex-валидацию OpenAPI; генератор корректно их обрабатывает — включите `DisableSchemaKeyValidation=true`.
- **Затенение System** — .NET-имена схем от Swashbuckle (`System.String`, `System.Guid`) маппятся на встроенные типы, а не на классы-обёртки; иначе `SomeServiceClient.System` затеняет глобальный `System`.
- **`application/octet-stream`** — не относится к form-операциям; идёт как обычное тело запроса (RequestBodyType).

## История версий (ключевые)

| Пакет | Версия | Изменения |
|-------|--------|----------|
| HttpClientGenerator | **1.0.1** | Текущая. Microsoft.OpenApi 3.9.0, Scriban 7.2.6, PolySharp 1.16.0. |
| NSwagClientGenerator | **1.0.4** | Текущая. NSwag 14.7.1, `GenerateOptionalPropertiesAsNullable`. |
| NSwagClientGenerator | 1.0.3-rc1 → 1.0.3 | Добавлен конфиг `GenerateOptionalPropertiesAsNullable`. |

## Связанные страницы

- [[entities/abdt-generators-architecture]] — устройство генераторов, Scriban-шаблоны, контракт генерируемого кода, тестовая инфраструктура, packable-нюансы
- [[entities/abdt-packages]] — ABDT домены (hub)
- [[topics/abdt]] — ABDT-специфика: Quality Gates, CI/CD, NuGet, GitLab
- [[concepts/openapi]] — Microsoft.AspNetCore.OpenApi (генерация OpenAPI-спецификации)
- [[entities/asp-versioning]] — Asp.Versioning (API versioning, используется в TestApp)
