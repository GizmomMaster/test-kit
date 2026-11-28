---
type: entity
title: .NET
description: TargetFramework, LangVersion, фичи C# 12-14. ABDT ServiceTemplate на .NET 10 / C# 14.
tags: [dotnet, net-10, csharp-12, csharp-14, target-framework, options-validation]
updated: 2026-09-24
sources:
  - topics/language.md
  - topics/workflow.md
  - https://learn.microsoft.com/dotnet/api/microsoft.extensions.dependencyinjection.optionsservicecollectionextensions.addoptionswithvalidateonstart
---

# .NET

ABDT ServiceTemplate использует `.NET 10` с `LangVersion 14` (C# 14).

## Стандартные свойства (Directory.Build.props)

```xml
<TargetFramework>net10.0</TargetFramework>
<LangVersion>14</LangVersion>
<GenerateDocumentationFile>true</GenerateDocumentationFile>
<TreatWarningsAsErrors>true</TreatWarningsAsErrors>
<CodeAnalysisTreatWarningsAsErrors>true</CodeAnalysisTreatWarningsAsErrors>
<EnforceCodeStyleInBuild>true</EnforceCodeStyleInBuild>
<EnableNETAnalyzers>true</EnableNETAnalyzers>
<ImplicitUsings>enable</ImplicitUsings>
<InvariantGlobalization>false</InvariantGlobalization>
```

## Фичи C# 12+ (стандарт для .NET 8+)

| Фича | C# | Пример |
|------|----|--------|
| Primary constructors | 12 | `class Foo(string bar) { }` |
| Collection expressions | 12 | `var list = [1, 2, 3];` |
| Raw string literals | 11 | `var sql = """SELECT ..."""` |
| Required members | 11 | `public required string Name { get; init; }` |
| File-scoped namespaces | 10 | `namespace Foo;` |

## C# 14 (.NET 10)

- Extension everything: `extension(T this) { public void Method() { } }`
- with expressions для классов
- Применять **только** если проект явно на .NET 10 + `LangVersion 14`

## Валидация options при старте (ValidateOnStart)

`services.AddOptionsWithValidateOnStart<TOptions>()` — стандартный API `Microsoft.Extensions.DependencyInjection` (сборка `Microsoft.Extensions.Options`): регистрирует options + вызывает `ValidateOnStart` — валидация (`IValidateOptions<TOptions>`) выполняется при старте хоста, а не при первом обращении. В ABDT-Entry-классах используется повсеместно (`AddOptionsWithValidateOnStart<WikiOptions>` и т.п.) — при интеграционных тестах валидация срабатывает на старте тест-хоста, неконфигурация падает при запуске, не при первом обращении к опциям.

См. также: [[entities/abdt-packages]], [[topics/language.md]], [[topics/workflow.md]]
