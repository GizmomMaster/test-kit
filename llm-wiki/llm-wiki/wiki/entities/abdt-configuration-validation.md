---
type: entity
title: Валидация конфигурации — Abdt.Infrastructure.Configuration.Validation
description: Валидация конфигурации сервиса — сверка appsettings.json с переменными окружения через правила, ранний fail при ошибках (не в Development).
tags: [abdt, configuration, validation, appsettings, environment-variables]
updated: 2026-08-10
sources:
  - gitlab.akbars.tech/sharedprojects/<repo> (id=9319, branch=master, доступ через skill abdt-gitlab, read-only)
  - src/Abdt.Infrastructure.Configuration.Validation/Entry.cs
  - src/Abdt.Infrastructure.Configuration.Validation/Models/ConfigurationValidationOptions.cs
  - src/Abdt.Infrastructure.Configuration.Validation/AbdtConfigurationValidator.cs
  - src/Abdt.Infrastructure.Configuration.Validation/Abstractions/IConfigurationValidationRule.cs
  - changelog.md
  - topics/abdt.md
---

# Валидация конфигурации — Abdt.Infrastructure.Configuration.Validation

Библиотека валидации конфигурации сервиса: сверка ключей/значений между `appsettings.json` и переменными окружения через набор правил (`IConfigurationValidationRule`), ранний fail при ошибках запуска. В `Development` валидация отключена. Исходник — монорепо `gitlab.akbars.tech/sharedprojects/` (id=9319), доступ — skill `abdt-gitlab` (read-only).

## Пакеты (монорепо src/)

| Пакет | Назначение | Точка входа |
|-------|-----------|-------------|
| `Abdt.Infrastructure.Configuration.Validation` | Валидатор конфигурации, правила, опции | `src/Abdt.Infrastructure.Configuration.Validation/Entry.cs` |

> Монорепо содержит единственный пакет. TestHost/UnitTests — не пакеты.

## Публичное API / DI-регистрация

Extension-методы из `Entry`:

```
// src/Abdt.Infrastructure.Configuration.Validation/Entry.cs
builder.Configuration.WithAbdtValidation(Action<ConfigurationValidationOptions> optionsAction)
```

- `WithAbdtValidation` — точка входа; возвращает `IConfigurationBuilder`.
- **В `Development`/`Development-Integration-Tests` — no-op** (ранний `return builder` без валидации). В остальных окружениях выполняется `AbdtConfigurationValidator.Validate`.
- `Entry` — `public static class` (без `[PublicAPI]` в отличие от других доменов).

## Конфигурация

`ConfigurationValidationOptions` (sealed):

- `Rules` (`IList<IConfigurationValidationRule>`) — правила сравнения; по умолчанию:
  - `JsonValueEnvMissingKeyRule`
  - `JsonValueEnvMissingValueRule`
  - `KeyShouldBeInJsonIfEnvRule`
- `ThrowOnError = true` — выбрасывать `ValidationException` при ошибках; если `false` — вывод в `Console`.
- `ExceptKeys` (`ISet<string>`) — исключаемые из проверки ключи; default `["Logging", "Kestrel"]`.
- `EnviromenVariablesPrefix = "ENV_"` — префикс переменных среды (орфография «Enviromen» — как в коде).

## Поведение

- `AbdtConfigurationValidator.Validate` строит `ConfigurationRoot`, извлекает все ключи и провайдеры.
- Разделяет записи на `appsettings.json` (`JsonConfigurationProvider`, `SourceName = jsonProvider.Source.Path`) и `EnviromentVariables` (`EnvironmentVariablesConfigurationProvider`, `SourceName = "EnviromentVariables"`).
- Для каждого уникального ключа (кроме `ExceptKeys` по `ContainsAny`) формирует `ConfigurationKeyValidationContext` (`HasJsonKey`, `HasJsonValue`, `HasEnvKey`, `HasEnvValue`, `JsonValue`, `EnvValue`, `EnvPrefix`).
- Применяет правила по порядку; первое нарушенное (`IsViolated`) → `GetValidationResult` → `break`.
- **Severity**: `Warning` → `Console.WriteLine`; `Error` → `ValidationException` (если `ThrowOnError`) или `Console`.
- Правило `KeyShouldBeInJsonIfEnvRule` (`EnvHasKeyHasValue-JsonKeyMissing`): если ключ есть в env со значением, но отсутствует в `appsettings.json` → Warning.

## Метрики / наблюдаемость

Метрик нет. Вывод — `Console.WriteLine` для предупреждений/ошибок; `ValidationException` при `ThrowOnError`. Логгера нет (используется `Console`).

## Версии и breaking changes (из changelog.md)

| Версия | Дата | Суть | Breaking |
|--------|------|------|----------|
| 1.0.0 | — | Инициализация библиотеки | — |

> Библиотека на начальной версии; changelog краткий.

## Взаимосвязи

- Cross-links: [[entities/abdt-packages]], [[topics/abdt]].
- Использует `Microsoft.Extensions.Configuration` (Json/EnvironmentVariables providers).
- Связана с правилами ABDT-анализатора `AB0001`/`AB0002` (см. [[entities/abdt-codeanalysis]]) — комментарии/секреты в `appsettings.json`.

## Грабли

- **Опечатка в дереве**: `src/.../ValidationRules/JsonValueEnvMissingKeyRule .cs` (пробел перед `.cs`) — факт раскладки репо; на сборку не влияет (имя файла с пробелом), но при поиске путей учитывать.
- **Орфография в API**: `EnviromenVariablesPrefix` (вместо `Environment`) — как в коде; использовать именно это имя свойства.
- **`Development` — валидация отключена**: ошибки конфигурации проявятся только в non-dev окружениях; не полагаться на dev-запуск как проверку.
- **`ExceptKeys` по умолчанию** `["Logging", "Kestrel"]` — эти секции не проверяются; добавить свои при необходимости.
- **`ThrowOnError = true` (default)**: при ошибке конфигурации сервис упадёт при старте — это намеренный ранний fail; для диагностики временно `false`.

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
