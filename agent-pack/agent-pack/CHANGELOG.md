# Changelog

Формат: дата-версия = тег в git (`v<дата>`). Полные основания — журнал
Self-Harness `refs/harness-optimizer/history.md` (append-only): на каждую
находку — доказательство из транскриптов, вердикт, базлайны.

## 2026.11.26

Покрытие кейсов TestRail автотестами разработчиков (OpenSpec change
`testrail-autotest-coverage`, репозиторий test-kit).

- Стадия 1: analyst → qa (режим «дизайн»: черновики TC-xx в `docs/tests/<EPIC>/test-cases.md`,
  поиск существующих кейсов REUSE/UPDATE) → planner (раздел «Покрытие кейсов» — намерение
  покрытия, оценка автотестов от него); выгрузка qa после заведения подзадач, TC-xx → C-id.
- Стадия 2: AT-xx в плане верификации (solution-architect) или в матрице (tester); метка
  `Trait("TestRail", "C<id>")` — разрешённое исключение из запрета трассировки (coder, reviewer,
  solution-architect); spec-auditor сверяет AT-xx с намерением; reviewer — ассерты против шагов
  кейса и матрицу против факта; teamlead передаёт tester'у путь к матрице.
- Стадия 3: qa (режим «приёмка») — объём ручного прогона по фактическому статусу покрытия,
  результаты CI из `coverage-report.json` или от пользователя.
- refs: `qa/coverage-scale.md`, `qa/coverage-matrix.md` (YAML-схема), `qa/modes.md`,
  `planner/coverage-intent.md`, `tester/coverage.md`; обновлены `qa/testrail-format.md`,
  `qa/testrail-coverage.md`, `analyst/review-handoff.md`, `planner/aibars.md`.
- Скилл testrail-api: `scripts/add_section.sh` (секция `Change Request/<KEY>`).
- Baselines: qa 9742→8120, analyst 13712→13677, planner 12628→12627, coder 4059→4116,
  tester 3072→3133, reviewer 3442→3561, solution-architect 7722→7852, spec-auditor 3555→3682,
  teamlead 15112→15223.

## 2026.11.12

Self-Harness, разбор LP-5570 (aibars-otdbriss, 2026-11-11) по заданию владельца: «почему
пришлось давать ссылку на репу Marten» + «факты об изученных API — в спеку с ссылками,
чтобы coder/tester не ресерчили заново».

### Накопленные прогоны 10–11.11 (Self-Harness)
- `canon/solution-architect.md`: триггер «самопис vs библиотека» (проверка пакета —
  `dotnet package search`/`library_docs`/microsoft-learn — до самописной реализации);
  поведенческие утверждения о коде/библиотеке — тот же стандарт проверки, что имена API;
  ревизионная дисциплина (ревизия спеки не снимает/не ослабляет покрытие молча);
  probe-протокол: зонд — file-based app в `docs/specs/<KEY>/`, shell += `dotnet run*`
  (6475→7241).
- `canon/spec-auditor.md`: контракт ре-аудита (каждый прежний finding закрыт по существу +
  регресс-чек всех закрытых + критерии шага плана); источник «`mcp` (microsoft-learn)»
  назван явно (3095→3383).
- `canon/reviewer.md`: мехшаг «Механика репо» — .editorconfig в корне, отсутствие —
  замечание-эскалация; формат-нормализация файлов вне скоупа — замечание, тихий приём
  запрещён (3488→3422).
- `canon/teamlead.md`: таймаут обязателен для шагов с долгой записью артефактов
  (спека, крупный отчёт); resume не принимает model override — задокументировано в
  refs/teamlead/subagent-timeout.md (15145→15112).
- Зависимости: pi-subagents 0.87.0→0.88.0.

### Аудит скиллов (backlog B-1, исполнен 2026-11-12)
- Скиллы: 15 удалено по аудиту использования (метод B-1: 854 транскрипта, 35 проектов,
  ~2 месяца) + подтверждению владельца — мета-скиллы авторов (create-custom-agent,
  create-skill, create-skill-test, skill-creator), внутренний диспетчер
  code-testing-extensions, сироты апстрима configuring-opentelemetry-dotnet и
  minimal-api-file-upload, нишевые с нулевой фактурой (dotnet-pinvoke, setup-local-sdk,
  dotnet-trace-collect, dump-collect, microbenchmarking, test-smell-detection,
  test-tagging, test-gap-analysis); canon/code.md почищен; секция skills стартового
  контекста 20594→14440 символов (−30%).
