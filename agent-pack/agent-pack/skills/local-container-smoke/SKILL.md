---
name: local-container-smoke
description: >
  Локальный запуск .NET-сервиса в Docker-контейнере и смоук-тест образа до пуша
  (доверенные образы Harbor, publish linux-musl-x64, зонды, /health).
  USE FOR: поднять сервис локально в контейнере, смоук-тест в docker, проверить
  образ/Dockerfile перед пушем, зонды образа (git/ICU/CA/symlink), прогнать
  /health и функциональный смоук, локальная сборка с CI-аргументами, NuGet-реплика
  фидов Nexus, межсервисное взаимодействие нескольких контейнеров через docker
  compose. DO NOT USE FOR: интеграционные тесты через Testcontainers (см.
  entities/testcontainers), деплой в Kubernetes, настройку CI/CD пайплайна,
  сборку доверенных образов платформы.
---

# Локальный смоук сервиса в контейнере

Срез, затрагивающий Dockerfile, ОС-зависимости рантайма или CI-сборку образа,
проверяется локальной docker-сборкой и пробами **до пуша**: BuildKit строже kaniko
и ловит то, что в CI падает тихо. Критерий рантайм-верификации — wiki
`concepts/cross-platform.md`; образы и CI-механика — wiki `topics/abdt.md`.

**Два случая:**

- **Дефолт платформы** — универсальный шаблонный Dockerfile (`dotnet-universal`,
  дефолт `USE_UNIVERSAL_DOCKERFILE`, ProtoOBP встроен). До пуша реально проверить:
  publish (шаг 1) и при необходимости сборку-зонд на доверенной базе (шаги 3–4);
  полный CI-образ появляется только после пуша — его смоук после пайплайна.
- **Проектный Dockerfile** — только при острой необходимости (рантайм-зависимость
  вне шаблонного образа; решение владельца, как git у llm-mcp-server): добавляется
  локальная сборка (шаг 2) с граблями ARG/фидов.

## 1. Publish как в CI

```bash
dotnet publish src/<Service>.Web/<Service>.Web.csproj -c Release -r linux-musl-x64 --no-self-contained -o <scratch>/publish
```

`-r` = `LIBC_RUNTIME` целевой базы: alpine → `linux-musl-x64` (выводится шаблоном).

## 2. Локальная сборка — частный случай: проектный Dockerfile

База — доверенные образы Harbor (`trustedimages/dotnet/{sdk,aspnet}:<версия>-alpine-abdt`).
Рантайм-зависимости, которых нет в доверенном образе (git, icu-libs, ca-certificates),
доставляются apk-слоем в проектном Dockerfile. Аргументы сборки — дословно `BUILD_ARGS`
из `common/common.yaml` шаблона (`IMG_HUB_URL=harbor.akbars.tech`, пути
`BUILDER/RUNTIME_IMAGE_PATH`, `SERVICE_PATH`, `SERVICE_NAME`, `SERVICE_POSTFIX`,
`LIBC_RUNTIME`, ...); эталонный список — README репозитория шаблонов.

### Грабли Dockerfile (BuildKit vs kaniko)

1. **ARG для `FROM` — только глобальные.** BuildKit резолвит `FROM` только из ARG,
   объявленных до первого `FROM`; kaniko прощает объявления внутри стадий. Все ARG,
   используемые в `FROM`, объявлять глобально (повторные объявления перед стадиями
   допустимы — конвенция шаблона под kaniko).
2. **ARG не наследуются между стадиями.** `RUN ln -s ${SERVICE_NAME}.${SERVICE_POSTFIX}.dll`
   в runtime-стадии получает пустые значения из builder-стадии → symlink на `..dll` →
   падение entrypoint (`exit 155`). Фикс: повторные `ARG SERVICE_NAME` /
   `ARG SERVICE_POSTFIX` в runtime-стадии.
3. **Кавычки вокруг кредов в RUN обязательны.** ARG подставляется текстово до запуска
   `/bin/sh`: пароль с `#` или пробелом без кавычек обрезается оболочкой (симптом —
   NU1101 на всех пакетах, включая публичные). Форма: `--password "${PKG_REPO_PASS}"`.

