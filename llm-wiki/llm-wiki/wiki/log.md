---
type: log
title: Wiki Change Log
description: Append-only журнал изменений wiki — активные записи с 2026-11-04; история 2026-H2 — в архиве log-2026-h2.md
tags: [log, audit]
updated: 2026-12-30
sources: []
---

# Wiki Change Log

> Append-only. Формат: `## [YYYY-MM-DD] type | description` — компактные записи:
> ingest ≤ 5 строк (что/откуда/куда), lint ≤ 3 строки (вердикт + счётчики + ссылка на отчёт
> `docs/reports/`), edit ≤ 4 строки. Детали — [[contributing]], §3.2.
> Исторические записи 2026-07-17..2026-11-03 — архив: [[log-2026-h2]].

## [2026-11-04] edit | topics/testing.md, entities/coverlet.md -> автопорог CI (Quality Gate) 30% для unit-тестов
Уточнение владельца: wiki держала ориентир качества набора Branch Coverage 70–80% как единственное число, фактический преграждающий порог CI — Quality Gate (30% для unit-тестов, растёт со временем). В testing.md (п. Code Coverage и критерий качества набора) и coverlet.md (цель) добавлено разведение: 70–80% — ориентир качества, порог CI — в конфигурации QG. updated: testing 2026-10-14 -> 2026-11-04, coverlet 2026-09-23 -> 2026-11-04.

## [2026-11-04] edit | wiki/* -> оптимизация под лимит MCP-канала 20 КиБ (план docs/plans/2026-11-03-wiki-mcp-20kb-optimization.md)
log.md (167 КБ) -> архив log-2026-h2.md + новый log.md (LF). Сплиты (+14 страниц, все GREEN): testing, rest-api, adapter, ai-sdlc, abdt-livebpm, abdt-lightbpm, abdt-generators, abdt-rate-limiting, story-decomposition, code-review. index.md переписан (summaries -> ключевые слова, 13.9 КиБ serialized, YELLOW). scripts/wiki-size.sh (serialized-замер: green 16 КиБ / yellow 18 / red >18; index green 12) встроен в lint-wiki.sh (check 6). contributing.md §3.2/§4/§7: бюджеты, процедура сплита, прогрессивная структура, EN-фолбэк, анти-паттерн >16 КиБ. Счётчики AGENTS.md/README: 24/39/22. Отчёт: docs/reports/wiki-size-2026-11-04.md.

## [2026-11-04] lint | /lint-wiki (scripts/lint-wiki.sh + page-size gate)
PASS: schema 90/90, orphans 0, broken 0 (history-only 4 — только в архиве), счётчики 24/39/22 (AGENTS+README), page-size: 88 GREEN / 1 YELLOW (index) / 0 RED / 1 EXEMPT. Отчёт: docs/reports/wiki-size-2026-11-04.md.

## [2026-11-10] edit | MCP-верификация после мержа feature/wiki-20kb-budget в master (f3b7c8f)
Чек-лист отчёта §5 пройден: wiki_read topics/ai-sdlc.md без «Warning: truncated»; wiki_read topics/testing-stack.md → 200 целиком; wiki_index читается до конца (хвост — архив log-2026-h2). Задача 20 KiB закрыта.

## [2026-11-13] lint | Sixteenth lint pass (90 стр.; отчёт docs/reports/lint-2026-11-13.md)
PASS: schema 90/90, orphans 0, broken 0 (history-only 4 — только в архиве), счётчики 24/39/22 (AGENTS+README), page-size: 84 GREEN / 5 YELLOW / 0 RED / 1 EXEMPT; code/API drift и coverage gaps — N/A (глобальная wiki, нет кодовой базы). Warning исправлен: counter drift overview.md topics 19 -> 24 (сплиты 2026-11-04 не попали в overview; бамп AGENTS/README был), updated 2026-09-04 -> 2026-11-13. Info: WIP без log-entry (topics/language.md + запись 2026-11-10 в самом log.md не закоммитены); 9 дн. с последнего lint.

## [2026-11-16] edit | concepts/solution-scale.md создана (решение владельца: YAGNI/SRP — основные принципы проектирования и кодирования; дефолт „как в шаблоне“, отклонение — только BRD); входящие ссылки — topics/architecture.md, topics/code-review-checklist.md §3.1; index — строка Concepts

