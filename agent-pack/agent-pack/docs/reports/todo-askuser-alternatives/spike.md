# Спайк: альтернативы @juicesharp/rpiv-todo и @juicesharp/rpiv-ask-user-question

> **РЕШЕНИЕ (2026-10-06): НЕ ПЕРЕХОДИТЬ.** Заморозка rpiv на пару месяцев
> приемлема — других причин для миграции нет. Кандидаты и разбор ниже —
> задел на будущее; пересмотр — по триггерам в конце отчёта.

Дата: 2026-10-06. Окружение: pi 1.0.3, агент-пак 0.1.0. Метод: npm/GitHub-разведка
+ разбор исходников и README; песочницы не было — все кандидаты помечены
«проверить в песочнице» до миграции. Причина поиска — та же, что для
subagents-спайка: апстрим rpiv-mono замер.

## Статус апстрима (подтверждён)

`juicesharp/rpiv-mono`: последний релиз v2.12.0 (2026-09-30), далее тишина.
Issue #159 (батчинг статусов) открыта с ≤2026-08-18, PR #190 (stale-todo
reminders) не смёржен по состоянию на 2026-09-25. Оба пака пака — 2.12.0 =
npm latest. Вывод CLAUDE.md (todo-drift как временное решение) остаётся в силе.

## Кандидаты: todo

| Кандидат | Версия / свежесть | Вердикт |
|---|---|---|
| **@99percentpeople/pi-todo** | 1.2.8, паб 2026-09-21; монорепо pushed 2026-09-29, ⭐25 | ✅ **лидер** |
| @ssk_dev/rpiv-todo-lean | 2.12.1, паб 2026-10-02 | ❌ обёртка над запертым rpiv-todo@2.12.0 |
| @diegopetrucci/pi-todo | 0.1.11, паб 2026-09-01 | ⚠️ резерв: pi-example-наследник, list/add/toggle/clear — беднее пака |
| @zhcsyncer/pi-todo | 0.5.1, паб 2026-09-21 | ⚠️ резерв, README не раскрыт — проверить |
| @fractaal/pi-todo | 0.1.3, паб 2026-09-15 | ⚠️ branch-local планы, ранний |
| @tinoy/pi-todo-parent | 0.3.0 | ❌ прототип («Do not install»), peer = rpiv-todo |
| RoyougiShiki/Pi-shiki-todo, j-joker/pi-workflow, kirang89/pi-todo и др. | — | ❌ форки rpiv либо стале/нишевые (список ниже) |

### @99percentpeople/pi-todo — детали (по исходникам репо 99percentpeople/pi-extensions)

- Независимая реализация, без внешних зависимостей (state.ts/index.ts,
  extensions/todo в монорепо pi-extensions: 25⭐, push 2026-09-29, MIT).
- Тул называется `todo` — canon-совместимо по имени; тул-имя-коллизий с паком нет.
- **Семантика мутаций другая**: атомарная запись всего плана за один вызов
  (`todo({ baseRevision?, tasks: [...] })`, omission-based deletion) вместо
  verb-модели rpiv (create/update/list/get/delete/clear + blockedBy).
  Зависимости — по стабильным `key`, не по числовым id.
- **Состояние**: снапшоты в `details` результата с `revision` — тот же
  механизм branch-replay, что у rpiv → `/tree`/resume/ветки работают;
  todo-drift адаптируется чтением нового шейпа.
- **Встроенные напоминания** («Todo reminder (revision N)… call todo with
  baseRevision») — потенциальная замена нашего todo-drift; триггер отличается
  (сравнить в песочнице с todo-drift: silence-порог vs per-call).
- Живой read-only виджет над input; без slash-команд и ручного менеджера.
- Прод: publish 2026-09-21, 16 версий — живой мейнтейнер.

### Длинный список (отсеяно)

