---
description: Запустить .NET проект (dotnet run)
argument-hint: "[аргументы-приложения]"
allowed-tools: Bash, Read, Glob
---

Запусти .NET проект. Определи стартап-проект из .sln/.csproj и выполни `dotnet run`.

## Шаги
1. Найди .sln или .csproj в текущей директории (Glob)
2. Определи стартап-проект (проект без `OutputType: Library` или с `dotnet run`-поддержкой)
3. Запусти: `dotnet run --project <project>.csproj`
4. Если указан аргумент `$ARGUMENTS`, передай его как аргументы приложению: `dotnet run --project <project>.csproj -- $ARGUMENTS`

## Важно
- Если проектов несколько — уточни у пользователя
- Для web-приложений показывай URL запуска
- При ошибках сборки — сначала `dotnet build`, затем разбери ошибки
