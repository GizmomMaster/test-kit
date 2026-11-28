---
type: report
title: Своё расширение subagents для pi — критический анализ
status: draft
date: 2026-10-05
tags: [pi, subagents, decision]
---

# Своё расширение subagents для pi — критический анализ

> Задача: решить, нужно ли нам своё расширение субагентов, объединяющее идеи
> трёх источников (nicobailon/pi-subagents, tintinweb/pi-subagents, пример в pi).
> Стадия — только анализ, до кода.

## 1. Проверка предпосылок

Заявленная предпосылка: «мы используем форк nicobailon, форк давно не
обновлялся, есть риск поломки, но у него отличная UI-поддержка».

Факты меняют картину в трёх местах:

1. **tintinweb — не форк nicobailon.** Оба репозитория `fork: false`, кодовая
   база независимая, созданы с разницей в 2 месяца (nicobailon — 2026-01,
   tintinweb — 2026-03). Это две разные реализации с одинаковым именем:
   - `nicobailon/pi-subagents` — async-делегация: артефакты, session sharing,
     FleetView, watchdog, missions, tool activation.
   - `tintinweb/pi-subagents` — порт субагентов Claude Code: тул `Agent`
     (contract = Claude Code), `SubagentWorkflow` (vm-песочница, журнал,
     resume, worktree-изоляция), fleet UI, steering, шедулинг, RPC.
   Поэтому «вернуться на оригинал» — это не обновление, а смена контракта.

2. **«Давно не обновлялся» — преувеличение, но тренд тревожный.**
   Последний релиз `@tintinweb/pi-subagents` 0.19.0 — 2026-08-27 (~5 недель),
   последний коммит в master — 2026-09-03 (1 месяц, 1 коммит — фикс #283,
   не выпущен). 137 открытых issue. Работает на pi 1.0.0 (проверено нашей
   сессией). Риск не «сломалось сегодня», а «сломается на следующем breaking
   change pi, и чинить будет некому».

3. **Проблему уже решает экосистема форков.** На npm живые хард-форки той же
   кодовой базы:
   - `@gotgenes/pi-subagents` 23.0.0 (2026-10-03) — hard fork, peerDeps
     pi >=1.0.0, ~994 теста, typed service + lifecycle events;
   - `@nklisch/pi-subagents` 18.2.0 (2026-09-08) — fork с lifecycle interception;
   - `@jopqior/pi-subagents` 5.0.0 (2026-10-03) + отдельный model-selector UI;
   - `@wenxicai/pi-subagents` 0.19.2 (2026-08-30).
   И отдельно `pi-subagents` (nicobailon) 0.75.0 (2026-10-02), 3838★,
   6 открытых issue — самый живой проект, но с другим контрактом.

## 2. Что реально использует agent-pack от tintinweb

Инвентаризация точек интеграции (файлы — в репо пака):

| Точка | Файл | Что завязано |
|-------|------|--------------|
| Зависимость + точка входа | `package.json` (`@tintinweb/pi-subagents` 0.19.0, exact pin) | `dist/index.js` в `pi.extensions` |
| Smoke-тест | `test-smoke.js` | pin версии 0.19.0, существование dist, parsing |
| Глобальные настройки | `scripts/setup-subagents.js`, `pi/extensions/deps-guard` | `~/.pi/agent/subagents.json`: `disableDefaultAgents`, `fallbackSubagent: "none"` — формат настроек tintinweb |
| Мост «ребёнок → человек» | `pi/extensions/ask-bridge`, `pi/extensions/tools` | определяет child-сессию по `parentSession` в session header — семантика tintinweb (`agent-runner.ts:974`) |
| Гвард делегации | `pi/extensions/agent-guard` | полагается на нативный enforcement `allowed_subagents` в tintinweb |
| Генератор | `scripts/generate.ps1` (`$PiToolMap`) | `ext:`-селекторы под синтаксис tintinweb; «bare entries считаются built-in» — их правило; `{{TOOL_DELEGATE}}` → `Agent` |
| Canon-агенты | `canon/*.md` | frontmatter `tools:`, `subagents:`, `skills:` — часть ключей читается tintinweb (`skills:` preload) |
| Тул-контракт | все primary-агенты | `Agent` c параметрами tintinweb: `resume`, `steer_subagent`, `isolated`, `inherit_context`, `isolation`, `schedule` |
| SubagentWorkflow | сессии | детерминированные workflow-прогонов (harness-optimizer и аналитика), ~5k токенов tool-spec |

