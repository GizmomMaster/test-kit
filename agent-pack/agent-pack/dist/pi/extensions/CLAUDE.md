# pi/extensions — заметки для моделей

Секции про отдельные механические гварды; общие правила пака — корневой CLAUDE.md.

## todo-drift: временная защита от «зависших» статусов todo

`pi/extensions/todo-drift` (dist-копия как у остальных расширений) — механический nudge
против застарелых статусов `@juicesharp/rpiv-todo`. Симптом: модель батчит обновления
статусов в конце хода и пропускает последнюю задачу — панель показывает работу, а в
терминале статус последней задачи «висит», хотя хранилище/оверлей rpiv-todo работают
корректно (обновление просто не зафиксировано). Расширение считает non-todo tool-вызовы
после последнего todo-результата: открытые задачи + тишина ≥8 → в следующий
tool-результат дописывается напоминание сверить статусы (cooldown 8, потолок 3 на run).
Логика чистая — `drift.ts` + unit-тесты (тянутся в `test-smoke.js`).

**Временное решение, убрать с фиксом upstream.** Корневая проблема поведенческая,
upstream: juicesharp/rpiv-mono issue #159 (batches completions, пропускает последние);
кандидат — PR #190 (stale-todo reminders + compaction resync), пока не смёрчен;
в rpiv-todo 2.15.0 (проверено 2026-10-29 по changelog) защиты по-прежнему нет: PR #190 (stale-todo reminders + compaction resync) открыт и конфликтует с main. Когда фикс попадёт в релиз: поднять версию зависимости
(`package.json` + `npm install`), проверить, что поведение закрыто, и удалить расширение:
`pi/extensions/todo-drift/`, dist-зеркало, запись в `package.json` (pi.extensions),
блок unit-теста в `test-smoke.js`, этот раздел pi/extensions/CLAUDE.md и строку про `todo-drift` в PI.md.

## python-guard: рантайм-запрет Python

`pi/extensions/python-guard` (dist-копия как у остальных расширений) — механический
запрет Python wiki (topics/overview.md, «Запрет Python-скриптов» — промпт-правило,
модели его регулярно игнорируют). Первый bash/powershell-вызов с python-интерпретатором
(`python`, `python3`, `py`, `pip`, пути/.exe/`$()`-подстановки — матчер в
`match.ts`) один раз за процесс проверяет машину (spawn `--version`, вердикт кэшируется).
Python отсутствует — вызов блокируется с причиной «не ретраить»;
Python есть — вызовы пропускаются (fail-open). Детали — секция «Запрет Python на
уровне рантайма (python-guard)» в PI.md.

## file-mutation-guard: мутации репо-файлов из bash

`pi/extensions/file-mutation-guard` (dist-копия как у остальных, required child
extension через deps-guard) — механическое исполнение правила «Файлы правь тулами
edit/write» (pi/instructions/AGENTS.md): `sed -i`/`perl -i`, `>>`-дописки и
`Add-Content` по файлам репозитория блокируются до исполнения с подсказкой —
«edit с коротким якорем» либо осознанный батч отдельной командой по скиллу
scripting-file-mutations. Пропускаются: батч-формы (xargs, find -exec, for,
≥3 файлов, глоб-таргеты), создание новых файлов (`>`, heredoc-create,
Set-Content/Out-File) и цели вне репозитория (/tmp, $TEMP, абсолютные пути) —
fail-open. Матчер — `match.ts` (чистая функция, unit-тесты в `match.test.ts`
и смоук). Триггер-формулировка — в description скилла scripting-file-mutations
(2026-10-14: мутация, спрятанная в составную bash-команду, — та же
скрипт-мутация). Детали — секция «Гвард скрипт-мутаций репо-файлов» в PI.md.
