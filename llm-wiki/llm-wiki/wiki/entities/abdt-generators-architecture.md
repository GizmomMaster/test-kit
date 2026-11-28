---
type: entity
title: Generators — архитектура и контракт генерации
description: Детализация Abdt.Infrastructure.Generators — устройство HttpClientGenerator (Microsoft.OpenApi+Scriban), NSwag-генератор, контракт генерируемого кода, тестовая инфраструктура, CI/CD, packable-нюансы.
tags: [abdt, source-generator, roslyn, scriban, nswag, code-generation, testing, packaging]
updated: 2026-11-04
sources:
  - gitlab.akbars.tech/sharedprojects/Abdt.Infrastructure.Generators (branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.HttpClientGenerator/HttpClientGenerator.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/SourceGenerationHelper.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/OpenApiGenerators/ClientGenerator.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/OpenApiGenerators/ContractGenerator.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/Helpers/OpenApiExtensions.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/Helpers/ClientGeneratorsHelper.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/Helpers/StringExtensions.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/Helpers/TemplateExtensions.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/Helpers/ValidationRuleSetBuilder.cs
  - src/Abdt.Infrastructure.HttpClientGenerator/Templates/HttpClientTemplate.scriban
  - src/Abdt.Infrastructure.HttpClientGenerator/OpenApiGenerators/Models/Model.cs
  - src/Abdt.Infrastructure.NSwagClientGenerator/HttpClientGenerator.cs
  - test/Abdt.Infrastructure.HttpClientGenerator.Tests/Helpers/GeneratorRunner.cs
  - .gitlab-ci.yml
---

# Generators — архитектура и контракт генерации

> Детализация [[entities/abdt-generators]] для сопровождения и ревью сгенерированного кода:
> устройство генераторов, шаблоны, правила именования и HTTP-вызовов, тестовая инфраструктура,
> упаковка. Подключение и опции — на родительской странице.

## Архитектура генератора (HttpClientGenerator)

Поток генерации (всё в `HttpClientGenerator.Initialize`):

1. **Опции** читаются из `build_property.*` через `AnalyzerConfigOptionsProvider` (`GeneratorOptions`).
2. **Фильтрация** `AdditionalTextsProvider` по расширению `.openapi`.
3. **`GenerateCode`** — для каждого файла: вычисляет namespace и имя класса клиента из пути относительно `projectdir` + `rootnamespace`, парсит OpenAPI через `OpenApiDocument.Parse` (из `Microsoft.OpenApi.Reader`), затем запускает два генератора:
   - **`ContractGenerator`** — обходит `components/schemas`, эмитит модели (record) и enum через `ModelTemplate.scriban`. Пропускает примитивы/массивы/словари (`IsModelSchema`), объединяет свойства из `allOf`.
   - **`ClientGenerator`** — обходит `paths` → операции, эмитит интерфейс (`IHttpClientTemplate.scriban`) и реализацию клиента (`HttpClientTemplate.scriban`). Form-модели генерирует отдельным проходом через `ContractGenerator.ExecuteFromModel`.

### Ключевые типы

| Тип | Назначение |
|-----|-----------|
| `HttpClientGenerator` | `IIncrementalGenerator` — точка входа. Фильтрация `.openapi`, options, namespace/class resolution, orchestration Contract+Client. |
| `GeneratorOptions` | Record: `UseFilePrefix`, `DateTimeType`, `UseJsonPropertyName`, `DisableSchemaKeyValidation`. |
| `ContractGenerator` | Модели/контракты из `components/schemas`. Record/enum, `allOf`-объединение, usings по `$ref`. |
| `ClientGenerator` | Интерфейс + реализация клиента из `paths`. Form-data, query-string, path-params. |
| `OpenApiExtensions` | `ToCsharpType` (маппинг схем OpenAPI → C#-типы), `IsNullable` (3.0 `nullable` + 3.1 `null`), `IsModelSchema`, `GetModelNamespace` (разрешение using-ов по `$ref`). |
| `ClientGeneratorsHelper` | `GenerateMethodName` (имя C#-метода из path/HTTP-метода при отсутствии `operationId`), `ExtractParameters`/`ExtractRequestBodyType`/`ExtractResponseType`, построение query-string. |
| `StringExtensions` | `ToValidVariableName` (зарезервированные слова → суффикс `_`, дженерики `Foo<T>` → `FooOfT`, массивы `T[]` → `TArray`), `ToPascalCase`, `ExtractNamespace`, `ToXmlSummary`. |
| `TemplateExtensions` | Загрузка Scriban-шаблонов из embedded-ресурсов с кэшированием (`ConcurrentDictionary`) — парсинг hot-path. |
| `ValidationRuleSetBuilder` | Построение `ValidationRuleSet` (дефолтный минус `KeyMustBeRegularExpression`). Статический кэш. |
| `DiagnosticDescriptors` | Единая таблица диагностик `ID001`/`ID003`/`ID004`/`ID006`/`ID007`/`ID008`. |
| `SourceGenerationHelper` | `FirstCharToUpper`, `GetRootDirectory`, `GetRootNameSpace` (через `build_property.projectdir`/`rootnamespace`). |

### Шаблоны (Scriban, embedded resources)

| Шаблон | Назначение |
|--------|-----------|
| `HttpClientTemplate.scriban` | Реализация клиента: `HttpClient`, `JsonSerializerOptions` (`JsonSerializerDefaults.Web` + `JsonStringEnumConverter`), `ILogger`, HTTP-вызовы, error handling. |
| `IHttpClientTemplate.scriban` | Интерфейс `I{SystemName}`. |
| `ModelTemplate.scriban` | Модели (record) и enum с `[JsonPropertyName]`, `[EnumMember]`, XML-summary. |

Шаблоны рендерятся через `Template.Render(model, member => member.Name)`.

### Модели для шаблонов

| Тип | Назначение |
|-----|-----------|
| `Model` | Record: `ServiceName`, `ClassDescription`, `IsEnum`, `EnumValues`, `ClassName`, `Usings`, `Properties`, `UseJsonPropertyName`. |
| `Properties` | Record: `Name` (PascalCase), `Type` (C#), `Description` (XML), `FieldName` (оригинал). `SerializedName`/`JsonPropertyName` — для form-data и JSON. |
| `EnumValue` | Record: `Original` (из OpenAPI, для `[EnumMember(Value)]`), `Name` (нормализованное C#-имя). |

## Контракт генерируемого кода

- **Имя C#-метода**: `operationId?.FirstCharToUpper()` (если задан), иначе `GenerateMethodName` — префикс по HTTP-методу (`GET` с 1 path/query-параметром → `Get`, с другим числом → `List`; `POST` → `Create`; `PUT` → `Update`; `PATCH` → `Patch`; `DELETE` → `Delete`; при наличии `:` в path — `Do`) + сегменты пути в PascalCase (префикс `api/v{version}` отбрасывается).
- **HTTP-вызовы**: `GET`/`DELETE` → `GetAsync`/`DeleteAsync`; `POST`/`PUT`/`PATCH` с телом → `*AsJsonAsync<T>`; без тела → `*Async(url, null, token)`.
- Все async-методы принимают `CancellationToken cancellationToken = default`.
- Query-параметры URL-кодируются через `Uri.EscapeDataString`; optional-параметры — nullable в сигнатуре и nullable-проверки в query-string (массивы — `!= null && .Any()`).
- Имена path-параметров заменяются на валидные C#-идентификаторы в интерполяции пути.
- `[Obsolete]` для `deprecated`-операций.
- `multipart/form-data` → `MultipartFormDataContent` с оригинальными именами полей (`SerializedName`) и PascalCase-свойствами модели; form-модель сериализуется **не как JSON** (`[JsonPropertyName]` не генерируется). `application/octet-stream` **не** относится к form-операциям — идёт как обычное тело.
- Nullable (`nullable: true` в 3.0 или `type` с `null` в 3.1) → `?`.
- Неуспешные статусы: для `application/problem+json` — `HttpRequestException` с телом; иначе `EnsureSuccessStatusCode`.
- .NET-имена схем от Swashbuckle (`System.String`, `System.Guid` и т.п.) маппятся на встроенные типы, а не на классы-обёртки (иначе `SomeServiceClient.System` затеняет глобальный `System`).
- Generic-имена (`List<T>`, `Nullable<T>`, `IDictionary<K,V>`, `T[]`) как ключи `components/schemas` не проходят валидацию OpenAPI по регулярному выражению → `ID007`; отключается опцией `DisableSchemaKeyValidation`.
- Обобщённые имена схем вида `PaginateList<T>` преобразуются в `PaginateListOfT`.

## NSwag-генератор (внутренности)

Использует `CSharpClientGenerator` из NSwag с настройками:
- `Record` class style, `SystemTextJson`, `GenerateClientInterfaces`, `UseBaseUrl=false`.
- Исключаются заголовки `X-Request-Id`/`X-Operation-Id`/`X-Origin` (`ExcludedParameterNames`).
- `SingleClientFromOperationIdOperationNameGenerator`.
- Парсинг через `OpenApiDocument.FromFileAsync` (асинхронный — вызов обёрнут в `Task.Run(...).Result`).
- Поддержка YAML через `Microsoft.OpenApi.YamlReader` + `SharpYaml`.

## Тестовая инфраструктура

`test/Abdt.Infrastructure.HttpClientGenerator.Tests/Helpers/GeneratorRunner.cs` — ядро тестов: запускает `HttpClientGenerator` через `CSharpGeneratorDriver` с in-memory `AdditionalText` и `TestAnalyzerConfigOptionsProvider`, возвращает сгенерированные источники + диагностики.

- `CompileGenerated` — компилирует результат через `CSharpCompilation` и возвращает диагностику; тесты ассертят отсутствие `DiagnosticSeverity.Error` (ловят некомпилируемый C#).
- `CompileAndLoad` — round-trip тесты сериализации (сборка грузится in-memory, проверяется wire-формат enum/моделей через `JsonSerializer`).
- `GeneratorRunner` использует динамический `projectDir` рядом с тестовой сборкой (`AppContext.BaseDirectory/TestProject`); спецификация кладётся в `{projectDir}/Clients/{fileName}`, поэтому namespace по умолчанию `TestClient.Clients`.
- Ссылки на сборки для компиляции сгенерированного кода собираются вручную (BCL + System.Net.Http + AspNetCore `IFormFile`/`FileExtensionContentTypeProvider` + `ILogger` + `System.Text.Json`).

### Фикстуры (19 OpenAPI-спецификаций)

`Fixtures/*.openapi`: Simple, Dictionary, EdgeCases, EnumIdentifiers, FloatFormat, FormData, GenericSchemaKeys, InvalidSpec, NestedNamespaces, NullableFile, OctetStream, OneOf, OpenApi31, OptionalQuery, ReservedAndDeprecated, Responses, SameNestedNamespace, Types, AllOf.

### Тестовые наборы

`GeneratedCodeCompilationTests` (параметризован списком фикстур `CompilableFixtures`), `HttpClientGeneratorTests`, `GeneratorOptionsTests`, `CriticalBugsTests`, `EdgeCaseBugsTests`, `ExtendedCoverageTests`, `SerializationTests`, `OpenApi31Tests`, `DictionaryTests`, `NullableFileTests`, `ProbeOutputTest`, `StringExtensionsTests`, `FirstCharToUpperTests`.

```bash
# Все тесты
dotnet test test/Abdt.Infrastructure.HttpClientGenerator.Tests/Abdt.Infrastructure.HttpClientGenerator.Tests.csproj

# Один тест / класс / по фильтру
dotnet test test/Abdt.Infrastructure.HttpClientGenerator.Tests/Abdt.Infrastructure.HttpClientGenerator.Tests.csproj --filter "FullyQualifiedName~GeneratedCodeCompilationTests"

# Запуск тестового приложения (Swagger UI)
dotnet run --project src/Abdt.Infrastructure.HttpClientGenerator.TestApp
```

## CI/CD

`.gitlab-ci.yml` подключает корпоративные шаблоны:

```yaml
include:
  - project: 'cicd/gitlabci-templates'
    ref: master
    file:
      - common/common.yaml
      - common/rules.yaml
      - build/build-nuget.yaml
      - tests/dotnet-unittest.yaml
      - checks/appsec.yaml
variables:
  dotNET_VERSION: '10.0'
  PUSH_COMMON_NUGET_ENABLED: true
```

`GeneratePackageOnBuild=true` — `.nupkg` генерируется при сборке. Версия в `<Version>` csproj.

## Packable-нюансы

Генератор — analyzer-пакет (`PackageType=Analyzer`), без `lib/ref` для netstandard2.0 (подавлено `NU5128`). Зависимости генератора (`Microsoft.OpenApi` 3.9.0, `SharpYaml` 3.13.0) упаковываются вручную в `analyzers/dotnet/cs` через `<None Include="$(PKG...)">` + таргет `GetDependencyTargetPaths`. При добавлении новой зависимости генератора её нужно явно добавить в оба места (pack + `GetDependencyTargetPaths`), иначе она не попадёт в пакет/не разрешится у потребителя.

- `Scriban` 7.2.6 — через `IncludeAssets="Build"` (source-embedding).
- `PolySharp` 1.16.0 — полифил атрибутов для встраивания исходников Scriban в netstandard2.0.

## Грабли (сопровождение)

- **netstandard2.0 полифилы** — нет `Path.TrimEndingDirectorySeparator`, range-операторов; используются `Substring` и ручная обрезка.
- **Зависимости в pack** — новые зависимости генератора нужно добавлять в `pack` (None Include) и `GetDependencyTargetPaths` (TargetPathWithTargetPlatformMoniker), иначе NU1504/CS0012 у потребителя.

## Связанные страницы

- [[entities/abdt-generators]] — подключение, опции, диагностики
- [[entities/gitlabci-templates]] — CI-шаблоны
