# agent-pack — инструкции для моделей (init)

Этот файл — точка входа для ИИ-агентов, работающих над этим репозиторием.
Читай его перед любыми правками. Он не дублирует README (деплой для человека)
и PI.md (специфика pi) — там детали, здесь правила работы с кодом пака.

## Что это за репозиторий

Пак .NET-агентов/скилов/команд для трёх harness: **pi** (основной), **Kilo Code**, **Claude Code**.
Единый нейтральный источник — `canon/`; из него генератор собирает harness-артефакты в `dist/`.

## Карта репозитория

```
canon/                    # ЕДИНСТВЕННЫЙ источник агентов (19) и команд (canon/commands/, 14); canon/baseline.json — инвариант ленивости
skills/                   # слой знаний — SKILL.md-скиллы (общие для всех harness)
refs/                     # ленивые справочники агентов (якорь ~/.agent-pack/refs)
templates/settings/       # без-секретные шаблоны настроек harness для целевых машин; claude-md.md установщик синхронизирует в ~/.claude/CLAUDE.md
.claude-plugin/           # манифесты Claude-плагина; version/списки пишет генератор
dist/                     # ГЕНЕРИРУЕТСЯ, коммитится, руками не править (артефакты kilo|claude|pi + kilo/plugin/agent-pack — лоадер Kilo-плагина)
package.json              # pi-манифест (extensions/skills/prompts) — корень pi-пакета
kilo/plugin/              # ИСХОДНИК лоадера Kilo-плагина (копируется в dist/kilo/plugin/agent-pack)
pi/extensions/            # ИСХОДНИКИ pi-расширений (копируются в dist/pi/extensions)
pi/instructions/          # ИСХОДНИК глобального AGENTS.md (установщик копирует в ~/.pi/agent/AGENTS.md)
skills-meta/pack-maintenance/  # скилл обслуживания пака + edit-agent.ps1 для людей
scripts/                  # generate.ps1 (canon -> dist + манифест), setup.ps1 / setup-linux.sh (установка), validate.sh (CI-сверка), patches/
test-smoke.js             # смоук pi-пакета и kilo-плагина
dist-manifest.sha256      # контрольные суммы canon/dist/генератора (пишет generate.ps1, сверяет CI)
docs/                     # локальные рабочие материалы (планы, отчёты, исторические спайки; gitignored — в клон не входят)
```

Деплой и установка для человека — README.md; pi-специфика — PI.md; Claude-плагин —
CLAUDE-PLUGIN.md; Kilo-плагин — KILO-PLUGIN.md.

## Поставка в pi и правила установки

Пак поставляется как самодостаточный pi-пакет (секция `pi` в `package.json`).
Два **взаимоисключающих** способа — документированы в начале PI.md:

- `pi install <локальный путь>` — **базовый способ**: доработка самого пака и
  поддержка нескольких harness (установщики `scripts/setup.*` работают от
  локального клона);
- `pi install "https://…agentpack.git[@ветка]"` — готовый пак без доработок;
  обновление той же командой или `pi update` (fetch+checkout; на существующем
  клоне npm НЕ пересобирается).

Одновременная регистрация обоих источников = двойная загрузка: вторая копия
отваливается с конфликтами тулов/флагов, скилы/агенты дублируются.
Расширение `pi/extensions/install-guard` (без своих тулов/флагов — само
конфликтовать не может) показывает оба источника и команду `pi remove`.
При правках pi-распаковки держи эту модель в голове и не предлагай пользователю
оба источника разом.

## Поставка в Claude Code — нативный плагин (с 2026-10-16)

Claude-часть (агенты `dist/claude/agents`, команды `dist/claude/commands`, скиллы `skills/`,
MCP `microsoft-learn`) доставляется плагином Claude Code — документация в `CLAUDE-PLUGIN.md`:

- репо = маркетплейс + плагин одновременно: `.claude-plugin/marketplace.json` (source `./`)
  + `.claude-plugin/plugin.json`; установка `claude plugin marketplace add <git-url|локальный путь>`
  → `claude plugin install agent-pack@agent-pack`; обновление `marketplace update` + `plugin update`.
