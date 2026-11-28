---
description: Сборка NuGet-пакета шаблона Abdt.ServiceTemplate.Template
allowedTools: [shell, read, glob]
---

Собери nupkg пакета шаблона ABDT ServiceTemplate.

## Команды

### Windows
```powershell
build.cmd
```

### Linux/Mac
```bash
./build.sh
```

## Что делает скрипт

1. Удаляет все `bin/` и `obj/` директории рекурсивно
2. Удаляет и создаёт `build/` директорию
3. `nuget pack template.nuspec -OutputDirectory ./build` — упаковывает шаблон

## Результат

```
build/
└── Abdt.ServiceTemplate.Template.*.nupkg
```

## Проверка сборки

```powershell
dotnet new install build\Abdt.ServiceTemplate.Template.*.nupkg
dotnet new --help | Select-String -Pattern "netcore"
```

## Изменение версии

1. Отредактируй `version` в `template.nuspec`
2. Отредактируй `defaultValue` символа `templateVersion` в `Content/.template.config/template.json`
3. Отредактируй ссылки в `test.cmd`
