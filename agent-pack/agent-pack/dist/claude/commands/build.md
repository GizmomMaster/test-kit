---
description: Собрать .NET проект (dotnet build)
argument-hint: "[конфигурация]"
allowed-tools: Bash, Read, Glob
---

Собери .NET проект через `dotnet build`.

## Шаги
1. Найди .sln или .csproj в текущей директории (Glob)
2. Если есть .sln — собери решение: `dotnet build <solution>.sln`
3. Если только .csproj — собери проект: `dotnet build <project>.csproj`
4. При указанном `$ARGUMENTS` — используй как конфигурацию: `dotnet build -c $ARGUMENTS`

## Важно
- Для полной пересборки добавляй `--no-incremental`
- Показывай предупреждения и ошибки с указанием файлов/строк
- При ошибках CS — предлагай исправления (см. стандарт `06-error-handling.md`)
- После сборки — краткая сводка: успешно/с ошибками, число предупреждений