- Ре-синк оставшихся вендоренных скиллов с dotnet/skills main (локальных правок не было —
  чистый дрейф; 38 файлов, новые references/scripts); висячие ссылки на удалённые
  вычищены в coverage-analysis/test-anti-patterns; dotnet-template-engine (6 подскиллов)
  оставлен решением владельца.
- Установщики: sweep stale-копий скиллов — линк-поверхности (pi/Kilo/~/.agent-pack)
  чистятся сами, копия в кэше Claude-плагина подрезается до текущего набора пака при
  каждой установке/обновлении (scripts/setup.ps1 + setup-linux.sh); см. README.

### Спецификация: проверенные факты с перепроверяемыми указателями (solution-architect, coder, tester, spec-auditor)
- Факт из LP-5570: тестер выдумал владельца `Brightside/Marten` и потерял ~6 минут на 404-х;
  канонический URL репозитория всё время лежал в локальном nuspec (`<repository url>`),
  а спека не несла указателей источников — потребители ресерчили заново.
- `canon/solution-architect.md`: каждый факт в «Проверенных фактах» несёт перепроверяемый
  указатель (точный URL, локальный путь с версией пакета — xml-doc/nuspec, вывод зонда);
  URL репозитория пакета — из nuspec (`<repository url>`), владельца не угадывать;
  «Проверенные факты» — общий кэш ресёрча для coder/tester. Зонд: в репо с CPM —
  `#:property ManagePackageVersionsCentrally=false` (NU1008 от унаследованного
  Directory.Packages.props, репро 2026-11-12).
- `canon/coder.md`, `canon/tester.md`: факты о внешних API — сначала «Проверенные факты»
  спеки; указатель перепроверяется одним шагом (не ресёрч с нуля), расхождение — факту нет
  доверия, сообщение Team Lead («делай, но критикуй», по формулировке владельца).
- `refs/tester/unknown-apis.md`: рецепт nuspec (`<repository url>`) + правило перепроверки
  указателей + факт инцидента.
- `canon/spec-auditor.md`: факт без перепроверяемого указателя — находка `UNVERIFIED_API`.
- Baselines (измерено, рост санкционирован заданием владельца): solution-architect
  7241→7722, coder 3883→4059, tester 2984→3072, spec-auditor 3383→3555.
- `canon/harness-optimizer.md`: editPaths += `CHANGELOG.md` (по решению владельца:
  changelog — обязательный шаг подготовки коммита; применено mid-session через
  штатную доставку dist→установленная копия + touch каталога).

### Зонд solution-architect: тест на dotnet-script (эмпирика)
- Изолированный file-based app (`dotnet run probe.cs`, `#:package Marten@9.37.0`) — 9 с
  (кэш-хит); в CPM-репо без фикса — NU1008, с `#:property ManagePackageVersionsCentrally=false`
  — 4 с; dotnet-script 2.0.1 (.csx, `#r "nuget: ..."`) — 4–5 с, в CPM-репо работает без фикса.
