---
type: topic
title: Стандарты кода
description: Стиль, naming, .editorconfig, Guard, GeneratedRegex, иммутабельность
tags: [coding-standards, naming, editorconfig, guard, generated-regex, code-review, fail-fast, comments, self-documenting]
updated: 2026-11-26
sources:
  - abdt.documentstorage.documentservice/src/Abdt.DocumentStorage.DocumentService/Requests/FilesSigningRequests/ConfirmTransactionViaCallback/ConfirmTransactionViaCallbackCommandHandler.cs:34
---

# 05 — Стандарты кода

## Стиль

- Следуй существующему naming style, editorconfig и структуре проекта
- Если стиль неочевиден:
  - PascalCase для типов, методов, свойств и пространств имён
  - camelCase для параметров и локальных переменных
  - `_camelCase` для приватных полей
  - `s_camelCase` для приватных статических полей
  - `IPascalCase` для интерфейсов

### .editorconfig (стандарт ABDT)

Проекты ABDT используют `.editorconfig` со следующими правилами:

| Правило | Значение |
|---------|----------|
| `indent_size` | 4 (space) |
| `end_of_line` | crlf |
| `dotnet_style_namespace_declarations` | `file_scoped` |
| `csharp_prefer_static_local_function` | `warning` |
| `dotnet_style_readonly_field` | `warning` |
| `csharp_style_var_elsewhere` | `true` |
| `csharp_style_var_for_built_in_types` | `true` |
| `csharp_style_var_when_type_is_apparent` | `true` |
| Expression-bodied accessors | `true` |
| Expression-bodied methods | `false` |

Нет `.editorconfig` в решении — создай по рекомендуемому минимуму (рецепт — [[concepts/mechanical-quality-gates]]). `.editorconfig` шаблона ABDT-сервиса — основной ориентир: его правила не изменять; дополнять правилами, помогающими чистоте кода, — можно и нужно (новые правила — severity `warning`/`error`, не `suggestion`).

### Стиль сильнее источника (диагностики и образцы)

Внешние источники кода — диагностики LSP/IDE-анализаторов, образцы из спецификации, сниппеты из доков — не отменяют стиль проекта. Сохранение стилистики не легализует запах: качество нового кода оценивается независимо от окружения. Приоритет при конфликте:

- **`.editorconfig` и конфигурация анализаторов проекта — авторитет.** Предупреждение, противоречащее `.editorconfig`, — дефект конфигурации анализатора: чини конфиг или подавляй точечно с обоснованием в отчёте; не переписывай код против конфига.
- **Подсказка без опоры в `.editorconfig`**: сначала классифицируй. Находка качества (мёртвый код, неиспользуемые члены, проглоченные исключения, утечки) исправляется всегда — соседство не аргумент. Подсказка вкуса (синтаксический сахар, форматирование): соседний код проекта сильнее — сомнительно, оставь как в проекте и пометь в отчёте/`changes.md`.
- **Образец из спеки:** имена, сигнатуры, структура, размещение — нормативны (отступление — согласование, не молча); текст вплетается в окружение файла: соседний стиль, существующие using, актуальные API.
- Изменённые файлы — без новых находок диагностики перед передачей/ревью; `lsp_fix` (`source.fixAll`) и `dotnet format` — точечно по изменённым файлам, после применения перечитай файл.

## Запахи кода