RoyougiShiki/Pi-shiki-todo (форк rpiv «no monorepo deps»), kirang89/pi-todo
(2026-03, стале), lucas-stellet/pi-todo (2026-07), DarkoKuzmanovic/pi-todo,
@leo-alvarenga/pi-todo-list, @handy_wote/pi-todo, @zhushanwen/pi-todo,
@inobit/pi-todo, @ian-pascoe/pi-todo, pi-todo, @getpipher/armory-todo,
pi-task-kanban, BumpyClock/pi-tasque, JakubSzwajka/pi-todo, gilgil/pi-task-manager,
code-yeongyu/pi-todotools (todowrite/todoread — двухтульная модель Claude Code),
harms-haus/pi-til-done, JerryAZR/pi-todo-lite (не на npm), xz-dev/pi-jev-todo-audit
(аудит ПОВЕРХ rpiv-todo, не замена). Все — либо стале, либо меняют модель
данных/тулов сильнее лидера, либо не на npm.

## Кандидаты: ask_user_question

| Кандидат | Версия / свежесть | Вердикт |
|---|---|---|
| **pi-ask-user (edlsh)** | 0.16.0, паб 2026-10-02, 26 версий, ⭐165, push 2026-10-04 | ✅ **фактически без альтернатив** |
| pi-interview | 0.13.0 | ⚠️ формы-интервью — дополнение, не 1:1 замена |
| axnic/pi-aks-user-question | push 2026-07-31, ⭐0 | ❌ стале |
| leninkhaidem/pi-ask-user-question | push 2026-06-25, ⭐0 | ❌ стале |

### pi-ask-user — детали (по README@main)

- Фичи — супerset rpiv-ask-user-question: батчи 2–4 вопросов с review-страницей,
  multi-select, поисковые списки, freeform, `context`, timeout auto-dismiss,
  fallback в headless, overlay/inline, toggle-оверлея (alt+o),
  `herdr:blocked` события, promptSnippet/promptGuidelines, скилл ask-user в комплекте.
- Тул называется **`ask_user`** — коллидирует с нашим child-бриджем
  (pi/extensions/tools/index.ts:325, активен только в детях). Наш тул придётся
  переименовать (например `child_ask_user`) — ask-bridge каналы не меняются.
- ⚠️ **Нет per-option `preview`** (в таблице параметров отсутствует; «split-pane
  details preview» — это показ description опции, не mockup-панель). Canon-агенты
  используют preview — проверить в песочнице и решить: теряем фичу или вносим
  апстриму PR.
- Прод: паб 2026-10-02, 26 версий за короткий срок — активная поддержка.

## Влияние на пак (объём миграции)

1. **canon/refs**: документация todo-семантики (verb-модель, blockedBy, статус-машина)
   → переписать под атомарную модель 99percentpeople (baseRevision + omission-based
   deletion). Касается AGENTS.md-инструкций, canon-агентов и refs, где упомянут todo.
2. **`{{TOOL_ASK_USER}}`**: pi-маппинг `$PiToolMap` — `ask_user_question` → `ask_user`;
   claude/kilo не затронуты.
3. **ask-bridge**: переименование нашего child-тула `ask_user` (tools/index.ts)
   + правка дисклеймера в каналах; сам протокол бриджа не меняется.
4. **todo-drift**: адаптация к details-шейпу 99percentpeople (`revision`/`tasks` vs
   rpiv-шейп); заодно — известный пробел с `parentToolCallId` (codemode-батчи).
   Возможно, выкидываем todo-drift целиком, если встроенные reminders кандидата
   закрывают drift — решить в песочнице.
5. **Дети субагентов**: пак-расширения грузятся в детях (не builtin) — новый todo
   и ask_user обязаны корректно деградировать без UI (у pi-ask-user fallback
   заявлен; у 99percentpeople виджет read-only). Проверить в песочнице.
6. **Обёртка rpiv-todo-lean не решает задачу**: 250 токенов вместо 904 — красиво,
   но ядро остаётся запертым на rpiv-todo@2.12.0.