- Решение владельца: один механизм — file-based app (нулевые зависимости при SDK 10,
  полная семантика C# против Roslyn-скриптинга); dotnet-script удалён с машины после теста,
  в пак не добавляется (плюсы — только старые SDK/REPL/#load, для зондов не нужны).

### Аудит скиллов против апстрима dotnet/skills (отчёт, правок не вносилось)
- 36 скиллов пака: 6 идентичны апстриму, 23 отстают (апстрим активно развивается,
  последний push 2026-11-12), 12 собственных/корпоративных; в апстриме 84 новых скилла.
- Синхронизация — отдельный прогон по решению владельца: слепая перезапись затрёт
  локальные адаптации (прецеденты: migrate-vstest-to-mtp fallback-секция 2026-10-16,
  csharp-scripts replace.cs).

## 2026.11.10

Релиз: мердж `feature/wiki-mcp-migration` в master (`0eefbe3`) 2026-11-10, CI validate зелёный
(мастер-пайплайн 948499). Совместимость pi 1.5.1 проверена 2026-11-10: breaking changes
(deprecated `GrepOperations.readFile`, omit пустого `tools`) пак не затрагивают; зависимости
на актуальных версиях (pi-subagents 0.87.0, pi-lsp 0.15.5, rpiv-* 2.15.0).

### База знаний: чтение wiki — только MCP (wiki-mcp-migration; pi, Claude, Kilo)
- Файловый клон `~/.local/share/llm-wiki/` выведен из канала чтения во всех harness: стандарты
  читаются MCP-тулами сервера `abdt-mcp` (`wiki_index/wiki_read/wiki_search/wiki_list`); клон
  `abdt.llm.wiki` и проектные `docs/wiki/` — канал внесения изменений (запись — git-MR).
  Мандат синхронно в трёх носителях: pi `AGENTS.md`, Claude `claude-md.md`, Kilo
  `~/.agent-pack/refs/wiki-mandate.md` (инжектится лоадером, kilo.jsonc не пишется).
- pi: child-only шим `pi/extensions/child-mcp` — детям доставляется builtin MCP родителя
  (через `subagents.defaultSubagentOnlyExtensions`; в `pi.extensions` манифеста НЕ входит —
  не затенять builtin `/mcp`); allowlist-агенты несут bare-имена `mcp__abdt_mcp__wiki_*`;
  `deps-guard` и `setup-subagents.js` пишут/чинят child-only пути.
- Claude: `.claude-plugin/plugin.json` += `mcpServers.abdt-mcp`; генератор мапит токен `mcp`
  claude-ветки в 5 wiki-тулов `mcp__plugin_agent-pack_abdt-mcp__*`; шаблон `claude-md.md` —
  MCP-first мандат (убран @-импорт клона); live-приёмка 2026-11-03 (плагинный primary +
  allowlist-ребёнок наследуют MCP).
- Kilo: loader инжектит `mcp["abdt-mcp"]`, wiki-мандат и permission-ключи; live-проба
  headless `kilo run` — 19 Topics, мандат виден сессии как
  `Instructions from ~/.agent-pack/refs/wiki-mandate.md`.
- Грабли MCP-чтения (репро 2026-11-02/03) — правила во все зеркала мандата: ссылки оглавления —
  имена страниц без префикса, не пути `wiki_read`; `[wiki.path_not_found]` — ретрай через
  `wiki_search`/префикс `wiki/`; усечённая выдача — файл полного вывода (`read` offset/limit),
  `wiki_search` — точечный добор. TLS: user-level `NODE_USE_SYSTEM_CA=1` для node-рантаймов
  (Kilo-бандл подключается и без него).
- Механизм wiki-цикла: `refs/wiki-schema.md` (схема формата + контрибьюторский цикл),
  `refs/wiki-tools/lint-wiki.sh`; claude/kilo-only дополнения команд `init-wiki`/`lint-wiki`/
  `ingest-source`; файловые ссылки на wiki в refs/skills переведены на MCP
  (`approaches`, `cleanliness`, `abdt-gitlab`, `testrail-api` — починена мёртвая ссылка).

### Конвейер AI SDLC: ревью canon по recommendations (прогон 2026-11-04)
- `reviewer`: done = завершено + вердикт (Approved/Changes Requested); blocked — только
  невозможность выполнить работу; статус-формат `planner` синхронизирован.
- `template-scaffolder`: образцы кода → `refs/template-scaffolder/templates.md`
  (тело 5873→3106); `debug`: гипотезы CS-ошибок → `refs/debug/cs-hypotheses.md`,
  фокус тела на корневой причине.
- `tester`: editPaths +docs/reports/**; запрет менять ожидания без смены требований;
  порог покрытия — преграждающий QG (владелец: CI 30% unit-тестов и растёт; wiki
  `topics/testing`/`entities/coverlet` разведены: ориентир 70–80% vs порог CI).
- `analyst`: allowlist +read-only `cut/sort/file` (14 блоков гварда за 2 сессии); Spike-оговорка
  шлюза 1; `spec-auditor`/`requirements-consistency-auditor`: +PLATFORM_ASSUMPTION,
  +BUSINESS_VALIDATION_REQUIRED; `planner`: строка spec-auditor в таблице исполнителей.
- Команды: `modify-template` +write, `lint-wiki` +edit/write; `build-template` — git clean
  только bin/obj/build; `test` — Trait-фильтры через скилл run-tests; `init-wiki` — нумерация
  без скачков; `test-template` — docker login на человеке; `optimize-harness` — pi-only
  делегат = subagent.
- Прочее: qa (+vault/+kibana), explore (пустые диагностики ≠ компиляция/существование),
  coder (NoWarn сам не добавляет; checkout/switch — git-мутация), tech-writer (exit-форма
  MR-проверки), ask, code, evidence-fact-auditor, harness-optimizer (журнал не откатывается
  при красном прогоне). Baseline-изменения в `canon/baseline.json` (росты согласованы
  владельцем; template-scaffolder/debug/tech-writer/ask/evidence — уменьшение).

### Зависимости (2026-11-05)
- pi-subagents 0.84.0→0.87.0 (0.85 — security: resume/auto-resume не доверяют записям в папке
  прогона, прогоны, начатые до обновления, не резюмится — перезапуск workflow с `reuseFrom`;
  0.86 — сессия не теряет subagent-тулы после compaction при reload/обновлении внутри сессии;
  0.87 — stop с `drain: true` гасит workflow без потери работающих детей, модель `provider/id`
  всегда запускается на своём провайдере, `defaultInheritGlobalContext`, multi-window фиксы).
  pi-lsp 0.15.2→0.15.5 (pi-utils 0.11→0.13). Пины `test-smoke.js` синхронизированы.
  rpiv-todo 2.15.0 без изменений — фикс stale-todo (PR #190) не смёржен, todo-drift остаётся.
- Новый патч `scripts/patches/pi-lsp-stderr-write-race.patch` (в upstream 0.15.5 фикса нет):
  запись stderr-tail LSP-сервера — best-effort; пул удаляет stderr-каталог при финализации
  ребёнка, и хвостовой чанк в удалённый путь (ENOENT) незащищённым rejection убивал раннер
  до записи финального результата (11+ kill child-ранов 2026-11-05/06). Применяется
  postinstall'ом (`apply-patches.js`).

### Прогоны Self-Harness 06–10.11 (накопление релиза)
- atelier-panel: фикс stale ctx в session_shutdown после reload — shutdown-хендлер эмитил
  unregister через module-level apiRef; try/catch + drain.
- `coder`: правило против повторов — одна и та же команда максимум дважды, дальше диагностика
  причины (7 транскриптов 09.11: одинаковые bash-вызовы ×3–×11); тело 3931→3883.
- `teamlead`: revive-петля — 2+ revive подряд без нового факта = петля, сначала status + хвост
  лога и изменённое задание (`refs/teamlead/subagent-timeout.md`); kill долгих спек таймаутом
  и LSP-crash ретрай — там же.
- Делегации: good/bad-пара «что, а не как» в `refs/teamlead/examples.md` (5–6 из 19 делегаций
  05–06.11 с утечкой процедуры/гейтов в промпты);
  `$PiToolMap`: allowlist-агенты получили `mcp__microsoft_learn__*` (раньше только abdt-wiki).
- Дубли сабагентов: правило факта запуска в pi-only секции `canon/teamlead.md` — подтверждение
  запуска = toolResult с `Async: <агент> [<id>]`, сомнение (сбой счётчика todo и т.п.) факт
  не отменяет; перепроверка только `status` по id, повторная делегация = дубль (прецедент
  10.11: 4 рана вместо 2, остановлено пользователем; тело 15162→15145, baseline снижен).
- Скилл `scripting-file-mutations`: escape-тяжёлые блоки (`\e[`, `\x`, regex с бэкслешами) —
  сразу скриптовая пересборка от pristine-источника (`git show HEAD:file` + awk); длинный
  oldText на них промахивается даже после byte-check (2 промаха, ~20 ходов, прецедент 10.11).

## 2026.10.29

Релиз: аккумуляция 2026-10-29 (`76a9c1d`) — в master 2026-10-29, CI validate зелёный
(пайплайн 939513).

### Конвейер AI SDLC: статусы и планы (прогон 27.10)
- `teamlead`/`task-start`: до финального ответа — строка среза `done` + дата в эпик-статусе
  (файл репозитория, не Jira-переход); план подзадачи — страница-указатель на мелкий план
  эпика (ссылка, KEY↔slug, вариант базы А/Б, дата) вместо дословной копии; requirements
  среза — цель одной фразой + ID критериев со ссылкой на BRD (критерий без ID — дословная
  цитата), без пересказа содержания.
- `planner`: эпик-статус срез-гранулярный (`<slug>`, одна строка на срез), номера шагов —
  только в подзадачных файлах.
- `tech-writer`: планируемая формулировка для зависимостей, дозревающих после мержа.

### Делегации: таймаут при спавне, финализация детей (прогон 29.10, LLMWIKI-8)
- `teamlead`: таймаут и checkpoint задаются только при спавне — `timeoutMs`
  2700000–3600000, `checkpointBeforeDeadlineMs` 120000–180000; после спавна не поднять
  (`update` правит конфиг агента для будущих ранов, живой ран не трогает).
- `coder`/`tester`: артефакты шага записываются до строки статуса (след типового kill на
  финализации и восстановление из лога рана — в `refs/teamlead/subagent-timeout.md`).
- `coder`: версии NuGet — только запросом к фиду (`dotnet package search` / restore-проба);
  веб-поиск версий и парсинг сайтов запрещены.
- `tester`: клонирование репозиториев ради сигнатур запрещено — пробник компиляцией
  (`refs/tester/unknown-apis.md`).

### Аналитика: аудит BRD в гейте 1 (прогон 29.10)
- `analyst`: HARD-GATE — BRD/Mini-BRD выносится на гейт 1 только с пройденным аудитом:
  Architectural — этапы B и C + Dashboard; Bounded — лёгкий hallucination-аудит (один вызов
  `hallucination-integrity-auditor`), silent promotion проверяется до гейта.
- Триггер этапа A операционален: BRD на внешних источниках → этап A обязателен; отказ —
  вслух одной строкой с причиной. Дельта-изменения BRD: минорный бамп — этап C изменённых
  секций, мажорный — полный A–C. Dashboard аудитов — пункт user review gate
  (`refs/analyst/review-handoff.md`).

### Baseline и зависимости
- Baseline: analyst 13335→13752, coder 3588→3864, teamlead 15151→15271, tester 2785→2828
  (рост от правок прогонов, разрешён владельцем).
- Зависимости: pi-subagents 0.81.0→0.84.0 (security GHSA-6v8j-6w28-2w8r — песочница
  workflow-скриптов), rpiv-todo 2.13.9→2.15.0 (batch create), rpiv-ask-user-question
  2.13.9→2.15.0 (notesKey для кириллицы), pi-lsp 0.15.1→0.15.2; пины в `test-smoke.js`
  синхронизированы, строка todo-drift в CLAUDE.md обновлена (в 2.15.0 защиты PR #190
  по-прежнему нет, проверено 2026-10-29).

## Архив (релизы до 2026.10.26)

Полные записи этих релизов — в git-истории тегов (`git show v2026.10.26:CHANGELOG.md`)
и в журнале Self-Harness `refs/harness-optimizer/history.md`:

- **2026.10.26** — Kilo-плагин: автоматизация пользовательских секций `kilo.jsonc`
  (инжекты permissions/instructions/lsp, README разгружен до пользовательской инструкции).
- **2026.10.23** — совместимость pi 1.4.0; pi-subagents 0.78.0→0.81.0, pi-lsp 0.15.1.
- **2026.10.16** — Kilo и Claude Code: поставка нативными плагинами вместо junctions;
  мехгейты качества (LSP/jb-слой обязателен); file-mutation-guard; codemode в субагентах;
  pi 1.3.0.
- **2026.10.09** — миграция на nicobailon/pi-subagents 0.76.1; скилл `dotnet-inspectcode`
  (Rider-слой без IDE); единый builtin MCP-канал; deps-guard: самопочинка дрейфа версий.
