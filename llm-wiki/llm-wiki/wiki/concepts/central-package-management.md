---
type: concept
title: Central Package Management (CPM)
description: Централизованное управление NuGet-версиями через Directory.Packages.props. Версии в одном месте.
tags: [cpm, nuget, directory-packages-props, package-management, vulnerabilities]
updated: 2026-10-16
sources:
  - topics/architecture.md
  - topics/workflow.md
  - сессия LP-5531 2026-10-15 (устранение уязвимостей зависимостей: NuGet-аудит, транзитивные пины, breaking changes)
---

# Central Package Management (CPM)

CPM — централизованное управление NuGet-версиями через `Directory.Packages.props`.

## Правила

- Версии пакетов определяются централизованно
- Не добавляй версии в `.csproj` — только в `Directory.Packages.props`
- Используй `<PackageVersion Include="..." Version="..." />`
- Переменные для группировки версий: `<MicrosoftPackageVersion>10.0.*</MicrosoftPackageVersion>`

## Directory.Build.props

Перед изменением проекта проверяй `Directory.Build.props` / `Directory.Packages.props`:
- `TargetFramework`, `LangVersion` — определяют доступные фичи языка
- `GenerateDocumentationFile` + `TreatWarningsAsErrors` — XML-комментарии обязательны
- `ImplicitUsings` — доступные глобальные using'и

Не изменяй свойства, установленные через `Directory.Build.props`, в отдельных `.csproj` без причины.

## Работа с уязвимостями зависимостей

При появлении NU1902/NU1903 (NuGet-аудит):

1. **Найдите пакет-источник**: `dotnet list package --vulnerable --include-transitive` по закрывающим проектам; для транзитной зависимости — цепочка родителей в `obj/project.assets.json` (прямой это референс или чей-то транзит).
2. **Последняя релизная версия**: проверьте в ней advisory-статус (есть ли уязвимости) и совместимость — breaking changes между текущей и целевой версией по release notes.
3. **Последняя тоже уязвима** — информируйте владельца с фактами (пакет-источник, advisory, что проверено). Пин исправленной транзитной версии, подавление advisory и смена пакета — только по его решению, не молчком.

См. также: [[entities/dotnet]], [[topics/architecture.md]], [[topics/workflow.md]]
