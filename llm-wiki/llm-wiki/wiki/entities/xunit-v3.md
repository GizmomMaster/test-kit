---
type: entity
title: xUnit v3
description: Тест-фреймворк xUnit v3 (версии 3.2.2 и 4.0.1). Работает через Microsoft.Testing.Platform (MTP), не VSTest. Динамический skip — Assert.Skip/SkipWhen.
tags: [xunit, testing, xunit-v3, mtp, skip]
updated: 2026-09-24
sources:
  - topics/testing.md
  - topics/workflow.md
  - nuget: xunit.v3.assert/4.0.1 lib/net8.0/xunit.v3.assert.xml
  - nuget: xunit.v3.common/4.0.1 lib/netstandard2.0/xunit.v3.common.xml
---

# xUnit v3

xUnit v3 — тест-фреймворк. Работает через **Microsoft.Testing.Platform (MTP)**, не VSTest.

## Версии в ABDT-проектах

Встречаются `3.2.2` и `4.0.1` (4.0.1 — мажор v4 в пакете `xunit.v3`); версию сверять с `Directory.Packages.props` проекта.

## Отличия от xUnit v2

- Использует MTP-раннер, не VSTest
- Синтаксис фильтров отличается: `--filter-method`, `--filter-class`, `--filter-trait`, `--filter-query`
- Автоматическая регистрация через `Microsoft.Testing.Platform`

## Фильтрация тестов (MTP)

```bash
dotnet test --filter-method "TestMethod"
dotnet test --filter-class "TestClass"
dotnet test --filter-trait "smoke"
dotnet test --filter-query "class=TestClass and trait=smoke"
```

## Структура тестов

- `Fact`, `Theory`, `InlineData` — атрибуты
- `Assert.Equal(expected, actual)` — assertion стиль
- AAA паттерн: Arrange, Act, Assert

## Динамический skip (проверено на 4.0.1)

- `Assert.Skip("reason")` и `Assert.SkipWhen(condition, "reason")` — существуют (namespace `Xunit`).
- `XunitSkippedException` в 4.0.1 **отсутствует** — не использовать.
- `TestContext` не имеет метода `Skip`; внутренний маркер динамического skip — `Xunit.Sdk.DynamicSkipToken` (core).

См. также: [[entities/mtp]], [[entities/autofixture]], [[topics/testing.md]], [[topics/workflow.md]]