- Каталог запахов по уровням (приложение/класс/метод) и чек-лист ревьюера по качеству — [[concepts/code-smells]]; сырец — `raw/clean-code.md` («Clean Code in C#»)
- Находка качества действует независимо от стиля окружения (см. «Стиль сильнее источника» выше); существующие стандарты wiki и `.editorconfig` приоритетнее рекомендаций статьи
## Современный C#

- Предпочитай читаемый modern C# без ухудшения совместимости
- Используй file-scoped namespaces, primary constructors, target-typed new только если это соответствует стилю проекта и целевой версии
- Уважай настройки nullability проекта (NRT)
- `var` предпочтителен, когда тип очевиден (согласно `.editorconfig`)

## Иммутабилность

- DTO — `internal sealed record`
- Value Objects — `public record` (immutable by design)
- Свойства агрегатов — `{ get; internal set; }` (мутация только внутри агрегата)
- Внутренние сущности — `{ get; init; }` + `Update()` метод для мутации

## GeneratedRegex

> Подробнее о паттерне — [[concepts/generated-regex]].

Для валидации с помощью регулярных выражений используй `GeneratedRegex` (C# 11+):

```csharp
internal sealed partial class MyValidator {
    [GeneratedRegex("^[A-Z]{3}$", RegexOptions.Compiled)]
    private static partial Regex IsoCurrencyCode();

    public MyValidator() {
        RuleFor(x => x.Currency).Must(c => IsoCurrencyCode().IsMatch(c));
    }
}
```

## Guard-паттерн (CommunityToolkit.Diagnostics)

Используй `Guard`-классы для проверки инвариантов:

```csharp
Guard.IsNotNull(name, nameof(name));
Guard.IsFalse(invoice.IsPaid, nameof(Invoice.IsPaid), "Счет оплачен.");
Guard.IsGreaterThan(amount, 0, nameof(amount));
```

Предпочитай `Guard` перед ручными `throw ArgumentNullException` / `throw ArgumentException`.

В async-методах Guard/проверки аргументов выполняй **синхронно, до первого await** — иначе ошибка уйдёт в Task и fail fast сломается. Подробности — [[concepts/fail-fast]].

## Комментарии и самодокументируемость

Код пишется самодокументируемым — уровень сеньора, а не комментатора:

- Комментарий оправдан только объяснением **«почему»**: неочевидное решение, обход бага внешней системы, нетривиальный инвариант. Пересказывать «что» не нужно — это говорят имена, типы и структура кода
- **Ссылки на спеку, план и тикеты (LP-xxx, FR-xxx, AC-xxx, BRD §N) в комментариях кода запрещены** — трассировка требований живёт в docs-артефактах (`docs/plans/`, `docs/reports/`), не в исходниках. Комментарий вида «спека LP-5438 §5.2» — брак ревью
- **История изменений в комментариях запрещена** — код фиксирует состояние, а не путь к нему: «было/стало», «исходная проблема: …», причина последнего решения, пересказ фикса — брак ревью; контекст решения — в `changes.md`/описании MR
- **Частные данные в комментариях запрещены** — реальные crmId, ФИО, номера счетов/договоров не упоминаются; тесты и примеры — на обезличенных синтетических значениях
- Без пустых `<param>`/`<summary>`, без дублирования имени члена в комментарии
- Комментарий устарел вместе с кодом — лучше удалить, чем поддерживать ложный

## XML-комментарии

Правила XML-комментариев — в секции [[topics/documentation]].

## JetBrains.Annotations

`[UsedImplicitly]` — для членов, вызываемых через рефлексию/сканирование (endpoints, validators, handlers):

```csharp
[UsedImplicitly]
public class CreateInvoice { }
```

## Качество

- Не используй пустые catch; по умолчанию try/catch в бизнес-коде не пишется (fail fast) — [[concepts/fail-fast]]
- Не оставляй TODO, stub, placeholder или неполные реализации
- Изменённые файлы — без новых предупреждений компилятора и LSP-диагностики; предупреждения устраняются исправлением кода, а не подавлением (`#pragma`, NoWarn) — подавление только с явной причиной
- Иерархия надёжности правил качества (build-error → тул-гейт → инструкция → промпт) и рецепт строгой сборки (TreatWarningsAsErrors, анализаторы, EnforceCodeStyleInBuild, CPM) — [[concepts/mechanical-quality-gates]]: правило, проверяемое тулом, исполняется всегда; правило из текста деградирует при забитом контексте
- Генерируй полный код, пригодный для копирования и запуска
- Для async-кода используй суффикс Async и прокидывай CancellationToken
- `ConfigureAwait(false)` — не «по привычке» в app-коде ASP.NET Core (нет SynchronizationContext — не меняет поведение, шум); нужен в библиотеках. Подробности — [[concepts/configure-await]]
- Не добавляй лишний рефакторинг в несвязанных частях кода

> Компания также предъявляет обязательные критерии качества при код-ревью (имена, магические числа, длина метода/строки, XML-комментарии и др.) — см. [[topics/code-review]] (секции «Оформление кода» и «Частные требования»).

