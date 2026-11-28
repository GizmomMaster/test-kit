---
description: Модификация шаблона Abdt.ServiceTemplate.Template
allowedTools: [shell, read, glob, edit, write]
---

Измени сам шаблон (не сгенерированный проект).

## Важные правила

1. **Работай в `Content/`** — это единственный источник правды
2. **Не удаляй `#if` директивы** — они управляют опциональными частями
3. **Не заменяй плейсхолдеры** (`_App`, `_ServiceAppName` и т.д.)
4. **Все изменения тестируй** через `dotnet build Content/_App.sln`

## Условная компиляция

### В `.cs` / `.csproj`:
```csharp
#if (efcore)
// Код для EF Core
#endif

#if (queue)
// Код для Queue
#endif
```

### В `.json`:
```json
// #if(cache)
"RedisCacheConnection": "",
// #endif
```

### В `.sln`:
```
#if(useEFCore)
Project("{...}") = "_App.Migrator", ...
#endif
```

## Изменение существующего проекта в шаблоне

### 1. Добавить новый файл в существующий проект

Создай файл в `Content/src/_App.<Project>/` с нужным содержимым. Если файл опционален — оберни его в условную компиляцию через `template.json`.

### 2. Добавить новый проект в шаблон

1. Создай директорию `Content/src/_App.NewProject/`
2. Создай `Content/src/_App.NewProject/_App.NewProject.csproj` с плейсхолдерами
3. Добавь проект в `Content/_App.sln` (со `#if` если нужно)
4. Добавь `ProjectReference` в зависящие проекты
5. Добавь GUID в `template.json` → `guids`
6. Добавь `Entry.cs` с extension-методом
7. Зарегистрируй в `Startup.cs` (с `#if` условием)

### 3. Добавить новую опцию шаблона

1. В `Content/.template.config/template.json` → `symbols`:
```json
"myOption": {
  "type": "parameter",
  "defaultValue": "false",
  "dataType": "boolean"
}
```

2. Опционально — computed-символ:
```json
"useMyOption": {
  "type": "computed",
  "value": "(myOption == \"true\")"
}
```

3. Добавь modifier в `sources`:
```json
{
  "condition": "(!myOption)",
  "exclude": ["src/_App.SomeFeature/**"]
}
```

## Тестирование изменений

### Минимальная проверка
```powershell
# Сборка шаблона
build.cmd

# Проверка Content/_App.sln
dotnet build Content/_App.sln
dotnet test Content/_App.sln

# Установка и генерация минимальной конфигурации
dotnet new uninstall Abdt.ServiceTemplate.Template
dotnet new install build\Abdt.ServiceTemplate.Template.*.nupkg
dotnet new netcore -o out\TestMinimal --app Abdt.Test.Minimal --project-namespace tn --service test-minimal --efcore true
cd out\TestMinimal
dotnet build

# Генерация с полной конфигурацией
dotnet new netcore -o out\TestFull --app Abdt.Test.Full --project-namespace tf --service test-full --efcore true --cache true --queue true --eventBus true --hangfire true --test true --netApp true
cd out\TestFull
dotnet build
dotnet test
```

## Чек-лист после изменения шаблона

- [ ] Все новые GUID добавлены в `template.json` → `guids`
- [ ] Все `#if` условия корректны (проверь computed-символы)
- [ ] `dotnet build Content/_App.sln` проходит
- [ ] `dotnet test Content/_App.sln` проходит
- [ ] Сгенерированный проект собирается (`dotnet new netcore ... && dotnet build`)
- [ ] Сгенерированный проект проходит тесты (`dotnet test`)
- [ ] Тестовые генерации `out/` удалены после проверки (в git не попадают)
- [ ] Версия шаблона обновлена (если мажорное изменение)
