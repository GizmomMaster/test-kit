---
type: concept
title: Кроссплатформенность: Windows-разработка → Linux-рантайм
description: Правило платформонезависимости и чек-лист Windows→Linux специфики для .NET-сервисов, собираемых и запускаемых по CI/CD (Linux-контейнер)
tags: [cross-platform, linux, windows, alpine, musl, icu, filesystem, docker, ci-cd]
updated: 2026-10-01
sources:
  - https://learn.microsoft.com/dotnet/core/install/linux-alpine (Alpine: ICU — пакеты icu-libs/icu-data-full вне invariant-режима)
  - https://learn.microsoft.com/dotnet/core/extensions/globalization-icu
  - https://learn.microsoft.com/dotnet/standard/analyzers/platform-compat-analyzer (CA1416)
  - https://learn.microsoft.com/dotnet/api/system.io.filesysteminfo.linktarget (симлинки и junctions)
  - аудит Windows-специфики среза LLMWIKI-5 (llm-mcp-server, 2026-09-30)
---

# Кроссплатформенность: Windows-разработка → Linux-рантайм

Код пишется на машине разработчика (обычно Windows), но собирается, тестируется в CI и запускается всегда по контракту CI/CD: Linux-контейнер на доверенном образе (`*-alpine-abdt`, musl) в Kubernetes — [[topics/abdt]]. Спека, код и тесты проектируются под целевой рантайм, а не под машину разработчика: поведение, невидимое на Windows, в проде ломает сервис или открывает уязвимость.

## Чек-лист Windows → Linux

| # | Специфика | Windows (dev) | Linux (prod) | Правило |
|---|-----------|---------------|--------------|---------|
| 1 | Симлинки / reparse points | git отдаёт текстовый файл-заглушку, ОС почти не создаёт | материализуются как реальные ссылки (в т.ч. из репозитория) | При обходе каталога пропускать записи с `FileSystemInfo.LinkTarget != null` (или проверять `ResolveLinkTarget(true)` на выход за корень) и ограничивать глубину: ссылка за корень = утечка контента / бесконечная рекурсия |
| 2 | Регистр ФС | регистронезависима | регистрозависима: `raw/` и `Raw/` сосуществуют | Ключи и сравнения путей — `StringComparison.Ordinal`; правило исключения не должно молча скрывать разные каталоги; не полагаться на case-fallback |
| 3 | `` и `:` в именах | запрещены ОС | легальны | Фильтр входа, запрещающий ``/`:` (валидация «win-пути»), не должен отбрасывать реально существующие файлы: либо имя легально на prod-ОС, либо исключать при обходе с логом |
| 4 | Права доступа / uid | практически не отказывают | `EACCES` при несовпадении uid/fsGroup | Одна нечитаемая запись не должна прерывать весь обход: пер-файловый catch (IOException/UnauthorizedAccessException) + лог + счётчик пропущенных; fail-fast — только на уровне корня |
| 5 | Локи и задержки | антивирус/индексация кратковременно держат файлы | нет | Windows-workaround (ожидания/ретраи файловых локов) в коде Linux-рантайма — мёртвый код: выносить в платформо-условный слой (`OperatingSystem.IsWindows()`) или удалять |
| 6 | Глобализация (ICU) | ICU всегда в ОС | в чистом Alpine ICU нет (нужны `icu-libs`, `icu-data-full` или invariant-режим); в корпоративном доверенном образе включён | Код, зависящий от культур (сортировка, регистр, формат), проверять на целевом образе; для служебных сравнений — `StringComparison.Ordinal` |
| 7 | Пути | `C:`, ``, drive letter | POSIX-абсолютность, `/` | Валидация пути не должна полагаться на Windows-семантику (drive-letter-эвристика на Linux отсекает легальные имена вида `a:b.md`); канонические ключи — строки с `/`; `Path.GetFullPath` на клиентском вводе не использовать |
| 8 | Концы строк | CRLF | LF | `.gitattributes` (eol) задавать явно; диффы, снапшоты и хэши контента чувствительны к CRLF/LF |

Платформо-специфичные API (реестр, WinRT, P/Invoke) — только под guard-обёрткой `OperatingSystem.IsWindows()`/`IsLinux()` или атрибутами `[SupportedOSPlatform]`/`[UnsupportedOSPlatform]`; непригварденные вызовы ловит анализатор CA1416 (включён в .NET SDK по умолчанию для net5.0+).

## Верификация

- Срез, затрагивающий ФС/рантайм/образ, проверяется не только юнит-тестами на Windows: `dotnet publish -r linux-musl-x64` + smoke/E2E в контейнере на **реальном доверенном образе** из Harbor ([[topics/abdt]]) — публичный эквивалент даёт только частичную уверенность (состав пакетов может отличаться).
- Рантайм-зависимость, отсутствующая в доверенном образе (например, git), доставляется сборкой образа в CI; при `USE_UNIVERSAL_DOCKERFILE: true` проверять, что шаблонный Dockerfile платформы её доставляет — Dockerfile репозитория может не использоваться. Практический рецепт локальной контейнерной проверки (publish, NuGet-реплика, зонды) — скилл `local-container-smoke` (agent-pack).
- Аудит кода на Windows-специфику: `PlatformNotSupportedException`, `Environment.OSVersion`, ``/`C:` в литералах, `Path.*` на клиентских строках, Windows-workaround без условия платформы.

## Связь

Базовый стандарт — [[topics/overview]]; образы и CI-сборка — [[topics/abdt]]; критерий ревью — [[topics/code-review]].