## 3. NuGet-реплика (локально ≡ nuget-group)

CI-фид `nuget-group` требует платформенных NEXUS-кредов (Vault); персональный доступ
к нему может отсутствовать (403) — это не ошибка Dockerfile. Эквивалент — пара фидов:

- `https://nexus.akbars.tech/repository/common-nuget-local/index.json` — корпоративные
  пакеты (креды из `NuGet.Config`, секция `packageSourceCredentials`; истёкшие креды
  дают NU1101/403 — проверяй фид запросом до сборки);
- `https://nexus.akbars.tech/repository/nuget.org-proxy/index.json` — публичные
  пакеты (анонимно).

Реплику собирать в scratch-копии дерева (tar без `.git`, `bin/`, `obj/`); правки
фидов — только в копии, коммит-файлы не менять.

## 4. Зонды образа

Только с явным `--entrypoint /bin/sh` — дефолтный entrypoint приложения съедает
аргументы:

```bash
docker run --rm --entrypoint /bin/sh <image> -c 'git --version; ls /usr/lib/libicu*.so.* | head -3; ls -la /etc/ssl/certs/ca-certificates.crt; readlink /app/service.runtime.dll'
```

Пробы: ОС-утилита, ради которой собирался образ (`command -v git`), ICU-библиотеки,
CA-бандл + hash-dir (`/etc/ssl/certs`), symlink `/app/service.runtime.dll` → реальная
dll, `TZ` / `BUILD_VERSION` / `BUILD_DATE`.

## 5. Запуск и функциональный смоук

`docker run` с конфигом/фикстурами через volume → `GET /health` = 200 Healthy,
`GET /health/full` для зависимостей (wiki `entities/abdt-monitoring.md`); логи старта
без globalization/ICU-исключений; функциональный смоук (HTTP/MCP-инструменты) по
чек-листу среза.

## 6. Мульти-сервис: docker compose

Когда проверяется межсервисный сценарий (настоящие образы, не моки; Testcontainers —
для интеграционных тестов с инфраструктурой, не для этого):

- compose-файл — в scratch (локальный артефакт) либо в репо, если сервис определяет
  compose для локальной разработки; каждый сервис — доверенный образ из Harbor или
  локально собранный (шаг 2);
- одна сеть; зависимости — `depends_on` + `healthcheck` с `condition: service_healthy`
  (не `sleep`-паузы); connection strings — по имени сервиса, не `localhost`;
- конфигурация сервисов — переменными compose (`environment` / `env_file`), **не Vault**: локально Vault не поднимаем, значения — фикстурные, без реальных кредов; валидация конфига при старте должна проходить на этих переменных. Если сервис всё равно требует Vault и падает на старте — это находка в test-report, а не повод тащить Vault в compose;
- сквозная проба (событие/запрос дошёл от A до B) — после health всех участников;
- уборка — `docker compose down -v`.

> **Оговорка:** сам порядок compose — родовой best practice, на платформенных образах
> не проверен; факты первого применения дополняют этот скилл.

## 7. Уборка

Останови контейнеры (compose — `down -v`), вычисти scratch, коммит-файлы не менялись;
находки (несовпадение ARG/фидов) зафиксируй в test-report среза.

## Checklist до пуша

- publish с `-r` из `LIBC_RUNTIME` базы — прошёл;
- (проектный Dockerfile) сборка с буквальными `BUILD_ARGS` шаблона — RC=0;
- зонды зелёные (утилита, ICU, CA, symlink);
- `/health` (+ `/health/full`) и функциональный смоук — зелёные.

## Источники

- трассы pipeline 906456 (jobs 8013609/8013617), master `cicd/gitlabci-templates` 082cf1d8;
- llm-mcp-server, `docs/tests/LLMWIKI-5/test-report.md` (раздел «Предпроверка CI-реплики (ci-sim)»);
- wiki: `topics/abdt.md` (механика `USE_UNIVERSAL_DOCKERFILE`, фиды),
  `concepts/cross-platform.md` (критерий рантайм-верификации).
