---
type: entity
title: CodeAnalysis — Abdt.Infrastructure.CodeAnalysis.Configuration
description: Roslyn-анализатор appsettings.json — правила AB0001 (комментарии) и AB0002 (секреты/url без значений), Quality Gates.
tags: [abdt, codeanalysis, roslyn, analyzer, appsettings, quality-gates]
updated: 2026-10-02
sources:
  - gitlab.akbars.tech/sharedprojects/<repo> (id=5845, branch=master, доступ через skill abdt-gitlab, read-only)
  - README.md
  - src/Abdt.Infrastructure.CodeAnalysis.Configuration/readme.md
  - changelog.md
  - src/Directory.Build.props
  - topics/abdt.md
---

# CodeAnalysis — Abdt.Infrastructure.CodeAnalysis.Configuration

Набор правил статического анализа кода через Roslyn Analyzers для `appsettings.json`: контроль комментариев и отсутствия секретов/url-значений. **Обязательный пакет для ABDT Quality Gates**, подключён в шаблон микросервиса. Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=5845), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.CodeAnalysis.Configuration` | Roslyn-анализатор `appsettings.json`, правила AB0001/AB0002 | `src/Abdt.Infrastructure.CodeAnalysis.Configuration/Analyzers/AppSettingsJsonAnalyzer.cs` |

> Монорепо содержит единственный пакет. `Abdt.Infrastructure.CodeAnalysis.TestApp` — тестовое приложение, **не пакет** (исключён из разбора).

## Публичное API / DI-регистрация

Анализатор не имеет DI-точки — это Roslyn-анализатор, подключается как `PackageReference` + `AdditionalFiles`:

```xml
<ItemGroup>
  <PackageReference Include="Abdt.Infrastructure.CodeAnalysis.Configuration" Version="1.5.2">
    <PrivateAssets>all</PrivateAssets>
    <IncludeAssets>runtime; build; native; contentfiles; analyzers</IncludeAssets>
  </PackageReference>
</ItemGroup>
<ItemGroup>
  <AdditionalFiles Include="appsettings.json" />
  <AdditionalFiles Include="appsettings.Development.json" />
</ItemGroup>
```

- `PrivateAssets=all` + `IncludeAssets=...;analyzers` — стандартное подключение analyzer-пакета.
- `appsettings*.json` должны быть объявлены как `AdditionalFiles`, иначе анализатор их не увидит.
- Уже подключён в шаблон нового микросервиса.

## Конфигурация

Правила реализованы в `AppSettingsJsonAnalyzer.cs` + `AkbarsDigitalRules.cs`:

- **AB0001 — наличие комментариев в appsettings.json**: контролирует комментарии в `appsettings.json`; имеется список ключей-исключений; возможно комментирование только родительской секции.
- **AB0002 — отсутствие значений для секретов и url в appsettings.json**: поиск по ключевым словам; есть ключи-исключения. Имена ключей проверяются только на конечных узлах (1.5.0).
- **Область проверки пустоты секретов — только `appsettings.json`**: `appsettings.Development.json` подключён как `AdditionalFiles`, но правило пустоты секретных ключей на него не действует. Следствие (каноничный паттерн ServiceTemplate): секреты локальной разработки кладутся в `appsettings.Development.json`, а `appsettings.json` остаётся без значений секретов — Quality Gate (AB0002) проходит, локальный запуск работает.

## Поведение

- Анализатор работает на этапе сборки (Roslyn), формирует предупреждения для нарушений AB0001/AB0002.
- `appsettings.json` интерпретируется как `AdditionalFile` — анализатор парсит JSON и проверяет ключи/значения.
- Игнорируемые ключи исключаются из проверок (1.5.2 — фикс попадания в проверку игнорированных ключей).

## Метрики / наблюдаемость

Метрик нет. Результат — Roslyn-предупреждения/ошибки на этапе сборки; интегрируется в CI/CD Quality Gate.

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 1.5.2 | 30.01.2026 | Фикс попадания в проверку игнорированных ключей; `Microsoft.CodeAnalysis.CSharp` → 4.3.1 (поддержка SDK 6.0.4xx+) | нет |
| 1.5.0 | 23.01.2026 | Проверка приватных ключей только на конечных узлах; фиксы issues/1; правки ссылок/сообщений | нет |
| 1.4.0 | 27.10.2025 | Проверка отсутствия значений для приватных ключей конфигурации | нет |
| 1.3.0 | 24.07.2025 | Убрана копия Newtonsoft.Json | нет |
| 1.2.3 | 29.04.2025 | Обновление nuget-зависимостей; тесты на .NET 8; убран суффикс `.Net6` из имён проектов | нет |
| 1.2.2 | 12.04.2024 | Удалены `AllowPartiallyTrustedCallers` из скопированных исходников Newtonsoft.Json | нет |
| 1.2.1 | 05.12.2023 | Первая релизная версия Roslyn-анализатора для appsettings.json | — |

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[entities/abdt-configuration-validation]], [[topics/abdt]].
- **Quality Gates**: `Abdt.Infrastructure.CodeAnalysis.Configuration` — обязательный пакет ABDT (см. [[topics/abdt]]); не удалять.
- Дополняет [[entities/abdt-configuration-validation]]: CodeAnalysis проверяет `appsettings.json` статически на сборке, Validation — конфигурацию рантайма.
- Правило AB0002 контролирует отсутствие секретов/url без значений в `appsettings.json` (секреты должны поставляться извне, не храниться в коде): секреты локальной разработки — в `appsettings.Development.json` (каноничный паттерн ServiceTemplate), прод-секреты — из Vault ([[topics/abdt]]).

## Грабли

- **`AdditionalFiles` обязателен**: без `<AdditionalFiles Include="appsettings.json" />` анализатор не проверит файл — правила AB0001/AB0002 не сработают.
- **`PrivateAssets=all`**: без него analyzer-сборка попадёт в consumer-проекты неправильно; стандартное подключение обязательно.
- **`Microsoft.CodeAnalysis.CSharp` 4.3.1** (1.5.2): понижено для поддержки SDK 6.0.4xx+; на более старых/новых SDK возможны нюансы.
- **AB0002 на конечных узлах** (1.5.0): имена ключей проверяются только на листьях — секции-родители не триггерят правило.
- **TestApp — не пакет**: `Abdt.Infrastructure.CodeAnalysis.TestApp` исключён; не ссылаться на него.

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