- **`plugin.json` руками не править**: список `agents`/`commands` (валидатор не резолвит
  глоб-формы — только явные `.md`-пути) и `version` (= `package.json`) синхронизирует
  `generate.ps1` после валидаций canon; оба манифеста покрыты `dist-manifest.sha256`.
- Claude-junctions (`~/.claude/agents|skills|commands`) **сняты**: setup-скрипты удаляют
  легаси-junction на этот пак при прогоне (миграция) и синхронизируют `~/.claude/CLAUDE.md`
  из `templates/settings/claude-md.md` полной перезаписью (`scripts/setup-instructions-claude.js`,
  маркер `<!-- agent-pack-managed -->`, чужой файл — backup). Локальные правки CLAUDE.md
  теряются по дизайну — править шаблон в репо.
- MCP тулы в claude-сессиях получают префикс `mcp__microsoft-learn__*` (по имени сервера,
  не плагина — проверено live 2026-10-16); секция MCP в canon не зависит от канала доставки.

## Золотое правило

**Правь только `canon/` (и `pi/`, `refs/`, `skills/`, `scripts/`). Никогда не правь `dist/` руками.**
После правок canon — регенерация и коммит одним изменением (canon + dist + манифест):

```bash
pwsh scripts/generate.ps1     # сгенерировать dist + обновить dist-manifest.sha256 (все проверки ДО записи)
sh scripts/validate.sh        # CI-проверка: dist/canon сверены с манифестом (sha256sum -c)
node test-smoke.js            # смоук pi-пакета: манифест, dist-зеркала, парсинг TS-расширений
```

Генератор детерминирован (LF, UTF-8 no BOM), атомарен (temp-dir + swap), при ошибке валидации ничего не пишет.

## Инвариант ленивости (baseline)

`canon/baseline.json` хранит размер тела каждого агента. **Тело агента не может расти** (`body <= baseline`):
- уменьшил тело (вынес в refs, сжал) — зафиксируй новое значение в baseline.json тем же коммитом;
- рост требует обоснования в том же MR (только критичный для каждого вызова контент).

Принцип ленивой загрузки: в теле агента — только то, что нужно **на каждом ходу**. Всё остальное
(примеры, форматы, детали режимов) — в `refs/<agent>/*.md` с явным триггером «когда читать».

## Конвенции canon-файлов

Frontmatter-ключи (только эти): `name`, `role` (`primary`|`subagent`|`both`), `description`,
`steps`, `model`, `tools`, `shell`, `subagents` (только primary), `skills`, `editPaths`, `defaultAgent` (ровно один).
Маппинг: `steps` → Kilo `steps` / Claude `maxTurns`; `model` — нейтральное имя →
`abdt-all/<model>` (Kilo) и алиасу haiku/sonnet/opus/fable (Claude; таблица —
README «Модельные алиасы Claude»).
Генератор дополнительно прописывает в dist/pi `inheritProjectContext: true` + `inheritGlobalContext: true` + `inheritSkills: true`:
nicobailon/pi-subagents по умолчанию вырезает AGENTS.md/CLAUDE.md и скиллы у кастомных агентов, политика пака —
правила обязательны для всех агентов, включая субагентов, и каждый ребёнок видит весь каталог скиллов (gitlab, inspectcode, ...).
Отсутствие `tools:` = полный доступ (умолчание); заданный `tools:` — allowlist для read-only
агентов (запрет-лист mutate-тулов). В pi extension-тулы пишутся в `tools:` голыми
зарегистрированными именами (`$PiToolMap`: webfetch, mcp, lsp_*…; проверено 2026-10-06:
`ext:`-селекторы раннер считает путями extension-модулей и молча теряет).
Для команд (`canon/commands/`) вместо агентских ключей: `description`, `allowedTools`,
`argumentHint` (подсказка аргументов в автокомплите pi/Claude, `<обязательный>`/[опциональный];
валидация C5: должна опираться на `$ARGUMENTS`/`$@`/`$1…` в теле; в kilo не эмитится).
В Claude `allowedTools` эмитится в `allowed-tools` в фиксированном порядке маппинга
(`shell`→`Bash`, `read`→`Read`, `grep`→`Grep`, `glob`→`Glob`, `edit`→`Edit`, `write`→`Write`,
`webfetch`→`WebFetch`, `websearch`→`WebSearch`); в телах команд разрешены нативные
подстановки `$ARGUMENTS`/`$1`. Инвариант ленивости на команды не распространяется —
команды вызываются пользователем явно и в контекст не подгружаются.