## Вывод

Блокеров не найдено, кандидаты есть у обоих:

- **todo → @99percentpeople/pi-todo** (независимая, живая, branch-aware, тул `todo`);
  цена — правка canon-документации семантики и todo-drift.
- **ask_user_question → pi-ask-user** (единственный живой зрелый кандидат);
  цена — переименование нашего child-тула и (вероятно) потеря preview-опций.

Оценка объёма миграции: ~2–4 дня (canon-правки + песочница + generate/validate/smoke),
без оценки переноса preview-фичи в pi-ask-user (отдельный апстрим-PR, вне спайка).

## UI и панель Atelier (проверено по исходникам 2026-10-06)

Базовая линия: сегодня в паке rpiv-todo (оверлей + hotkey) и rpiv-ask-user-question
уживаются с панелью pi-atelier-sidebar-only. Панель (extensions/index.ts):

- **TODO-панель**: слушает `tool_result` (`toolName === "todo"`) и реконструирует
  список из снапшотов в `details` ветки; гейты ровно два rpiv-шейпа —
  старый `{todos: [{id, text, done}]}` и rpiv-новый
  `{tasks: [{id: number, subject, status}]}` (нормализация в NormalizedTodo).
- **Индикатор «ждёт пользователя»**: `pi.events.on("rpiv:ask-user:blocked", {active})`
  → inputRequested-нотификация панели.
- Свои оверлеи меню — через `ctx.ui.custom`, как и rpiv-овереи.

### @99percentpeople/pi-todo × панель

- Свой UI — `ui.setWidget("pi-todo-widget", …)` (стандартный слот виджетов над
  input; сайдбар и виджеты — разные слоты, конфликтов нет) + RPC-рендер
  (`renderTodoWidgetForRpc`) — корректная деградация в headless/RPC-хостах.
- ⚠️ **TODO-панель Atelier молча пустеет**: гейт `isNewTaskDetails` требует
  числовой `tasks[].id`, у кандидата задачи — `{key: string, subject, status,
  dependsOn: string[]}` + `revision`. Получаем двойной UI (виджет кандидата +
  мёртвая колонка панели).
- **Фикс тривиален**: пак уже патчит vendored панель — `scripts/patches/`
  (5 патчей) + `scripts/apply-patches.js` (postinstall). Добавить 6-й патч:
  третий шейп details в `isNewTaskDetails`/`normalizeTodo` (key → id, статусы
  {pending, in_progress, completed} совпадают). Альтернатива — выключить
  TODO-панель конфигом и жить на виджете кандидата (хуже: теряем сайдбар).
- Зависимости (dependsOn по key) панель и сейчас не рендерит — потерь нет.

### pi-ask-user × панель

- Оверлей — тот же `ctx.ui.custom` (runCustomPrompt), что у rpiv и меню Atelier;
  стекинг модалок под контролем хоста, структурных конфликтов нет. Кейбинды
  alt+o / ctrl+g с Atelier (alt+a) не пересекаются — финально проверить в песочнице.
- ⚠️ **Канал события другой**: `herdr:blocked {active, label}` вместо
  `rpiv:ask-user:blocked {active}` → панельный индикатор и completion-нотификация
  «input requested» молча отмирают.
- **Фикс тривиален**: payload кандидата — надмножество (панель читает только
  `active`). Варианты: 3-строчный адаптер в паке
  (`on("herdr:blocked") → emit("rpiv:ask-user:blocked", {active})`) или строка
  в том же патче панели (слушать оба канала).

### rpiv-todo-lean × панель

Details-шейп upstream сохранён → панель работала бы без патча; кандидат всё
равно отклонён (ядро заперто на rpiv-todo@2.12.0).

### Итог по UI

Полная совместимость достижима двумя патчами в устоявшемся механизме
`scripts/patches/` (или адаптером-расширением пака — для события блокировки
достаточно его одного). Блокеров UI для миграции нет; единственная настоящая
функциональная потеря против rpiv — per-option `preview` в pi-ask-user (см.
выше), к панели она отношения не имеет.

