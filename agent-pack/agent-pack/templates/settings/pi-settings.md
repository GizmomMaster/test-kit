<!--
  Референс-шаблон настроек pi (пи-кодинг-агента) — БЕЗ секретов.

  pi — третий harness в паке наравне с Claude Code и Kilo. В отличие от них,
  агенты pi пак поставляет раннером-расширением в ~/.pi/agent/agents/, команды —
  как промпт-шаблоны (pi.prompts), скилы — напрямую из пакета (pi.skills).

  Установка: см. README.md (раздел «Установка на новой машине», подраздел
  «pi (третий harness)»). Кратко:
    pi install <путь-к-паку-или-git-url>     # добавляет пак в ~/.pi/agent/settings.json
    pi                                       # первый интерактивный запуск: пак сам
                                             # запросит apiKey aibars и настроит провайдера
    /agent code                              # выбрать primary-агента (code/teamlead/analyst)

  Этот файл — референс/памятка. Реальная конфигурация:
    ~/.pi/agent/settings.json   — пакеты, включённые модели, etc.
    ~/.pi/agent/models.json     — провайдеры (baseUrl, apiKey, модели). apiKey — секрет.
    ~/.pi/agent/.env            — токены скилов (ABDT_GITLAB_TOKEN, JIRA_PAT, CONFLUENCE_PAT).
    ~/.pi/agent/agents/         — агенты (доставляет раннер пака автоматически).
    ~/.pi/agent/primary-agent.json — пины primary-агента по проектам (пишет /agent).
-->

# pi — глобальные настройки агент-пака

## Провайдер моделей (aibars)

Пак умеет настраивать провайдер `aibars` (aibars.akbars.tech) автоматически:

- При первом интерактивном запуске pi, если провайдер `aibars` ещё не настроен,
  пак спросит apiKey и запишет его в `~/.pi/agent/models.json` + включит модели.
- Повторно: `/setup-aibars` (запросит ключ и настроит вручную).

Модели aibars, используемые паком: `qwen400b` (основная), `glm52`, `qwen27bx4`, `ds4-flash`.
Маппинг моделей агентов: abdt-all/qwen400b → aibars/qwen400b, glm52 → aibars/glm52,
qwen27bx4 → aibars/qwen27bx4, ds4-flash → aibars/ds4-flash.

## Токены скилов (GitLab / Jira / Confluence)

pi (в отличие от Claude/Kilo) не загружает `.env` сам, но скилы пака читают токены
из harness-`.env`. Для pi это `~/.pi/agent/.env` (gitignored, на машину):

```
# ~/.pi/agent/.env
ABDT_GITLAB_TOKEN=<token>     # scope: read_api, read_repository
JIRA_PAT=<token>              # read-only PAT Jira (Data Center)
CONFLUENCE_PAT=<token>        # read-only PAT Confluence (или упадёт на JIRA_PAT)
```

Детекция пути: скил, установленный в `~/.pi/agent/skills/...`, читает `~/.pi/agent/.env`;
если путь не совпадает (симлинки/кастом), работает фолбэк по env-переменной `PI_CODING_AGENT=true`.

## Агенты

Роли (канон, frontmatter `role`): primary / both / subagent. **Актуальный список и роли — в пикере `/agent`**;
ниже — только устойчивые контракты: `code` (основной .NET-агент), `teamlead` (координатор-диспетчер),
`analyst` (BRD), `qa` (приёмка), `planner` (декомпозиция) и субагенты (coder, reviewer, аудиторы и др.).

Выбор primary-агента:
- `/agent` — интерактивный список.
- `/agent <name>` — выбрать сразу (например `/agent code`).
- Выбор сохраняется по проектам в `~/.pi/agent/primary-agent.json` (карта
  `{каталог: агент}` — смена агента в одном проекте не влияет на другие) и
  показывается в статус-баре (заголовок `primary: <name>`).

Делегирование субагентам — инструмент `subagent` (бандл-расширение
`pi-subagents`, nicobailon, ставится вместе с паком): одиночный вызов или
workflow-скрипты (`runs.run`/`runs.all`); изолированный контекст, стриминг,
учёт токенов/стоимости. Агенты доставляются из пакета в `~/.pi/agent/agents/`
автоматически при загрузке расширения.

Встроенные агенты pi-subagents (`scout`, `researcher`, `worker`, `reviewer`,
`oracle`, `delegate`, …) паком не используются и **отключены**: ключ настроек
`subagents.disableBuiltins: true` пишет `deps-guard` при каждом `session_start`
(merge per-key: существующие `subagents.*` настройки пользователя сохраняются,
явно выставленный `disableBuiltins` не трогается). Вопросы ребёнка человеку идут
нативно через `contact_supervisor` — конфиг `~/.pi/agent/extensions/subagent/
config.json` с `intercomBridge: {"mode": "always"}` создают `postinstall`
(`scripts/setup-subagents.js`) и `deps-guard`, если файла ещё нет. Это
гарантирует срабатывание и для локальной установки, где `postinstall` не
перезапускается. Поведение — «создать если нет»: существующие настройки
пользователя не перезаписываются.