## 3. Критика идеи «пишем своё расширение из трёх источников»

### Против (сильные)

1. **UI — самое ценное и самое дорогое.** У tintinweb UI — это ~десяток TUI
   модулей (agent-widget, fleet-list, conversation-viewer, workflow-диалоги,
   цвета, трекинг ширины, truncate-краши — см. changelog #263, #255, #168).
   Это месяцы полировки на живых issue. Писать это заново — терять главное,
   ради чего держим форк. Пользователь сам называет UI форка «отличной
   поддержкой ui» — то есть ценность, которую надо воспроизвести, максимальна.

2. **SubagentWorkflow — отдельный большой проект.** vm-песочница с
   детерминизмом, журнал resume, prefix-реплей, gate, schema-constrained
   сэмплинг. Порт «идеями» = третья реализация контракта Claude Code.

3. **Мы уже пятая команда на этом пути.** gotgenes, nklisch, jopqior, wenxicai
   уже сделали hard-fork tintinweb. Своё «объединение идей» повторит их путь
   без их мотивов. У нас нет требований, которые не закрывается ни одним из
   существующих вариантов.

4. **Стоимость владения.** pi выпускает Breaking Changes каждые 1–2 недели
   (0.80.x…1.0.0 — постоянные секции Breaking). Сейчас за совместимость
   отвечают чужие мейнтейнеры. Своё расширение = мы чиним каждое breaking
   change pi сами, навсегда. Это ровно та ноша, от которой уходим.

5. **Интеграции пака уже написаны под контракт tintinweb** (см. §2). «Своё»
   придётся либо совместить с этим контрактом (тогда зачем новое?), либо
   переписать ask-bridge/agent-guard/генератор (тогда цена — как у миграции
   на nicobailon, только ещё и код писать).

### За (честно)

1. **Контроль**: можно вырезать шедулинг, RPC, mention-clone, memory —
   уменьшить поверхность и контекст. Но это же делает gotgenes — уже сделано
   за нас.
2. **Пример pi показывает, что ядро дешёвое**: ~1200 строк дают
   subprocess-агентов, стриминг, параллель, цепочки. Но у примера нет:
   steering, resume, allowlist-энфорса, worktree, child-сессий с расширениями
   (наш ask-bridge не заведётся), и UI там-inline, а не fleet.
3. **Независимость от чужих приоритетов** — но её же даёт вендоринг.

### Вывод по идее

Писать своё с нуля — худший вариант по цене/риску: максимум кода, максимум
владения, потеря проверенного UI. Идея «объединить идеи трёх источников»
скрывает, что «идеи» — это 12.5K строк работающего кода, а не паттерны.
Рациональное зерно в идее есть, но реализуется не переписыванием, а
выбором носителя этих идей (§4).

## 4. Варианты

| Вариант | Суть | Цена | Риск | UI | SubagentWorkflow |
|---------|------|------|------|----|------------------|
| A. Остаться на tintinweb 0.19.0 + форк в свою организацию (zero-change) | Форкнуть репо сейчас, менять только при поломке pi | часы | низкий сейчас, наш ответ при поломке | ✓ полный | ✓ |
| B. Вендоринг кода в пак | Включить исходники tintinweb как наше расширение | 0.5–1 день + вечная поддержка | средний (мы = мейнтейнер) | ✓ | ✓ |
| C. Миграция на gotgenes (или nklisch) | Сменить пакет, чинить контрактные отличия | 1–3 дня + регресс | низкий-средний | ✓ частично (часть UI вырезана) | ✗ (вырезан; смотреть @agwab/pi-workflow) |
| D. Миграция на nicobailon 0.75.0 | Смена контракта: тул `subagent`, config.json, свои built-ins | ~недели (ask-bridge, agent-guard, генератор, canon) | средний (проект живой, но чужие рельсы) | ✓ свой FleetView | свой (не Claude Code-контракт) |
| E. Своё расширение (исходная идея) | Объединение идей трёх источников | недели + вечная поддержка | высокий (новый код) | ✗ писать заново | ✗ заново |

Дополнительные соображения:

- **A** не требует кода вообще: MIT позволяет форк; мы уже имеем exact-pin и
  smoke. Главный плюс — исходники всегда под рукой, ответ на «а вдруг сломается».
- **B** имеет смысл, только если мы хотим нести поддержку сознательно (как
  уже сделали с todo-drift). Это 12.5K строк в нашем репо.
- **C** — единственный путь к «поддерживаемому кем-то» без смены контракта
  кардинально. Но: тул переименован (`subagent` вместо `Agent` — правка
  `generate.ps1` + тексты), `skills:`/`memory:`/`isolated`/`allowed_subagents`*
  выпилены, worktree — отдельным пакетом, UI-часть вырезана (тот самый
  «отличный UI» сокращён), SubagentWorkflow отсутствует. (*) — requires verification.
- **D** — самый живой проект с богатым UI (FleetView, doctor, guide), но это
  другой продукт: наш ask-bridge и agent-guard переписывать, контракты
  canon-агентов пересматривать. Это уже не «замена зависимости», а миграция
  харнеса.
- **E** — отклоняем (см. §3).

## 5. Рекомендация

1. **Не писать своё расширение сейчас.** Отклонить исходную идею в форме
   «сделаем своё из трёх источников».
2. **Сделать сегодня (вариант A):** зеркалировать tintinweb/pi-subagents в
   свою организацию (GitLab/GitHub) — страховка от исчезновения, 0 изменений
   в коде. Опционально: cherry-pick не выпущенного фикса #283.
3. **Держать как план Б:** при первом же конфликте с breaking change pi —
   решать между вендорингом (B) и миграцией на gotgenes (C) по факту
   конкретного поломанного API.
4. **Отдельно (не спеша):** аудит `workflowsEnabled` — если
   SubagentWorkflow реально не используется в прогонах, отключение вернёт
   ~5k токенов системного промпта (changelog 0.19.0). Если используется —
   фактор в пользу A/B против C.
5. **Идеи nicobailon и примера pi** использовать не как код, а как бэклог
   для эволюции: tool activation (экономия контекста), `/subagents-doctor`
   (диагностика настройки), safety-режимы. Их можно добавлять в вендоренную/
   форкнутую копию точечно, когда понадобятся.

## 6. Что проверено, а что нет

Проверено фактами:
- Свежесть и статус обоих репозиториев и npm (даты релизов/коммитов).
- Тул-контракт текущей сессии воспроизводит Agent/SubagentWorkflow tintinweb 0.19.0.
- Точки интеграции пака (§2) — по файлам и строкам.
- pi 1.0.0 не имеет built-in subagent-тулов (docs/dist чистые); пример —
  `examples/extensions/subagent` (~1200 строк, subprocess-модель).
- gotgenes: pi >=1.0.0, тул `subagent`, вырезаны workflows/schedules/RPC/memory/skills.

Требует проверки при выборе варианта C:
- `allowed_subagents` и `parentSession` в коде gotgenes (наш agent-guard и ask-bridge).
- `@agwab/pi-workflow` как компаньон для workflow над fork-ядром.
- Судьба `skills:` frontmatter в canon-дистрибутивах.

## 7. Дополнение: проверка gotgenes 23.0.0 в коде (после ревью)

Скачан tarball `@gotgenes/pi-subagents` 23.0.0, проверены интеграционные точки
нашей надстройки primary-agent:

| Требование надстройки | gotgenes 23.0.0 | Доказательство |
|---|---|---|
| `parentSession` в заголовке child-сессии (ask-bridge) | ✓ | `src/lifecycle/create-subagent-session.ts`: `newSession({ parentSession: ... })` |
| Тул делегации с `subagent_type` | ✓ (имя `subagent`, не `Agent`) | `src/tools/agent-tool.ts` |
| Кастомные агенты из `~/.pi/agent/agents` | ✓ + читает и project `.pi/agents` (tintinweb — только глобальный) — behavioral change, вопрос доверия к репо | `src/config/custom-agents.ts` |
| `tools:` с расширенными тулами | ✓, но другой синтаксис: имена/паттерны сопоставляются с тулами родителя (`expandMcpToolPatterns`); `ext:`-селекторы tintinweb не поддержаны — правка `$PiToolMap` в генераторе | `create-subagent-session.ts:243` |
| Дети наследуют расширения (agent-guard, ask-bridge в ребёнке) | ✓, есть `excludedExtensionPackages` | комментарий в `create-subagent-session.ts` |
| `allowed_subagents` (запрет вложенной делегации) | ✗ — вырезан; agent-guard страхует основную сессию, вложенную не страхует (при явном `tools:`-списке у чистых субагентов тул делегации и так не выдаётся) | grep по src — 0 совпадений |
| `SubagentWorkflow`, шедулинг, `memory:`, skills preload | ✗ — вырезаны | README, comparison doc |
| UI | widget + `/subagents:sessions` есть; fleet-list/conversation-viewer/workflow-диалоги сокращены | README «removed UI surfaces» |

Также: наш agent-guard уже проверяет оба имени тула (`Agent` \|\| `subagent`) —
переименование для него не проблема. Сохранённых workflow у нас нет
(`~/.pi/agent/workflows`, `.pi/workflows` пака отсутствуют) — потеря
SubagentWorkflow означает потерю возможности, а не существующих прогонов;
зато отключение неиспользуемого тула вернёт ~5k токенов контекста.

Итог по варианту C: миграция на gotgenes технически возможна за 1–3 дня,
главные потери — workflow-движок, шедулинг и часть UI; главный выигрыш —
живой мейнтейнер и pi 1.0.0 из коробки.

## 8. Дополнение: обзор альтернатив из каталога pi.dev (npm, 5354 пакета)

Прошерстено по «subagent / orchestration / workflow / fleet». Полный рейтинг
по загрузкам (npm downloads/мес, 2026-10-05):

| Пакет | DL/мес | Версия/свежесть | Модель | Вердикт для нас |
|---|---|---|---|---|
| **pi-subagents** (nicobailon) | **593K** | 0.75.0, релизы каждые дни | свой контракт: тул `subagent` c action’ами, async-first | **Главный кандидат «не-Claude» ядра**, см. ниже |
| pi-background-tasks | 115K | 2.6.9 | фоновые shell + read-only делегаты | другой фокус; не замена ядра |
| gentle-pi | 34K | активно | харнес поверх субагентов (TDD, review) | идеи, не ядро |
| @tintinweb/pi-subagents | 33K | 0.19.0, спит | Claude Code-порт (наш текущий) | база сравнения |
| @kontextmind/kxm | 28K | живой | отдельный dashboard-продукт | тяжеловес, не drop-in |
| **@quintinshaw/pi-dynamic-workflows** | 26K | 3.13.1 | самодостаточный движок workflow: `agent()/parallel()/pipeline()/verify()/judgePanel()/gate()/checkpoint()`, journal-resume, cost accounting, /workflows TUI | **Лучший движок оркестрации**; сам спавнит сессии, agentType-диспетчеризация на наши canon-агентов; coexistence с tintinweb спроектирован |
| @henryqw/pi-subagent | 23K | 26.0.0 | task graphs через **Herdr** | ✗ Herdr: бинарники только linux/macos, нет Windows |
| @gotgenes/pi-subagents | 14K | 23.0.0 | minimal core (fork tintinweb) | вариант C из §5 |
| @chankov/agent-fleet | 11K | 2.0.16 | fleet-платформа: herdr + Hermes Desktop + coms | ✗ внешние приложения; только как источник идей |
| pi-herdsman | 8K | 0.19.1 | fleet поверх Herdr | ✗ Herdr, нет Windows |
| pi-maestro-flow и прочие | <5K | — | — | ниша/ранняя стадия |

### nicobailon pi-subagents: проверка интеграции с нашей надстройкой (по докам)

| Требование | Поддержка |
|---|---|
| Кастомные агенты из `~/.pi/agent/agents` | ✓ + project-скоуп + **package-агенты через манифест** (`pi.subagents.agents` в package.json — canon-агентов можно раздавать пакетом, без копирования в глобальный каталог) |
| Frontmatter | надмножество нашего: tools (строгий allowlist), excludeTools, model, thinking, aliases, `allowedAgents` (аналог allowed_subagents — нативный запрет вложенной делегации), advertise, skills, memory |
| Обнаружение родителем | `advertise: true` — каталог агентов в системном промпте (лимиты: 16 агентов / 12 KB) |
| «Ребёнок → человек» | **нативный intercom/supervisor** — потенциальная замена нашего ask-bridge; требует проверки на практике |
| Дети и расширения | foreground-дети НЕ грузят ambient-расширения (наш agent-guard в них не заведётся — нужен `requiredChildExtensions` API или строгие tools-allowlist); background-дети грузят |
| MCP | `mcp:`-селекторы через pi-mcp-adapter (его же мы уже используем, автор тот же — nicopreme) |
| Контекст-экономика | tool activation (`subagents_enable` loader), advertise-каталог, компактный tool-спек |
| Windows | foreground in-process — да; background detached runner — заявлен Linux/macOS standalone, требует проверки |
| Экстерн-раннеры | claude-code/codex/cursor CLI-профили из коробки |

### Стратегический вывод (с учётом «не фанат Claude-контракта»)

1. **Ядро делегации**: миграция на nicobailon — единственный путь уйти от
   Claude-контракта на живом, де-факто стандартном проекте (593K/мес,
   ежедневные релизы, автор нашего pi-mcp-adapter). Цена миграции выше,
   чем на gotgenes (переписка ask-bridge→intercom, requiredChildExtensions
   вместо agent-guard в детях, переименование тула), но это переезд вперёд,
   а не вбок.
2. **Движок workflow**: @quintinshaw/pi-dynamic-workflows — если и когда
   понадобятся пайплайны; самодостаточен и не привязан к ядру.
3. **tintinweb+зеркало** — тактическая страховка на время миграции.
4. Все Herdr-зависимые пакеты (henryqw, chankov, herdsman, shepherdr)
   отклонены: нет Windows-рантайма, внешние приложения.

### 8.1. Совместимость с панелью Atelier (проверено в коде пака)

Панель AGENT block получает субагентов через наш патч
`pi-atelier-sidebar-only-subagent-rows.patch`: подписки на события tintinweb
(`subagents:started/completed/failed`, поля id/type/description/durationMs)
→ до 2 живых строк + «+N» + последняя завершённая ✓/✗. ACTIVITY-панель
показывает вызов тула по аргументам `subagent_type` + `description`.

С nicobailon «из коробки» несовместимо (событий tintinweb нет) — но у него
для панели более богатый контракт:

| Механизм | Что даёт панели |
|---|---|
| RPC `status` → fleet DTO (`data.fleet`) | агент, role, модель, effort, цель, startedAt, токены + totalActive/omitted; покрывает foreground и async |
| События `subagent:child-status`, `subagent:async-*` | триггеры requestRender + опрос RPC (lifecycle-события в pi.events — только async) |
| RPC `cost` | строка стоимости в AGENT block |
| external-runs API | публикация job’ов надстройки в FleetView |
| Отключаемые свои поверхности (`fleetView: false`, `asyncWidget: false`) | нет двойной индикации «его fleet + наша панель» |

Адаптация: переписать сбор данных патча (~1 день), ACTIVITY-патч:
`subagent_type` → `agent`. Особенность: «последний завершённый ✓/✗» в простое
потребует status-запроса. Вывод: панель — не блокер, итог информативнее текущего.

### 8.2. Сравнение UI: nicobailon vs tintinweb (по docs/observability)

Мотив «отличная UI-поддержка у форка» проверен поверхностно — у nicobailon
UI не хуже и местами глубже; итерации активны (issue #1931 → фича в релизе
за дни, у tintinweb 137 issues без движения):

| Поверхность | tintinweb (наш текущий) | nicobailon |
|---|---|---|
| Живой список агентов | fleet list / agent-widget: модель, thinking, опис., туры, токены, ctx %, спиннер, activity-строка | **FleetView** (persistent, ниже/выше редактора): дерево main + дети (включая вложенные), время, ↓окно/spent токены; мышь: клик по заголовку сворачивает в одну строку |
| Инспектор прогона | conversation viewer: полноэкранный, markdown, скролл | `/subagents-fleet`: структурированные markdown/tool-транскрипты, `x`/Ctrl+O детали, `r` refresh |
| Стиминг работающего ребёнка | steer_subagent тул / Esc | в инспекторе: `s` → Tab циклит `steer / follow_up / auto`; `D` stop; ещё и тулом |
| Карточки фона завершений | styled notification boxes, expandable | тихие сгруппированные deliveries (batch), failed/pause — немедленно; replay-архивы |
| Транскрипт целиком | полноэкранный viewer (сильная сторона tintinweb) | `status view: transcript` + inspector с капом (--lines ≤200) — слабее |
| Workflow UI | инспектор с pause/skip/retry по агенту (сильная сторона) | прогресс-панель + workflowGraph/steps; интерактивные pause/skip/retry — нет (закрывается пакетом @quintinshaw) |
| Учёт | per-agent usage в UI | `/subagent-cost` (parent+children), machine-readable артефакты (status.json, events.jsonl, output logs, receipts) |
| Диагностика | — | `/subagents-doctor`, `/subagents-guide` |
| Внешние UI | RPC-события | RPC-хост протокол + `subagent:child-status` события (Hermes Desktop и др.) |

Итог: единственная поверхность, которую tintinweb делает заметно лучше —
полноэкранный conversation viewer; единственная, которой нет у nicobailon —
интерактивный pause/skip/retry в workflow (покрывается quintinshaw). Всё
остальное — паритет или преимущество nicobailon.

### 8.3. Primary-agents слой: затронутые точки (проверено в коде nicobailon 0.75.0)

Основная сессия не затрагивается: персона /agent, model override, pack sync,
наш ext:-резолвер — не зависят от субагент-расширения; keep-list
оркестраторских тулов уже содержит "subagent" (имя тула nicobailon).

Дети — два критических отличия:

1. **nicobailon не пишет `parentSession` в заголовок child-сессии**
   (SessionManager.create/open без newSession({parentSession}); связь с
   родителем — внутренняя, parentSessionId в runtime-config). Наша детекция
   детей (primary-agent, agent-guard, ask-bridge — везде
   `getHeader().parentSession`) не сработает; в фоновом ребёнке primary-agent
   применил бы persona-тулы и стёр набор тулов ребёнка.
2. **Foreground-дети не грузят ambient-расширения** — agent-guard там не
   выполняется, гвард shell:/editPaths: пропадает (на tintinweb дети наследуют
   все расширения).

Лечение штатным API:

- `registerRequiredChildExtensions` — регистрируем agent-guard + мини-маркер
  «ребёнок» как required (загрузился required-маркер → child-сессия),
  с дуальной детекцией (parentSession ИЛИ маркер) на переходный период.
- Frontmatter canon: ext:-селекторы → имена тулов + extensions:/subagentOnlyExtensions;
  subagents: → allowedAgents:; ext:tools/ask_user → intercom (contact_supervisor);
  skills: поддержан нативно.
- deps-guard: subagents.json → settings.json `subagents.disableBuiltins: true`.

### 8.4. Итоговая оценка миграции на nicobailon

| Блок | Дни |
|---|---|
| Генератор + frontmatter canon | 1–2 |
| ask-bridge → intercom (POC + откат при провале) | 2–3 |
| Гварды в детях: requiredChildExtensions + маркер + дуальная детекция | 2–3 |
| Панель Atelier (fleet DTO + ACTIVITY) | 1 |
| Регресс canon-сценариев + smoke | 1–2 |
| **Итого** | **~7–11** |

## 9. Статус работ (точка входа для возобновления)

**Статус: спайк пройден (2026-10-04), миграция ОТЛОЖЕНА.** Вердикт спайка —
блокеров нет, план подтверждён практикой: см. `spike.md` рядом с этим файлом
(13 проверок, включая эмпирическое отсутствие `parentSession` в детях,
работоспособность `registerRequiredChildExtensions`, intercom round-trip,
RPC fleet DTO и async на Windows).

При возобновлении начать с:

1. `spike.md` — факты и репродукция; два сюрприза: конфиг в
   `extensions/subagent/config.json` (не settings.json) и `asyncByDefault: true`
   (решить: async-first или выключать).
2. Настоящий отчёт, §5 (рекомендация) + §8.1–8.4 (панель, UI, primary-agents, оценка).
3. Порядок миграции из §8.4; песочница спайка удалена — восстанавливается
   по «Репродукция» в `spike.md`.

Не забыть параллельно (не зависит от миграции): зеркало репо tintinweb в свою
организацию (страховка), `workflowsEnabled: false` в deps-guard.

Решение о старте миграции — за человеком; без явного подтверждения к работам
не приступать.
