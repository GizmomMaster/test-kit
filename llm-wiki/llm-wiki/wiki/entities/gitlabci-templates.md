---
type: entity
title: GitLab CI Templates — экосистема корпоративных CI/CD-шаблонов
description: Три слоя (Components / gitlabci-templates / проектный .gitlab-ci.yml), агрегаторы подключения, helm-шаблон OCOD/RCOD, правила подключения и версионирования
tags: [gitlab, ci-cd, templates, components, helm, k8s, ansible]
updated: 2026-10-29
sources:
  - https://kb.akbars.ru/spaces/CKRENI/pages/144148528/
  - https://kb.akbars.ru/spaces/CKRENI/pages/184736045/
  - https://gitlab.akbars.tech/cicd/gitlabci-templates
  - https://gitlab.akbars.tech/cicd/gitlabci-templates/-/blob/master/README.md
  - https://gitlab.akbars.tech/abdt/servicetemplate/-/blob/master/Content/.gitlab-ci.yml
  - https://gitlab.akbars.tech/cicd/components
  - https://gitlab.akbars.tech/cicd/helm-templates
---

# GitLab CI Templates — экосистема корпоративных CI/CD-шаблонов

> Страница пайплайна ABDT-сервиса (стадии, флаги, деплой по стендам) — [[topics/abdt]].
> Здесь — архитектура самих шаблонов: из чего состоит, где лежит, как подключать.

## Три слоя архитектуры (Confluence 184736045)

| Слой | Репозиторий / путь | Ответственность | Версионирование |
|------|--------------------|-----------------|-----------------|
| Components | `cicd/components` (группа, компонент = отдельный репозиторий) | Атомарные CI/CD-задачи (build, deploy, tests, vault, sign, …) — **исполняемая логика «что» запускается** | Semantic versioning через теги; подключать только стабильный тег |
| Templates | `cicd/gitlabci-templates` | Глобальные переменные, Vault, badges, rules — **«как» и «когда» применять логику компонентов** | Ветка `master` (рекомендуется) / тег |
| Project | `.gitlab-ci.yml` в репозитории сервиса | Подключение шаблона через `include` | Тег |

Инвариант: разделение «что» (components) от «как/когда» (templates). Проект не пишет джобы сам — только включает агрегатор и задаёт переменные.

## Репозитории экосистемы (Confluence 144148528 — навигационный хаб)

- `cicd/gitlabci-templates` — шаблоны пайплайнов и джоб: сборка, тестирование, доставка кода на стенды; рассчитаны на SRE/QA/разработчиков продуктовых команд.
- `cicd/components` — группа из ~20+ репозиториев-компонентов: `build`, `deploy`, `unit-test`, `integrationtests`, `autotests`, `quality-gate`, `appsec`, `vault`, `sign`, `retag`, `monitoring`, `notifications`, `docs`, `ansible`, `git`, `android`, `ai-agent`, `release-ticket`, `frontend-metrics`, `judge`, `toolkit`, `common`, `vault-connection-parser`.
- `cicd/helm-templates` — эталонный Helm chart для деплоя микросервисов (см. ниже).
- `abdt/servicetemplate` — эталонный сервис-шаблон; его `Content/.gitlab-ci.yml` — канонический пример подключения (Confluence 144148528, README gitlabci-templates).

## Структура репозитория gitlabci-templates (Confluence 184736045)