## TUI (полноэкранный режим)

Fullscreen — дефолт самого pi начиная с 1.0.0; пак ничего не дописывает в settings.
Сменить режим — `/settings` → tui mode или флаг `--tui-mode regular` (обычный
скроллбек терминала). Выбор сохраняется в `~/.pi/agent/settings.json` (`tuiMode`).

## Команды (промпт-шаблоны)

Команды пака (`/build`, `/test`, `/debug`, `/task-start`, `/ingest-pr` и др.) в pi
исполняются текущим агентом как промпт-шаблоны (pi.prompts) — аналогично Claude/Kilo.

## LSP (@ian-pascoe/pi-lsp)

Расширение читает только ключ `"lsp"` из `~/.pi/agent/settings.json` (проектный — доверенный
`<проект>/.pi/settings.json`). Каталога серверов по умолчанию НЕТ — секция `lsp.servers`
обязательна. C#-сервер ставится отдельно: `dotnet tool install -g roslyn-language-server`.
На Windows в `command` указывайте shim **с расширением** (`roslyn-language-server.cmd`):
dotnet-тул кладёт в `~/.dotnet/tools` только `.cmd`-шим, а pi-lsp спавнит через cross-spawn
с `shell: false` без PATHEXT-резолва — команда без расширения даёт ENOENT при каждом старте
(сервер помечается failed, в панели LSP — крест). На Linux/macOS шим без расширения и работает.
`rootMarkers` важны для монореп с подмодулями: ближайший предок с маркером становится
корнем сервера (worker со своим `.sln` — свой корень, не корень aibars).

```json
{
  "lsp": {
    "timeouts": { "initializeMs": 120000, "requestMs": 15000, "diagnosticsMs": 15000, "shutdownMs": 5000 },
    "servers": {
      "csharp": {
        "command": "roslyn-language-server.cmd",
        "args": ["--stdio", "--autoLoadProjects"],
        "languages": [{ "extensions": [".cs", ".csx"], "languageId": "csharp" }],
        "rootMarkers": [".sln", ".csproj", ".git"]
      }
    }
  }
}
```

Ограничение протокола: fix-all для C# Roslyn отдаёт только через кастомный протокол vscode-csharp —
тул code_actions не применит его (для остальных серверов стандартные код-действия работают).
Юзинги для C# агент правит сам и проверяет post-edit диагностикой/компиляцией.

## Недостающие инструменты

pi не имеет встроенных `webfetch`, `websearch`, `ask_user` — пак поставляет их
расширением:
- `webfetch` — GET URL, возвращает текст.
- `websearch` — поиск через интранет-бэкенд `ABDT_WEBSEARCH_URL`/`ABDT_WEBSEARCH_KEY`
  (GET `<url>?q=<query>`). Публичные поисковики из корпоративной сети недоступны; без бэкенда
  инструмент честно сообщает, что веб-поиск отключён, и предлагает спросить у человека.
  Локальный вариант бэкенда — SearXNG в docker: `templates/docker/searxng/` (референс
  деплоя, `127.0.0.1:8888`, JSON-API); в `.env` тогда пишется
  `ABDT_WEBSEARCH_URL=http://127.0.0.1:8888/search?format=json`.
- `github_search` — поиск по GitHub (repo/code/issue/pr). Code-search требует `GITHUB_TOKEN`.
- `library_docs` — актуальные доки библиотеки (NuGet-метаданные + llms.txt/README проекта).
  Только публичные пакеты: для `Abdt*` — скилл `abdt-gitlab` (корпоративный GitLab).
- `ask_user` — интерактивный вопрос пользователю.

Ключи можно хранить в `~/.pi/agent/.env` (пи сам `.env` не грузит — расширение импортирует
только ключи `ABDT_WEBSEARCH_URL`, `ABDT_WEBSEARCH_KEY`, `GITHUB_TOKEN`;
переменные окружения имеют приоритет):

```
# ~/.pi/agent/.env (дополнение к токенам скилов)
# GITHUB_TOKEN=<fine-grained token>   # необязательно; разблокирует github_search type=code
# ABDT_WEBSEARCH_URL=<intranet url>    # необязательно; интранет-поиск для websearch
# ABDT_WEBSEARCH_KEY=<bearer>
```

Токен GitHub обязательно запросить у пользователя ДО любого fallback при 403/429 от GitHub или при code-search без токена (rate limit — без токена ~10 запросов/мин на общий IP корпоративной сети): fine-grained PAT, Public repositories (read-only), без дополнительных разрешений; сохранить строку `GITHUB_TOKEN=...` в `~/.pi/agent/.env` (подтверждение по маске, полное значение не эхоить — протокол как у `ABDT_GITLAB_TOKEN`); следующий вызов `github_search` подхватит ключ без перезапуска. Субагент спрашивать не может — не ретраить, отказ с причиной в отчёт. При отказе пользователя — fallback: `type=repo|issue|pr` (работают без токена) или webfetch точного URL; подменять code-search webfetch/websearch-ом, не спросив, запрещено. Переменная окружения имеет приоритет над `.env`.
