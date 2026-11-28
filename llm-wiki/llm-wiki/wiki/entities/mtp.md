---
type: entity
title: Microsoft.Testing.Platform (MTP)
description: Тест-раннер, заменяющий VSTest. Используется с xUnit v3. Отличия в фильтрах, exit codes; грабли VSTest-запертого CI (.NET 10 SDK).
tags: [mtp, testing, test-runner, microsoft-testing-platform, cs1705, ci]
updated: 2026-10-14
sources:
  - topics/testing.md
  - topics/workflow.md
  - https://gitlab.akbars.tech/afds/abdt.afds.audit-service/-/jobs/8181435
---

# Microsoft.Testing.Platform (MTP)

MTP — тест-раннер от Microsoft, заменяющий VSTest. Версия в ABDT-проектах **не фиксирована** — она
определяется транзитивными зависимостями: например, `xunit.v3 3.2.2` тянет MTP `1.9.1`
(джоба abdt.afds.audit-service, 2026-10-14), в других проектах встречалась `2.2.3`.
Не считайте версию известной — смотрите `dotnet nuget why Microsoft.Testing.Platform`.

## Ключевые отличия от VSTest

- **Exit code 8** — «zero tests discovered» (не 0 как в VSTest)
- `--ignore-exit-code` — для подавления non-zero exit
- `TESTINGPLATFORM_EXITCODE_IGNORE` — env-переменная

## Фильтрация (отличается от VSTest)

| MTP | VSTest |
|-----|--------|
| `--filter-method "Name"` | `--filter "FullyQualifiedName~Name"` |
| `--filter-class "Class"` | `--filter "FullyQualifiedName~Class"` |
| `--filter-trait "tag"` | `--filter "Trait=tag"` |
| `--filter-query "class=X and trait=Y"` | `--filter "FullyQualifiedName~X&Trait=Y"` |

## Определение платформы

Анализируй `.csproj`: наличие `Microsoft.Testing.Platform` пакетов -> MTP синтаксис.

## VSTest-запертый CI и .NET 10 SDK (грабли, 2026-10-14)

Если CI-шаблон запускает `dotnet test` в VSTest-режиме (аргументы `--logger junit`,
`--collect`, `--settings` — см. [[topics/testing]]), миграция на MTP не работает ни в одной
комбинации (проверено эмпирически на джобе 8181435):

- **MTP 2.x (2.0.2 / 2.3.3 / 2.4.0)** — таргеты жёстко запрещают VSTest-режим на .NET 10 SDK:
  `error : Testing with VSTest target is no longer supported by Microsoft.Testing.Platform on .NET 10 SDK and later`. Поднятие версии MTP не помогает.
- **Native MTP (`global.json` `test.runner`)** — VSTest-аргументы не понимаются:
  «Запущено ноль тестов», exit 5.
- **CS1705 при смешении версий**: extension-пакет, собранный под более новый MTP
  (например `JunitXml.TestLogger 8.0.0` под MTP 2.0.2, инжектируемый CI-шаблоном), при
  `IsTestingPlatformApplication=true` (выставляет сам пакет MTP) попадает в компиляцию как
  Reference и конфликтует с более старым транзитивным MTP (например `1.9.1` из `xunit.v3 3.2.2`).
- **Рабочий fallback** (проверен точной CI-командой: junit + coverage + тесты зелёные):
  `<IsTestingPlatformApplication>false</IsTestingPlatformApplication>` в тест-проекте —
  тесты идут через VSTest-адаптер, VSTest-аргументы продолжают работать.

Процедура миграции на MTP — скилл `migrate-vstest-to-mtp` (agent-pack); правки CI-шаблона —
только через лидера хаба/рукЦК + задача SRE.

См. также: [[entities/xunit-v3]], [[topics/testing.md]], [[topics/workflow.md]]
