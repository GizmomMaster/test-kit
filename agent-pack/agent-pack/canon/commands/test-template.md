---
description: Тестирование шаблона Abdt.ServiceTemplate.Template
allowedTools: [shell, read, glob]
---

Протестируй шаблон ABDT ServiceTemplate:

## 1. Тестирование Content/_App.sln (шаблон со всеми опциями)

```powershell
# Сборка
dotnet build Content/_App.sln

# Тесты
dotnet test Content/_App.sln
```

## 2. Проверка генерации (test.cmd)

```powershell
test.cmd
```

## 3. Проверка сгенерированного проекта

```powershell
dotnet new uninstall Abdt.ServiceTemplate.Template
dotnet new install build\Abdt.ServiceTemplate.Template.*.nupkg
dotnet new netcore -o ./out/TestProject --app Abdt.Test.Service --project-namespace tns --service test-svc --efcore true --test true
cd ./out/TestProject
dotnet restore
dotnet build
dotnet test
```

## 4. Интеграционные тесты (требуют Docker)

Доступ к образам registry проверяется первым прогоном; при 401/denied `docker login artifactory.akbars.tech` выполняет **человек** интерактивно (креды — не в командной строке агента), затем повторите:

```powershell
# Запуск интеграционных тестов
dotnet test Content/test/_App.IntegrationTests/_App.IntegrationTests.csproj
```

В CI интеграционные тесты исключены из обычного прогона (отдельный job `integration_test`).
