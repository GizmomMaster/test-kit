# Спайк: nicobailon pi-subagents 0.75.0 — проверка интеграции с надстройкой пака

Дата: 2026-10-04. Окружение: Windows, pi 1.0.0, песочница `spike/nicobailon/`
(изолированный `PI_CODING_AGENT_DIR`, без изменений в рабочей установке пака;
модель `aibars/ds4-flash:low`, headless `pi -p`).

Песочница: `node_modules/pi-subagents` (npm, 4 runtime-зависимости),
`agent-dir/` (копия models/auth + конфиг), `work/` (проект тестов),
probe-расширения `probe-host.js`, `probe-child.js`, `probe-events.js`, `probe-rpc.js`,
журнал `probe.log`. Песочница не трекается git; удаление — `rm -rf spike/`.

## Результаты

| # | Проверка | Результат | Свидетельство |
|---|---|---|---|
| 1 | Установка и запуск на Windows (headless) | ✅ с первого раза | `pi -p -e …/index.js`, делегация scout → артефакты |
| 2 | Артефакты прогона | ✅ | `.pi/subagents/artifacts/`: input/output/meta/transcript.jsonl; meta: модель, usage, acceptance-attestation |
| 3 | Кастомный агент из глобального каталога | ✅ | `agent-dir/agents/spike-reader.md`; ребёнок получил **ровно** `read,grep,find,contact_supervisor` (tools-allowlist строгий, bash недоступен) |
| 4 | Проектный агент из `.pi/agents/` | ✅ | обнаружен и выполнен |
| 5 | Вложенная делегация | ✅ deny by default | ребёнок пытался делегировать scout — тула subagent нет |
| 6 | **`parentSession` в заголовке child-сессии** | ❌ **отсутствует** | probe: `parentSession=undefined` и в host, и в child — эмпирически подтверждено чтение кода (§8.3 отчёта) |
| 7 | **`registerRequiredChildExtensions`** | ✅ работает | host зарегистрировал probe-child → `[child] CHILD LOADED` в журнале; для foreground **и** async-детей; `dispose()` на session_shutdown |
| 8 | Гвард-стайл расширение в ребёнке | ✅ | required-расширение видит полный набор тулов ребёнка (`getAllTools`) — порт agent-guard возможен |
| 9 | **Intercom (`contact_supervisor`)** | ✅ round-trip | ребёнок спросил → супервизор ответил → ребёнок вернул ответ. Headless отвечает модель-родитель; в TUI — нативный вывод человеку |
| 10 | Async/background на Windows | ✅ | async-ребёнок выполнился и вернул результат |
| 11 | События для панели (async) | ✅ | `subagent:async-started/async-complete` — id, agent, task, goal, cwd, summary, success, results |
| 12 | События для панели (foreground) | ❌ нет | ни одного lifecycle-события в pi.events → панель для foreground берёт данные из RPC |
| 13 | In-process RPC (`subagents:rpc:v1:*`) | ✅ | `ping` и `status` ответили; `status` → `fleet {entries, totalActive, topLevelAsyncCapacity, omitted}` — контракт для панели Atelier подтверждён |

## Новые факты, меняющие план миграции

1. **Конфиг — не settings.json**: nicobailon читает
   `<agentDir>/extensions/subagent/config.json` (плоский JSON: `artifactDir`,
   `asyncByDefault`, `intercomBridge`, `disableBuiltins` и т.д.).
   Миграция deps-guard: писать туда, а не в `settings.json`.
2. **`asyncByDefault: true` по умолчанию** — делегации по умолчанию фоновые
   (поведение отличается от tintinweb). Для нашего UX или принимаем, или
   `asyncByDefault: false` в конфиге пака.
3. **`contact_supervisor` добавляется каждому ребёнку** (intercomBridge mode
   `always` по умолчанию) — наш `ext:tools/ask_user` из canon-агентов
   удаляется, канал вопросов — нативный.
4. Foreground-дети: нет lifecycle-событий, нет ambient-расширений; и то и то
   закрывается `registerRequiredChildExtensions` (гвард) + RPC-опрос (панель).
5. Артефакты по умолчанию в session-dir; `--no-session` → temp; для пака
   рассмотреть `artifactDir: "project"` + gitignore `.pi/subagents/`.
6. Красные флаги не найдены: Windows-специфики, падений загрузки, гонок не
   наблюдалось; промпты в артефактах редактируются (privacy).

## Вывод

