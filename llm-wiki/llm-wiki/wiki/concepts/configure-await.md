---
type: concept
title: ConfigureAwait
description: ConfigureAwait(false) — когда нужен (библиотеки/UI-безопасность) и когда шум (app-код ASP.NET Core без SynchronizationContext); CA2007 выключен по умолчанию.
tags: [async, configure-await, ca2007, synchronization-context, coding-standards, threading]
updated: 2026-10-06
sources:
  - https://learn.microsoft.com/dotnet/fundamentals/code-analysis/quality-rules/ca2007
  - https://devblogs.microsoft.com/dotnet/configureawait-faq/
  - src/Abdt.LLM.Mcp.Server.Toolset.Wiki/Sync/WikiGitClient.cs
  - src/Abdt.LLM.Mcp.Server.Toolset.Wiki/Sync/WikiGitSyncService.cs
---

# ConfigureAwait

`Task.ConfigureAwait(bool)` управляет тем, **в каком контексте** выполняется продолжение после `await`: захватывать текущий `SynchronizationContext`/`TaskScheduler` (true — поведение по умолчанию) или нет (false — планировать на пул потоков).

## Ключевое правило для нашего стека

**В application-коде (ASP.NET Core / worker / console, net10.0) не используй `ConfigureAwait(false)` «по привычке».** В ASP.NET Core по умолчанию нет ни `SynchronizationContext`, ни `TaskScheduler`, поэтому `ConfigureAwait` здесь **не меняет поведение** — это шум, а не защита. Если проект не требует и не консистентно использует `ConfigureAwait(false)` — убирай как noise.

## Когда `ConfigureAwait(false)` нужен

| Кейс | Нужен? |
|------|--------|
| Библиотека / переиспользуемый код (может вызываться из любого окружения) | **Да** — не захватывать чужой контекст, избегать дедлоков и лишнего планирования |
| UI-приложение (WinForms/WPF/Blazor Server) — продолжение должно вернуться в UI-поток | **Нет** для UI-непрерывного кода; `ConfigureAwait(false)` только там, где контекст не нужен |
| Application-код ASP.NET Core / worker / console (нет SynchronizationContext) | **Нет** — `ConfigureAwait` не меняет поведение, чистый шум |
| `.NET Framework` sync-over-async (`Task.Result`/`.Wait()`) | Да — снижает риск дедлока при захваченном контексте; на .NET Core/5+ контекста нет, неактуально |

## CA2007 (Do not directly await a Task)

- Анализатор, требующий явный `ConfigureAwait` на `await`. **По умолчанию выключен** (Enabled by default in .NET 10 — **No**).
- Включается только явно через `.editorconfig`/конфиг анализаторов. **`.editorconfig` и конфиг анализаторов — авторитет** (см. «Стиль сильнее источника» в [[topics/coding-standards]]): если CA2007 включён в проекте — следуй проекту; если выключен — отсутствие `ConfigureAwait` не является диагностикой.
- Официальная рекомендация MS: правило «intended for libraries»; для проектов, представляющих **application code**, его «generally appropriate to suppress entirely».

## Принятие решения (быстрый чек-лист)

1. Это переиспользуемая библиотека? → `ConfigureAwait(false)`.
2. Это app-код ASP.NET Core / worker / console? → не нужно; следуй соседнему коду проекта.
3. Проект/`.editorconfig` включает CA2007 или консистентно использует `ConfigureAwait(false)`? → следуй проекту.
4. Продолжение должно вернуться в конкретный контекст (UI)? → сохрани захват контекста (`ConfigureAwait(true)` явно или по умолчанию).

## Пример (паттерн)

Библиотека — сохраняем `ConfigureAwait(false)`, чтобы не захватывать контекст вызывающего:

```csharp
public async Task<string> ReadAsync(string path, CancellationToken ct)
{
    return await File.ReadAllTextAsync(path, ct).ConfigureAwait(false);
}
```

App-код ASP.NET Core — контекста нет, `ConfigureAwait(false)` ничего не меняет и только шумит:

```csharp
// было
await RunAsync(BuildArguments(path), timeout, ct).ConfigureAwait(false);
// стало
await RunAsync(BuildArguments(path), timeout, ct);
```

См. также: [[topics/coding-standards]], [[concepts/fail-fast]]