- Имена: kebab-case == имя файла; стоп-лист: `architect`, `plan` (коллизия с билтинами Kilo).
- Инструменты — нейтральные имена из карт `$ToolMap`/`$PiToolMap` в `scripts/generate.ps1`;
  неизвестное имя = ошибка генерации. `shell: ["*"]` — только одиночным элементом.
- Плейсхолдеры (только эти): `{{TOOL_DELEGATE}}` (kilo→task, claude/pi→Agent) и
  `{{TOOL_ASK_USER}}` (claude→AskUserQuestion, pi→ask_user_question, kilo→question).
  Делегация и `ask_user` — только primary/both; субагентам запрещены.
- Условные секции: `<!-- BEGIN claude-only -->` … `<!-- END claude-only -->` (аналогично
  `kilo-only`, `pi-only`); маркеры на отдельных строках, вложенность запрещена.
- Запрещено в телах: `@file`, «Read tool», «Task tool», «Agent tool», «AskUserQuestion»,
  kilo-эксклюзивы (`kilo_local_recall`, `memory`…), голое слово `architect` вне
  `solution-architect`, литералы чужих якорей (`../refs/`, `~/.config/kilo/refs`).
- Ссылки на ленивые справочники — только через якорь `~/.agent-pack/refs/<agent>/<файл>.md`.
  Файл в `refs/` не является агентом (Kilo не сканирует каталог как агентов) — добавь
  в начало дисклеймер и конвенцию, как в существующих refs-файлах.
- `skills: [...]` валидируется по наличию `skills/<имя>/SKILL.md`; для claude skills не
  эмитятся (anti-eager).

## Правки агентов — чек-лист

1. Правка в `canon/<agent>.md` (или `canon/commands/`, `pi/`).
2. Если тело уменьшилось/выросло — синхронизируй `canon/baseline.json`.
3. `pwsh scripts/generate.ps1` → `sh scripts/validate.sh` → `node test-smoke.js`
   (+ `claude plugin validate .` при изменении списка агентов/команд или манифестов;
   strict-режим падает на единственном известном предупреждении о `CLAUDE.md` в корне
   репо — это файл инструкций сопровождающих, не контекст плагина, в CI запускать без
   `--strict`; прогон без установки — `claude --plugin-dir <пак>`).
4. Коммит одним: canon + dist + dist-manifest.sha256 (+ `.claude-plugin/`, refs/skills/pi,
   если затронуты).
5. Кросс-харнесс-проверка: условные секции и плейсхолдеры должны быть корректны во всех
   трёх dist (`dist/kilo/agent`, `dist/claude/agents`, `dist/pi/agents`) — их вырезание/подстановка
   делает генератор, но здравый смысл текста проверяй глазами в каждой версии.

## AI SDLC в этом репо

Артефакты процесса живут в целевых проектах (`docs/requirements|plans|tests|reports/<KEY>/`), не здесь.
Здесь процесс выражен канонами агентов: `analyst` (BRD, гейты), `planner` (план + status-файл),
`teamlead` (оркестрация стадии разработки, HARD-GATE: git — только человек),
`solution-architect` + `spec-auditor` (спецификация и её независимый аудит до кодирования),
`reviewer`, `tech-writer`.
Формат status-файла и плана фиксирует `canon/planner.md` — не дублируй его в других агентах,
ссылайся или выноси в refs.

## Делегация субагентам: только фон; LSP и MCP детям