Технических блокеров для миграции на nicobailon **не найдено**. Все
критические точки плана (§8.3 отчёта) подтверждены практикой, включая
лечебный механизм `registerRequiredChildExtensions`. Оценка ~7–11 дней
остаётся в силе; объём работ уточнён фактом про `config.json` (проще
ожидаемого) и отсутствием foreground-событий (панель = async-события + RPC).

Не проверено в спайке (остаётся на этап миграции): интерактивный TUI-прогон
(поверхность вопросов человеку при contact_supervisor, FleetView), патч
панели Atelier на реальном RPC, package-manifest агенты (`pi.subagents.agents`),
`requireForAllRunners`, watchdog.

## Критический обзор миграции (2026-10-06, решение — за человеком)

### Новые факты, которых спайк не проверял

- **Стагнация tintinweb подтверждена**: 0.19.0 (npm 2026-08-27), последний push
  2026-09-03, **138 открытых issue** без признаков жизни ~5 недель. Peer pi
  `>=0.84.0` — открытый диапазон, формально совместим с pi 1.0.3, но защиты от
  будущих мажоров pi нет.
- **nicobailon**: 3855⭐, 143 версии (0.76.0, 2026-10-04), push 2026-10-05,
  **1 открытый issue** (тriage живой).
- **Тул-поверхность другая, не drop-in**: `subagent` + лоадер `subagents_enable`
  (ленивая активация тула) вместо `Agent`; скриптовые workflow —
  `runs.run/runs.all` в ` ```js workflow `-блоках при вызове `subagent` —
  против нашего `SubagentWorkflow` (agent()/pipeline()/phases/resume/schema).
- Спайк проверил **базу** (делегация, артефакты, intercom, required child
  extensions, Windows headless) и НЕ проверил: парити scripted-workflow API,
  steer/resume/inherit_context, RPC-FleetView, интерактивный TUI, watchdog,
  package-manifest агенты.

### Плюсы с критикой

1. **«Живой апстрим»** — единственный мотив, выдерживающий критику, и он
   сильнее, чем в todo-кейсе (1 открытый issue против 138). Контра: 0.x —
   breaking-риск на каждом бампе; bus factor = 1; 143 версии — минорки частые.
2. **«Блокеров не найдено»** — верно только для базы. Скрытый долг миграции:
   SubagentWorkflow-парити (canon-семантика оркестрации переписывается),
   панель (события tintinweb → RPC + патч имени тула "Agent"→"subagent"),
   canon-маппинг `{{TOOL_DELEGATE}}` (generate.ps1:232) + валидатор генератора
   (запрет литерала "Agent tool", generate.ps1:142), ретир ask-bridge и
   ask_user, smoke/deps-guard пины. Оценка 7–11 дней рискует вырасти до 10–15.
3. **Фичевый выигрыш** — частично сносим своё рабочее: ask-bridge (проверен,
   интегрирован в canon) → contact_supervisor; события панели → RPC. Чистый
   выигрыш: нативный FleetView, артефакты с acceptance-attestation (аудит под
   AI SDLC), registerRequiredChildExtensions.
4. **registerRequiredChildExtensions** — лечит реальную дыру (ambient-расширения
   в детях), но пересаживает наши гварды на nicobailon-API: смена vendor
   lock-in, не устранение.
5. **asyncByDefault** — конфликт фактов: спайк говорит «поведение отличается
   от tintinweb», но описание тула tintinweb 0.19.0 в текущей сессии —
   «Agents run in the background by default». Требует песочницы.
6. **Отличие от todo-кейса**: там была ежедневная боль (rpiv #159) и миграция
   2–4 дня; здесь активных багов, которые нас кусают, нет, а миграция = canon +
   панель + смоук + два ретира. Аргумент «заморозка нормальна» применим ещё
   сильнее; контра — tintinweb может молча сломаться на следующем бампе pi.

### Триггеры пересмотра

- бамп pi-core, после которого tintinweb падает (проверять при каждом
  обновлении pi в check-pi-version.js / piCompat);
- потребность в FleetView/артефактах/intercom как продуктивных фичах;
- tintinweb архивируется или окончательно уходит (issue-трекер мёртв);
- созревание плана на codemode / scripted workflows нового API.

## Репродукция

```bash
cd spike/nicobailon && npm install          # node_modules/pi-subagents
cp ~/.pi/agent/{models.json,models-store.json,auth.json} agent-dir/
cd work
PI_CODING_AGENT_DIR=../agent-dir pi -p \
  -e ../node_modules/pi-subagents/index.js \
  --model aibars/ds4-flash --no-session \
  "Делегируй агенту spike-reader: «прочитай test-a.md, верни первое слово»"
```