## Критический разбор плюсов (2026-10-06, до решения)

1. **«Живой апстрим»** — единственный мотив, выдерживающий критику.
   Контра: активность ≠ стабильность; у обоих кандидатов bus factor = 1;
   pi-ask-user на 0.x (semver-гарантий нет), pi-todo — пакет монорепо с широким
   фронтом. Меняем «замёрзло, но предсказуемо» на «живо, но непроверено».
2. **«Экономия токенов» — НЕ доказана.** Замерено только описание: ~70 т.
   (todo) / ~77 т. (ask_user). Полный футпринт = description + schema +
   promptSnippet + before_agent_start-инъекции; schema pi-ask-user — 13
   параметров против ~4 у rpiv — суммарно может быть БОЛЬШЕ. Мерить только в
   песочнице (методика бенчмарка — в README rpiv-todo-lean).
3. **«Фичевые суперсеты»** — canon-агентам не нужны: canon использует
   одиночный вопрос с опциями; preview в canon не используется вовсе
   (grep пустой) — «потеря preview» снята как риск. Новые фичи без обновлённых
   гайдлайнов — источник хаотичного поведения модели.
4. **«Встроенные reminders заменят todo-drift» — не доказано.** Другой триггер
   против silence-порога ≥8; возможен дубль напоминаний. todo-drift остаётся
   и требует адаптации к новому шейпу details.
5. **«Патчи панели дешёвые»** — да, но apply-patches.js при version drift
   молча пропускает патч; миграция добавляет 2 шейпа в эту хрупкость.
   Mitigation — проверка применённости в deps-guard (отдельная задача).
6. **Скрытые точки**: двойной вопросник в детях (pi-ask-user регистрируется
   везде, fallback без UI может отвечать сам вместо ask-bridge → обязателен
   reconcile: гасить `ask_user` в детях, наш тул → `child_ask_user`);
   test-smoke.js захардкожен на rpiv (версии 2.12.0, пути, bundledDependencies);
   canon затронут минимально (todo-семантика в canon не захардкожена — приходит
   из расширения в рантайме; `$PiToolMap` — одна строка generate.ps1:233);
   baseline.json может поехать (тела уменьшатся).

## Решение и триггеры пересмотра

**Не переходить** (2026-10-06): заморозка rpiv на пару месяцев нормальна,
других причин нет. Rpiv продолжает работать; todo-drift остаётся костылём.

Пересмотреть, когда:
- rpiv-mono архивируется или ломается на обновлении pi-core (проверять
  при каждом бампе pi);
- понадобится фича кандидатов (батчи вопросов, timeout, атомарные планы)
  или включим codemode — там todo-drift-патч по parentToolCallId;
- pi-atelier-sidebar-only обновится так, что текущие 5 патчей отвалятся
  (заодно переехать на новые шейпы).

## Не проверено в спайке (на этап миграции)

- Песочница: фактические details-шейпы, деградация в детях и headless, токен-футпринт
  тулов обоих кандидатов (у rpiv-todo — 904; у 99percentpeople и pi-ask-user не мерено).
- Встроенные reminders 99percentpeople vs наш todo-drift (перекрытие/конфликт).
- preview в pi-ask-user — подтвердить отсутствие по исходникам, при потере — решение
  по апстрим-PR.
- Совместимость двух новых пакетов с test-smoke.js (манифест/дист-зеркала не трогают,
  но deps-guard и ensureBuiltinMcpDisabled не должны их задевать).

## Репродукция разведки

```bash
npm view @99percentpeople/pi-todo version time --json
npm view pi-ask-user version dist-tags --json
curl -sL https://api.github.com/repos/juicesharp/rpiv-mono          # pushed_at
curl -sL https://raw.githubusercontent.com/99percentpeople/pi-extensions/master/extensions/todo/index.ts
```
