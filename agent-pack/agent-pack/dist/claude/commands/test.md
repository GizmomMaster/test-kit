---
description: Запустить тесты .NET (dotnet test)
argument-hint: "[фильтр]"
allowed-tools: Bash, Read, Glob
---

Запусти тесты .NET через `dotnet test`.

## Шаги
1. Найди тестовый проект (Glob по `**/*Tests*.csproj`, `**/*Test*.csproj`)
2. Если найден .sln — запускай решение: `dotnet test <solution>.sln`; фильтр из `$ARGUMENTS` действует и для решения
3. Если указан аргумент `$ARGUMENTS` — используй как фильтр: `dotnet test --filter "$ARGUMENTS"`
4. При отсутствии тестовых проектов — сообщи пользователю

## Фильтры (когда задан $ARGUMENTS)
- По имени: `--filter "FullyQualifiedName~ClassName"`
- По категории (MSTest/xUnit): `--filter "Category=Integration"`; полный синтаксис (VSTest/MTP, конкретный фреймворк) — скилл `run-tests`, свои примеры не дублируй
- По классу: `--filter "FullyQualifiedName=Namespace.ClassName"`

## Важно
- Передавай `--logger "console;verbosity=normal"` для читаемого вывода
- При падениях показывай упавшие тесты и сообщения
- Используй навык `run-tests` для сложных сценариев (MTP, TRX, blame)