## [2026-11-18] edit | index.md — summary topics/overview.md дополнен указателем на «Проверку фактов о библиотеках» (лестница источников): смоук-гейт эпика canon-implementability-guard — страницу-дом лестницы не открыл ни один агент (0/4, qwen27bx4); причина — discoverability (summary не упоминал лестницу); повторный смоук после фикса

## [2026-11-18] lint | Seventeenth lint pass (91 str.; report docs/reports/lint-2026-11-18.md)
PASS: schema 91/91, orphans 0, broken 0 (history-only 4 — archive only), counters 24/39/23 (AGENTS+README), overview up-to-date. Info: WIP uncommitted (concepts/solution-scale.md untracked; M: index, log, overview, ai-sdlc, architecture, code-review-checklist, code-review, language, AGENTS, README); 5 дн. с последнего lint.

## [2026-11-20] edit | topics/overview.md -> лестница источников Abdt*-пакетов: соседний модуль репо-группы перед abdt-gitlab
Факт LP-5306 (2026-11-19/20): tester-ребёнок выжег 2.8M токенов на рекурсивных grep по кэшу NuGet, родитель в ручном добивании декомпилировал DLL контрактов (ilspy) — при исходниках в соседнем модуле репо-группы; шаг «локальные исходники» в лестнице не был назван нигде. updated: 2026-10-29 -> 2026-11-20. Изменение согласовано владельцем (harness-optimizer, прогон 8-б).

## [2026-11-24] lint | Eighteenth lint pass (91 стр.; отчёт docs/reports/lint-2026-11-24.md)
FAIL (page-size gate): index.md serialized 14 457 Б — RED (> 14 336, WIP-правки 2026-11-16/18); требуется компактация/сплит index — с подтверждения владельца. Остальное: schema 91/91, orphans 0, broken 0 (history-only 4), счётчики 24/39/23, page-size GREEN 84 / YELLOW 5 / RED 1 / EXEMPT 1; stale claims/overview — ок. Info: WIP без коммита — 11 файлов + 3 untracked, диффы сверены с log (11 дней).

## [2026-11-24] edit | index.md — компактация до GREEN (11 827 serialized) + декомпозиция сервисных данных
Компактация summaries (routing-ключевые слова сохранены), текст ссылок — имя без .md, строки журналов убраны из Meta (log.md достижим из AGENTS.md/contributing — не маршрутизационная страница). Дубли скиллов удалены: entities/testrail-api.md (эндпоинты/грабли TestRail — скилл testrail-api agent-pack) и raw/api/testrail.md; ссылки разведены в testing.md/testing-stack.md на скилл и [[topics/testing-stack]]. Счётчик entities 39 -> 38 (AGENTS+README). MCP-верификация — после мержа (сервер отдаёт master).

## [2026-11-24] edit | concepts/lazy-section-loading.md удалена; docs/ снят с git-трекинга
lazy-section-loading — дубль механики routing/lazy-loading из refs/wiki-schema.md agent-pack (проверено: пп. 13/22/40/78/129); счётчик concepts 23 -> 22 (AGENTS+README), ссылка из overview.md убрана. docs/plans/ + docs/reports/ (12 файлов) — служебные артефакты локального клона, .gitignore + git rm --cached: шум в MCP-корпусе (101 стр. вместо 90) уходит после мержа; ссылки из log.md — указатели на локальные файлы владельца.

## [2026-11-24] ingest | staged diff (feature/wiki-20kb-budget) -> index.md, concepts/solution-scale.md, topics/{ai-sdlc,architecture,code-review,code-review-checklist,language,overview,testing,testing-stack}, AGENTS.md, README.md
Verification via scripts/lint-wiki.sh: schema 89/89, orphans 0, broken 0, счётчики 24/38/22 совпадают, page-size GREEN 83 / YELLOW 5 (max entities/abdt-livebpm.md 16751 Б) / RED 0. Новая страница [[concepts/solution-scale]] со ссылками из architecture/code-review-checklist/index. Замыкает FAIL Eighteenth pass (index RED).

