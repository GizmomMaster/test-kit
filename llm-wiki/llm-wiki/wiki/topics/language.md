---
type: topic
title: Язык и инструменты
description: Версии C#/.NET, фичи C# 12-14, MCP microsoft-learn
tags: [csharp, language, mcp, csharp-12, csharp-14]
updated: 2026-11-13
sources: []
---

# 01 — Язык и инструменты

## Версии и фичи

Используй возможности той версии C# / .NET, которую реально использует проект.

**Целевой стек нового сервиса**: `net10.0` + `LangVersion 14` (C# 14) — актуальная LTS-линия экосистемы (ABDT ServiceTemplate). Для существующих проектов версию всегда брать из файлов проекта, а не предполагать.

### Современные фичи (C# 12+)

Следующие фичи считаются стандартными и применяются если проект на .NET 8+:

| Фича | C# | Пример |
|------|----|--------|
| Primary constructors (classes) | 12 | `class Foo(string bar) { string Bar = bar; }` |
| Collection expressions | 12 | `var list = [1, 2, 3];` |
| Raw string literals | 11 | `var sql = """SELECT * FROM ...""";` |
| Default lambda parameters | 12 | `Func<int, int> f = (x = 1) => x;` |
| Inline arrays | 12 | `[InlineArray(4)] struct FourBytes { private byte _element0; }` |
| List patterns | 12 | `if (coll is [1, 2, ..]) { }` |
| Using declarations | 8 | `using var stream = ...;` |
| File-scoped namespaces | 10 | `namespace Foo;` |
| Required members | 11 | `public required string Name { get; init; }` |
| Null-forgiving в pattern matching | 12 | `if (obj is not null!) { }` |

### C# 14 (.NET 10)

Следующие фичи доступны на .NET 10 + `LangVersion 14` (целевой стек новых сервисов; для существующих проектов проверяй по файлам проекта):

| Фича | Описание |
|------|----------|
| Extension everything | `extension(T this) { public void Method() { } }` |
| Extension properties/constructors | Поведение через extension без наследования |
| with expressions для классов | `var clone = obj with { Name = "new" };` |
| `field` keyword | Обращение к compiler-synthesized backing field в аксессоре свойства без явного объявления поля. Полезно для инкапсуляции (валидация в `set`) |
| Null-conditional assignment | `obj?.Prop = value` — присвоение только если `obj` не null |
| Partial events / constructors | Разделение логики события/конструктора на несколько файлов |
| Lambda modifiers | `ref`/`in`/`out` в лямбда-параметрах без указания типа |
| `nameof` для unbound generic | `nameof(List<>)` → `"List"` |
| Implicit conversions для `Span<T>`/`ReadOnlySpan<T>` | Первоклассные неявные преобразования |

Пример `field` keyword (валидация в setter без ручного backing field):

```csharp
public string Message
{
    get;
    set => field = value ?? throw new ArgumentNullException(nameof(value));
}
```

> Подробнее — «What's new in C# 14» (Microsoft Learn): <https://learn.microsoft.com/dotnet/csharp/whats-new/csharp-14>. Применение `field`/extension members в контексте GRASP/VSA — см. [[concepts/grasp]].

Новые или редкие фичи применяй только если:
- проект явно их поддерживает (проверить по `Directory.Build.props` / `.csproj`)
- пользователь прямо просит их использовать
- есть подтверждение по официальной документации

Не предлагай preview/new syntax, если это не подтверждено проектом.

## Microsoft Learn / MCP

**Триггер**: вопрос касается API/продуктов Microsoft и Azure (.NET, ASP.NET Core, EF Core,
C#, MSBuild, Azure SDK, Entra ID, пакеты Microsoft.*) — и ответа нет в коде репозитория —
сразу иди в MCP `microsoft-learn` (`microsoft_docs_search` → при необходимости
`microsoft_docs_fetch` / `microsoft_code_sample_search`). Не отвечай по памяти на вопросы
об официальном поведении/сигнатурах — документация свежее и точнее памяти.

Порядок эскалации по неизвестному API: LSP (hover/переход к определению) → публичные
пакеты (`library_docs` → mcp microsoft-learn → github_search/websearch) → внутренние
Abdt*-пакеты (nuspec/xml-doc из ~/.nuget/packages, исходники через abdt-gitlab).

Используй microsoft-learn только если:
- нужен точный синтаксис новой или редкой фичи
- есть сомнение в сигнатуре или поведении .NET API
- важно уточнить версию framework или пакета
- нужен официальный reference

Не вызывай MCP без необходимости, если ответ можно получить из:
- кода репозитория
- <project>.csproj
- Directory.Packages.props
- global.json
- существующих реализаций рядом
