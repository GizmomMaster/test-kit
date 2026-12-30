---
type: topic
title: AI SDLC (aibars) — контракты: артефакты, git, CI, Jira
description: Детализация ai-sdlc — контракт артефактов задачи (CI validate-artifacts), git-модель ветвления (GitFlow + Jira), CI-контракт GitLab, статусная модель Jira
tags: [ai-sdlc, aibars, artifacts, gitflow, gitlab-ci, jira]
updated: 2026-12-30
sources:
  - https://kb.akbars.ru/spaces/BACKEND/pages/454646459/Draft+Модель+ветвления+для+AI+SDLC (Confluence 454646459, v17, Draft)
  - agent-pack canon (teamlead, tech-writer, commands/task-start) — сверено 2026-09-28
---

# AI SDLC (aibars) — контракты

> Детализация [[topics/ai-sdlc]]: формальные контракты конвейера — состав артефактов задачи,
> модель ветвления, CI-гейты и статусная модель Jira. Стадии и роли — на родительской странице.

## Контракт артефактов задачи (CI validate-artifacts)

Артефакты хранятся в каталогах с Jira-ключом: `docs/{requirements,plans,tests,reports}/<KEY>/` — обязательные; `docs/specs/<KEY>/` — рабочий артефакт, merge не блокирует. Имена файлов фиксированы, агентами не меняются:

| Каталог | Файлы |
|---|---|
| docs/requirements/<KEY>/ | requirements.md |
| docs/plans/<KEY>/ | plan.md, plan.status.md |
| docs/tests/<KEY>/ | test-cases.md |
| docs/reports/<KEY>/ | test-report.md, changes.md |

- В репозиторий передаются только контрактные файлы (плюс `docs/specs/<KEY>/` — рабочий артефакт). Всё остальное, что породил конвейер сессии (промежуточные отчёты, логи прогонов, диагностические файлы), — мусор с точки зрения репозитория: в git-индекс не включать и в `changes.md`/`plan.status.md` не упоминать. Состав стейджа перед коммитом сверять с этим контрактом и прецедентом прошлых задач в `dev` (инцидент LP-5525, 2026-10-30).
- `<KEY>` задаёт человек до старта агентов (analyst запрашивает до создания requirements, planner наследует из пути BRD, teamlead/code — из аргументов `/task-start`). **Агенты не изобретают ключи.**
- Единственная свобода имён — slug мелкого плана эпика (`docs/plans/<EPIC>/<slug>.plan.md`); маппинг slug→KEY фиксируется в мастер-плане.
- `changes.md` — замыкающий артефакт стадии разработки (готовит tech-writer): развёрнутый список изменений + отдельная секция «Описание MR» — очень краткая выжимка для GitLab по обязательному шаблону: строка «Сливаем <source> в <target>» + четыре блока «Что затронуто / Что сделано / Новые ключи / Миграции БД», без ссылок на BRD/спеки/номера требований; несколько репозиториев — блок на каждый, при зависимостях MR — порядок мержа. Team Lead включает эту секцию в финальный ответ пользователю, человек открывает MR по ней. Единый источник деталей шаблона и процедуры самопроверки — определение агента tech-writer (canon пака agent-pack).
- YAML-суммари в артефактах стадии 1 не допускается (потребителя во флоу нет). Исключение — намерение и матрица покрытия кейсов (YAML-блок «Намерение покрытия» в `docs/tests/<EPIC>/test-cases.md`, «Матрица покрытия» в `docs/tests/<KEY>/test-cases.md`): их читают агенты и CI-отчёт покрытия.
- Кейсы стадии 1 — `docs/tests/<EPIC>/test-cases.md` (ключ эпика; дизайн qa в сессии QA до согласования планов); после выгрузки в TestRail TC-xx в нём заменены на C-id, а для каждого среза создан `docs/tests/<KEY>/test-cases.md` (шаги кейсов + матрица); `docs/tests/**` коммитится отдельным MR в dev до первого `/task-start`. Мелкие планы кейсов не содержат.
- Лёгкий путь и research-спайки — тот же набор обязательных файлов с облегчённым содержанием.

## Git и ветвление (GitFlow + Jira)

- Модель: master (production) → dev (интеграционная) → `feature/PROJ-123-slug` (от dev); `bugfix/PROJ-456-slug` (от release или feature); `release/vX.Y.Z` (от dev); `hotfix/vX.Y.Z` (от master или release).
- Одна ветка на задачу (branch per task). master, dev, release/* — protected: прямые коммиты запрещены, merge принимает только maintainer, всегда `--no-ff`.
- Ветвление feature-ветки от другой feature — только после согласования с ответственными лицами (пара подзадачи: разработчик + QA) в Jira-задаче-родителе и явного подтверждения пользователя при запуске `/task-start`.
- Squash и rebase запрещены; история атомарная и осмысленная (без wip, fix typo).
- Коммит: ровно один Jira-ключ, совпадающий с веткой — `feat(PROJ-123): implement auth endpoint`. Коммиты в `feature/<EPIC>-planning` несут ключ эпика; коммиты подзадач — ключ своей подзадачи. Hook commit-msg проверяет для feature/* и bugfix/*; в release/* и hotfix/* ключ опционален.
- Revert — только на feature/bugfix/hotfix; откат слитого в protected — новая ветка bugfix/hotfix с коммитом-отменой.
- Полная модель — корпоративный стандарт: https://kb.akbars.ru/x/2TSyCQ

## CI-контракт (GitLab CI)

- `validate-artifacts`: наличие requirements.md, plan.md + plan.status.md, test-cases.md, test-report.md, changes.md в `docs/*/<KEY>/`; провал блокирует merge. `docs/specs/<KEY>/` в контракт не входит.
- `build-and-test`: `dotnet build`/`dotnet test` + ABDT Quality Gates (Roslyn-анализаторы, нулевые предупреждения — условие слияния). Детали — [[topics/abdt]].
- Ручное тестирование — человек с агентом qa на стадии приёмки, в CI не входит.
- Отчёт покрытия для QA (CI сервиса, вводится SRE): после тестовых job'ов — `coverage-report.html`/`coverage-report.json` по кейсам задачи (матрица + результаты тестов + названия кейсов из TestRail только на чтение); merge не блокирует, в TestRail не пишет.

## Статусная модель Jira

To Do → In Progress (аналитик взял эпик) → Ready for Merge (test-report.md закоммичен человеком) → In Review (MR создан, вебхук) → Done (merge в dev, вебхук). In Review → In Progress — возврат при багах от приёмки или ревью. Для подзадач полного каскада: согласована → «Готово к разработке», пара начала работу → «Разработка».

## Связанные страницы

- [[topics/ai-sdlc]] — стадии, роли, шаги согласования, лёгкий путь
- [[topics/abdt]] — Quality Gates, CI/CD
- [[topics/code-review]] — процесс ревью кода