Три пишущихся паком ключа (2026-10-08, кейс LP-5530: foreground-tester без lsp-тулов отчитался «0 предупреждений», проверив только компилятор; 2026-10-30 — child-mcp, план wiki-mcp-migration):

1. **`forceTopLevelAsync: true`** в `~/.pi/agent/extensions/subagent/config.json` — все делегации только в фоне: foreground-дети ambient-расширения не грузят (web-тулы недоступны; MCP всем детям доставляет child-mcp — см. п. 2). Ключ молча переводит `async: false` верхнего уровня в фон. Пишут дважды: `scripts/setup-subagents.js` (postinstall) и deps-guard на каждом старте (per-key set-if-absent, явные значения пользователя не затираются).
2. **`subagents.defaultSubagentOnlyExtensions`** → `node_modules/@ian-pascoe/pi-lsp/src/index.ts` + `dist/pi/extensions/child-mcp/index.ts` в `~/.pi/agent/settings.json` — child-only LSP и MCP детям (страховка: работает и в фоне, и — если запрет снимут — в foreground; ambient-дискавери не отключает; в фоне дедупится с ambient по каноническому пути — двойной загрузки нет). Пишут дважды: `scripts/setup-subagents.js` (postinstall; свои устаревшие пути после переезда обновляет) и deps-guard (set-if-absent; свои устаревшие чинит, чужой список не трогает).
3. **`child-mcp` — MCP всем детям (план wiki-mcp-migration).** Child-only шим `pi/extensions/child-mcp` (в `pi.extensions` манифеста НЕ входит — там он грузился бы и в primary и затенял builtin `/mcp`, live 2026-10-30) через пакетный экспорт `createMcpExtension` из `@earendil-works/pi-coding-agent` поднимает в ребёнка весь builtin MCP родителя (`~/.pi/agent/mcp.json`: abdt-mcp wiki + microsoft-learn) — снимая прежнее ограничение «full-access дети без mcp__*» (запись `builtin:mcp` в child-only списке SDK-детьми не резолвилась — нет реестра builtin-расширений; инертная запись из списков убирается). Allowlist-агенты несут bare-имена `mcp__abdt_mcp__wiki_*` в `tools:` ($PiToolMap) — проходят в effectiveToolAllowlist ребёнка и активируют зарегистрированные шимом тула. Селектор `mcp:<server>` с шимом не сочетается (две MCP-фабрики в одном ребёнке = падение запуска, live 2026-10-28) — канонических mcp:-селекторов в паке нет.

Сервер LSP стартует лениво — на первом lsp_*-вызове, docs-only дети Roslyn не спавнят. Настройку можно переопределить per-agent фронтматтером `subagentOnlyExtensions` (список агента гасит дефолт). Fallback при недоступном lsp — dotnet format (refs/tester/cleanliness.md).

## Доктрина делегации (зафиксирована владельцем 2026-10-13, не ослаблять)

У каждого субагента свой канон-промт — единственный источник его процедуры, гейтов и инструментов. Задание при делегации — что сделать и факты (цель, скоуп, решения владельца, ограничения), без дублирования процедуры; валидаторам/аудиторам — артефакт и критерии, без выводов и рамок «что не оспаривать» (независимость — их канон).

Оперативное правило — `canon/teamlead.md` (раздел «Формат вызова», «Задание — что, а не как»); глобальный мандат — `pi/instructions/AGENTS.md` (секция «Делегация — что, а не как»). Дети видят весь каталог скиллов (`inheritSkills: true` в dist/pi) и ориентируются сами: jb-слой — скилл `dotnet-inspectcode` (порог SUGGESTION, парсинг, анти-паттерн «не сырой jb» — внутри скилла); правила лестницы — wiki `concepts/mechanical-quality-gates.md`. Фактура-доказательство: задание LLMWIKI-6 2026-10-13 (перечень гейтов без jb вытеснил канонный слой; «решения владельца — оспаривать не нужно»); правки `canon/**` и `pi/instructions/**` не должны ослаблять это правило.

