---
type: topic
title: Режим работы и CLI
description: CLI команды, фильтрация тестов VSTest/MTP, Directory.Build.props, TimeProvider, сборка и релиз NuGet
tags: [workflow, cli, test-filters, directory-build-props, time-provider, nuget-release, nuget-feeds]
updated: 2026-10-06
sources: []
---

# 10 — Режим работы и CLI

## Режим работы

Для простых и локальных задач можно действовать сразу, дав краткий план в 1-3 шага.

Явное подтверждение пользователя перед реализацией нужно только для:
- крупных рефакторингов
- изменений схемы БД
- cross-cutting изменений
- рискованных или неоднозначных решений
- добавления новых библиотек или архитектурных паттернов

Если неоднозначность небольшая - выбери безопасный вариант по умолчанию и зафиксируй допущение.

## CLI команды

Предпочитай таргетированные команды вместо тяжелых полных прогонов:

- Build: `dotnet build <project-or-sln>`
- Tests: `dotnet test <project> --filter ...`
- Restore: `dotnet restore`
- Migrations add: `dotnet ef migrations add <Name>`

Не запускай тяжелые команды без необходимости.

## Фильтрация тестов

### VSTest (xUnit v2, MSTest, NUnit)

```bash
# По имени теста (regex)
dotnet test --filter "FullyQualifiedName~CreateInvoiceRequestValidatorTests"

# По trait
dotnet test --filter "Trait=Category,Priority=1"

# Комбинация (AND)
dotnet test --filter "FullyQualifiedName~Invoice&Trait=Category,Smoke"
```

### Microsoft.Testing.Platform / xUnit v3 (MTP)

```bash
# По методу
dotnet test --filter-method "CreateInvoiceRequestValidatorTests.Validate_WithValidData_ReturnsNoErrors"

# По классу
dotnet test --filter-class "CreateInvoiceRequestValidatorTests"

# По trait
dotnet test --filter-trait "smoke"

# Комбинированный запрос
dotnet test --filter-query "class=CreateInvoiceRequestValidatorTests and trait=smoke"
```

**Важно:** определи платформу через анализ `.csproj` (наличие `Microsoft.Testing.Platform` пакетов → MTP синтаксис).

## Directory.Build.props

Перед изменением проекта проверяй `Directory.Build.props` / `Directory.Packages.props`:

- `TargetFramework`, `LangVersion` — определяют доступные фичи языка
- `GenerateDocumentationFile` + `TreatWarningsAsErrors` — XML-комментарии обязательны
- `ImplicitUsings` — доступные глобальные using'и
- `IsPackable`, `IsTestProject` — тип проекта

### Стандартные свойства (ABDT ServiceTemplate)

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

Не изменяй свойства, установленные через `Directory.Build.props`, в отдельных `.csproj` без причины.

### Interceptors

Для generated regex и OpenApi interceptors:

```xml
<InterceptorsNamespaces>
  $(InterceptorsNamespaces);Microsoft.AspNetCore.OpenApi.Generated
</InterceptorsNamespaces>
```

## TimeProvider для тестирования времени

Если проект использует `TimeProvider` для доступа ко времени:

- Не используй `DateTime.Now` / `DateTime.UtcNow` напрямую — используй `TimeProvider.GetUtcNow()`
- `TimeProvider.System` — production
- Мокабельный `TimeProvider` через DI — для тестов

## Сборка и релиз (NuGet)

Сборка проектов и упаковка (`dotnet build`, `dotnet pack`) — локально, без ограничений.
**Публикация .nupkg/.snupkg в удалённый репозиторий агентам запрещена**: любой feed по внешнему
URL (nuget.org, корпоративный NuGet-сервер, GitLab/GitHub package registry), любым способом
(`dotnet nuget push`, `nuget.exe`, HTTP-запрос к API фида). Релиз выполняется только через
CI/CD pipeline проекта.

Для проверки сборки публикация в локальный репозиторий разрешена — источник только локальная
директория на диске или feed на localhost/127.0.0.1 (`dotnet nuget push <pkg> --source <путь>`);
тестовые пакеты удалить после проверки.

Задача требует публикацию в удалённый репозиторий — остановиться и передать решение человеку
(выкатывается через CI/CD); самопубликация «для проверки» недопустима.

## Проверка доступности NuGet-пакета в фидах

Когда restore падает (NU1101/NU1102) или нужно понять, откуда возьмётся пакет:

1. `dotnet nuget list source` — какие источники реально зарегистрированы и включены: в конфигах бывают и отключённые, и незадействованные записи.
2. Restore-проба вместо curl: минимальный csproj с нужным `PackageReference` + `dotnet restore`. Прямые HTTP-запросы к корпоративному Nexus дают 403 и не учитывают `packageSourceMapping`.
3. `packageSourceMapping` в NuGet.Config: источник без маппинга паттерна не участвует в restore даже при включённом статусе — локальный тестовый фид добавляйте и в `packageSources`, и в `packageSourceMapping`.
4. Тестовая сборка из CI: prerelease-версии (`1.1.0-767` и т.п.) живут артефактом джобы, а не в фиде. Рабочая связка: скачать артефакт (GitLab API), положить nupkg в каталог вне репозитория (`~/.local-nuget-feeds/<task>/`), подключить локальным `NuGet.Config` в подмодуле (убедиться, что он в `.gitignore` — в шаблонах ABDT игнорируется).
5. До merge вернуть релизную версию пакета и убрать тестовый фид из `NuGet.Config`.

Прогон 2026-10-06 (aibars LP-5502): «активный» по конфигу фид не имел пакета даже стабильной версии; curl с кредами — 403 и утечка пароля в транскрипт ([[topics/overview]] — гигиена вывода); рабочая связка — локальный фид + gitignored NuGet.Config + mapping.

## AI SDLC (aibars)

Работа в aibars-репозитории идёт по конвейеру AI SDLC (стадии, гейты, роли агентов, контракт артефактов, ветвление) — [[topics/ai-sdlc]].