## [2026-11-24] ingest | Confluence 379149417 (Abdt.Infrastructure.Monitoring, v30) -> entities/abdt-monitoring.md
Дополнение первичного ingest (по исходникам GitLab 556, 2026-09-24): источник-URL добавлен в sources; новые факты — назначение/ограничения роутов (/health = readiness/liveness, только факт старта; /health/full — вызов из других сервисов запрещён, лавина), порядок UseAutoHealthChecks до UseLogging, кастомизации (Skipped, точечный IgnoreCertValidation, HttpHealthEndpoint "?wsdl", свой IHealthCheck + AddCheck), workflow вклада (MR, Directory.Build.props UP, changelog, ServiceTemplate, ветка master). updated 2026-09-24 -> 2026-11-24. Противоречий с исходниковым ingest не найдено (дефолты HealthCheckOptions совпадают). Discoverability: title/description/tags усилены ключами healthcheck/хелсчеки/readiness/liveness/zabbix (имя пакета не отражает содержание — факт в шапке страницы; wiki_search «healthcheck» — страница первая).

## [2026-11-26] edit | topics/coding-standards.md, topics/documentation.md -> запрет «истории фикса» и частных данных в комментариях
Из сессии LP-5481 (Abdt.LiveBpm): агент вносил в комментарии кода историю решения («было/стало», «исходная проблема: …») и частные примеры (crmId) — четыре коррекции владельца за сессию; правило «пересказ что» покрывало случай лишь косвенно. В coding-standards («Комментарии и самодокументируемость») и documentation («Чего избегать») добавлены явные запреты: история изменений/причина последнего решения — в changes.md/MR; реальные crmId/ФИО/реквизиты — только обезличенные синтетические значения. updated: coding-standards 2026-10-08 -> 2026-11-26, documentation 2026-10-06 -> 2026-11-26.

## [2026-11-26] edit | topics/testing.md, testing-stack.md, ai-sdlc.md, ai-sdlc-contracts.md -> покрытие кейсов TestRail автотестами разработчиков
Метка `Trait("TestRail", "C<id>")` — разрешённое исключение из запрета трассировки; шкала покрытия по шагам (покрыт / логически / не покрыт; ПОЛНОСТЬЮ/ЧАСТИЧНО/НЕТ, «не оценено» ≠ НЕТ).
Стадия 1: analyst → qa (дизайн кейсов) → planner (намерение покрытия, YAML) → выгрузка qa после заведения подзадач; стадия 2: AT-xx, метки, матрица по факту; стадия 3: облегчённая приёмка, отчёт покрытия pipeline.
Исключение для YAML-матрицы в контракте артефактов; BaseApiTest — подпись «API-тесты» вместо «TestRail». Источник: agent-pack OpenSpec change testrail-autotest-coverage.

## [2026-11-28] edit | topics/testing.md -> изменение кейса TestRail после написания тестов
OpenSpec testrail-autotest-coverage, D24: правка кейса агентом qa сбрасывает факт покрытия в «не оценено», tester сверяет тесты по метке; таблица решений по изменённому шагу — agent-pack refs/tester/coverage.md §7. updated: 2026-11-26 -> 2026-11-28.

## [2026-12-30] edit | topics/ai-sdlc.md, topics/ai-sdlc-contracts.md -> порядок стадии 1 по ревью testrail-autotest-coverage (E4-д)
Доступы агента = доступам человека, TestRail только у QA: стадия 1 — analyst → planner (предварительная оценка автотестов) → qa «дизайн» отдельной сессией QA-человека (поиск кейсов, раскладка по срезам, намерение `intent` в test-cases.md эпика) → согласование планов.
Выгрузка создаёт файл среза docs/tests/<KEY>/test-cases.md (шаги кейсов + матрица, `final_in` для кейса на стыке срезов); docs/tests/** — отдельным MR до первого /task-start. Раздел «Покрытие кейсов» из мелких планов убран. updated: 2026-11-26 -> 2026-12-30.

## [2026-12-30] ingest | concepts/test-case-coverage.md (новая) — норма покрытия кейсов TestRail автотестами
OpenSpec testrail-autotest-coverage, D27–D30: шкала по шагам, статус кейса, объём приёмки, красный CI, консолидация тестов, повтор и карантин нестабильных тестов, источник правды и гейт «метка ↔ матрица», контракт матрицы для CI-джобы — в одном месте.
topics/testing.md и topics/ai-sdlc.md: пересказ нормы заменён ссылкой. index + счётчики concepts 22 → 23 (AGENTS, README).