## MCP: встроенный канал pi (pi-mcp-adapter выведен)

Миграция завершена 2026-10-08. Адаптер вернули 2026-09-30 после неудачной
попытки миграции (детям тогда не резолвился `ext:builtin:mcp`), но pi-subagents
0.76+ получил фабрику builtin-MCP для детей (`selectedBuiltinMcpExtension` через
`pi.createMcpExtension`): селектор `mcp:<server>` в tools агента резолвится против
тулов встроенного MCP родительской сессии и подаётся ребёнку через per-session
фабрику — в обоих режимах. Барьер снят, адаптер (его /mcp, OAuth, конфиг —
дубли встроенных) выведен из пака: dependencies, pi.extensions, pi.skills,
postinstall, $PiToolMap (`mcp` → `mcp:microsoft-learn`).

Единственный канал — `builtin:mcp`; конфиг — `~/.pi/agent/mcp.json`
(`mcpServers`: `microsoft-learn` и `abdt-mcp` — корпоративная база знаний wiki,
`exposure: "direct"`; план wiki-mcp-migration). Пишут дважды:
`scripts/setup-mcp.js` (npm postinstall; заодно удаляет устаревший маркер
`-builtin:mcp` из settings.json) и deps-guard на каждом старте сессии
(set-if-absent для серверов, remove-if-present для маркера; чужие записи не
трогаются). Старый `~/.config/mcp/mcp.json` адаптера никем не читается — файл
остаётся на машинах как инертный след (пользовательские серверы не удаляем).
Встроенный `/mcp` и CLI (`pi mcp add/list/login`) управляют тем же файлом.

## Codemode в субагентах

`codemode` (pi builtin, Pi 0.99+) — мета-тул: JS-скрипт ребёнка вызывает тулы сессии
параллельно и фильтрует результат до модели. pi-subagents 0.78+ регистрирует его в
нативных детях через фабрику хоста ТОЛЬКО когда `tools:` агента содержит `codemode`
(full-access дети получают его неявно). Подключён: `$PiToolMap` (`codemode`); canon —
explore/evidence-fact-auditor/spec-auditor/solution-architect (fan-out чтение);
kilo/claude — тула нет (`$null` в `$ToolMap`). Скрипты без fs/сети, тулы проходят те же
гварды, спавн subagent из скрипта запрещён на Pi 0.99+. Совместимость: `piCompat`
>=1.1.0 (проверенные хосты с фабрикой — 1.1.0/1.2.0/1.3.0, 1.4.0/1.5.0; прогон пака на
1.5.0 — 2026-11-03: extension-тулы, codemode и MCP в ребёнке). Детали и проверка — секция
«Codemode в субагентах» в PI.md.

## Self-Harness (оптимизация самого пака)

`harness-optimizer` (role both; запуск — ТОЛЬКО по решению человека: команда `/optimize-harness` или прямой выбор; при запросе без человеческого подтверждения агент останавливается и переспрашивает) — после рабочей
сессии анализирует её ход и по паттерну Self-Harness (Zhang et al., arXiv:2606.09498:
weakness mining -> bounded proposal -> validation) вносит точечные правки в харнес пака:
`canon/**`, `refs/**`, `pi/instructions/**`, `skills/**`, `templates/settings/**`.
Методика, ограничения генератора и append-only журнал прогонов — `refs/harness-optimizer/`.
Запускается в копии пака (cwd — корень пака, там его рабочая область); анализируемая сессия
передаётся путём к транскрипту и может принадлежать другому проекту.
Верификатор живёт вне цикла агента: `scripts/**`, `test-smoke.js`, `dist-manifest.sha256`, `dist/`
ему неизменяемы; коммит изменений — человек, одним пакетом (canon + dist + manifest).

## Стиль

- Язык canon/refs/README — русский; команды и код — как есть.
- Тон агентов: прямой императив, без воды; каждая секция отвечает «зачем/когда».
- Не добавляй в тела агентов то, что можно прочитать по триггеру из refs или wiki.