- `gitlabci/` — **агрегаторы для подключения**: `deploy_k8s.yaml`, `deploy_stageless_k8s.yaml`, `deploy_ansible.yaml`, `deploy_windows.yaml`, `publish_nuget.yaml`.
- `build/` — `build-image`, `build-nuget`, `build-dotnet-tarball`, `build-dotnet-windows`, `dotnet-client`, `dotnet-contracts`, `trusted-images`, `gitlabci-utilitary`.
- `checks/` — `qualitygates`, `appsec`, `appsec_image`, `megalinter` (+ template).
- `tests/` — `dotnet-unittest`, `dotnet-integrationtest`, `autotests` (есть java-пример).
- `deploy/` — по-стендовые файлы: `k8s/` (dev, stage, prod, card-dmz, prod-dmz, stage-dmz, stageless-варианты, helm), `ansible/` (dev, stage, prod, card-dmz), `windows/` (dev, stage, prod).
- `common/` — `common.yaml` (глобальные переменные), `rules.yaml`.
- `vault/` — `vault-template.yaml` (секреты джоб из Vault).
- `docops/` — `after-deploy`, `badges`, `docs`; `observability/` — `grafana(-template)`, `notify-express`.
- `dockerfiles/dotnet-universal` — универсальный Dockerfile платформы (при `USE_UNIVERSAL_DOCKERFILE` перезаписывает проектный — детали и грабли в [[topics/abdt]]).

## Быстрый старт — подключение шаблона

Канонический `.gitlab-ci.yml` сервиса (ServiceTemplate, `Content/.gitlab-ci.yml`):

```yaml
include:
  - project: 'cicd/gitlabci-templates'
    ref: master
    file:
      - gitlabci/deploy_k8s.yaml
variables:
  INTEGRATION_TESTS_ENABLED: true
  dotNET_VERSION: '10.0'
```

Альтернативные агрегаторы (тот же `include`-блок, другой `file`):

| Агрегатор | Когда |
|-----------|-------|
| `gitlabci/deploy_k8s.yaml` | Деплой в Kubernetes (дефолт) |
| `gitlabci/deploy_stageless_k8s.yaml` | K8s **без stage** — только для непродакшен-сервисов |
| `/gitlabci/deploy_ansible.yaml` | Деплой через ansible |
| `/gitlabci/deploy_windows.yaml` | Деплой на Windows-ВМ |

Правила (Confluence 184736045, README gitlabci-templates):

- Рекомендуемый ref — ветка `master` из gitlabci-templates.
- Перед запуском пайплайна проверить, что **все переменные, используемые джобами, определены**; корректные значения — через SRE своей команды/хаба.
- Компоненты (если подключаются напрямую) — только на **стабильном semver-теге**, не на ветке.

## helm-templates (cicd/helm-templates)

Стандартизированный Helm chart для деплоя микросервисов с поддержкой **одновременного разворачивания в двух кластерах: OCOD (основной) и RCOD (резервный)**; отдельные конфигурации на окружения test / preprod / prod.

Структура эталона `example-microservice/`: `templates/` (K8s-ресурсы), `tenant-test/env-dev.yaml`, `tenant-preprod/env-stage.yaml`, `tenant-prod/env-prod.yaml` (OCOD) + `env-prod-rcod.yaml` (RCOD), `Chart.yaml`.

Внедрение: скопировать `example-microservice` в репозиторий сервиса и переименовать в имя микросервиса — это же имя задаётся в applicationSet как `appName`.

## Переменные пайплайна

- `REGISTRY_LOGIN` / `REGISTRY_PASSWORD` — задаются **на уровне группы в GitLab** (не в проекте).
- Остальные глобальные переменные — в `common/common.yaml`; полная таблица (values + описания) — автогенерируемый [README gitlabci-templates](https://gitlab.akbars.tech/cicd/gitlabci-templates/-/blob/master/README.md).
- Значимые дефолты из таблицы: `BUILDER_IMAGE_PATH: common-docker-local/trustedimages/dotnet/sdk`, `BUILDER_IMAGE_TAG: ${dotNET_VERSION}-alpine-abdt` (доверенные образы — [[topics/abdt]]), `AUTOTESTS_ENABLED: 'false'`, `ADDITIONAL_KANIKO_ARGS`.

## Разработка самих шаблонов

Изменения шаблонов — по задачам в OEIR (тип Team Enabler, метки ci/cd + DevOps); ветвление `dev → feature/<name> → dev → master`; слияния в dev и master — только через MR; MR в dev обязан описывать изменения и содержать ключ Jira (README gitlabci-templates).
