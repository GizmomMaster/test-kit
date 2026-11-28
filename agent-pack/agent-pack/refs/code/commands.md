# Команды .NET — шпаргалка

Референс-файл для агента `code` (раздел «Команды»).
Внимание: каталог `refs/` НЕ сканируется Kilo как агенты — файл здесь не является агентом.
Конвенция: ленивые справочники всех агентов хранятся в `refs/<agent>/`.

```powershell
dotnet build <project>.csproj              # сборка проекта
dotnet build <solution>.sln --no-incremental  # полная сборка
dotnet test <project>.csproj               # тесты
dotnet test <solution>.sln                 # все тесты
dotnet format <project>.csproj             # форматирование
dotnet add <project>.csproj package <name> # добавление пакета
```

Форма вызова: `dotnet build/test` принимает ровно один проект или solution (`.sln`/`.slnx`) на вызов. Несколько путей в одной команде — `MSB1008: можно указать только один проект`. Несколько проектов — циклом или через общий solution; перед сборкой убедитесь, что файл решения существует (`.slnx` ≠ `.sln` — ошибка `MSB1009: файл проекта не существует`).

Фильтрация тестов VSTest/MTP, Directory.Build.props и остальные CLI-детали — wiki `topics/workflow.md`.
