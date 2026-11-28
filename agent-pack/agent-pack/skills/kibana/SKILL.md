---
name: kibana
description: "Read-only access to corporate Kibana logs (OpenSearch Dashboards): cluster status, index-pattern lookup, log search by text/time/level, tail latest records, raw DSL queries via console proxy. Use when you need to read application/infrastructure logs for diagnostics, error investigation, or as evidence for BRD/reports (e.g. «посмотри ошибки за последний час в afds-test»). Credentials (KIBANA_USER + KIBANA_PASSWORD, Basic auth) are read from the harness .env (~/.claude/.env for Claude Code, ~/.config/kilo/.env for Kilo, ~/.pi/agent/.env for pi); request and save them (masked) when missing. DO NOT USE FOR: changing dashboards, saved objects, or index settings (this skill only reads), querying other log systems, or metrics monitoring (use the matching tool/skill)."
---

# Corporate Kibana logs (read-only)

Read logs from the corporate OpenSearch Dashboards cluster without leaving the
terminal. All operations are **read-only**: the bundled scripts never create,
modify, or delete anything.

- **Example instance:** https://kibana-test.akbars.tech/ (built-in default —
  the TEST environment; override `KIBANA_BASE_URL` for other environments)
- **Platform:** OpenSearch Dashboards 2.9.0 (кластер за балансировщиком,
  узлы `t-elk1-crd0x`); под интерфейсом «Kibana» — Elasticsearch-совместимый
  бэкенд с плагином security
- **Auth:** HTTP Basic (`KIBANA_USER` / `KIBANA_PASSWORD`), валидируется
  доменной учёткой; права на индексы определяются ролями аккаунта
  (например, `g-kibana-test-afds` → чтение `afds-test-*`)

## When to Use

- «Посмотри логи приложения X за последний час / найди ошибки с текстом Y».
- Диагностика инцидента: хвост логов, поиск по trace-id / RequestId /
  exception-тексту, проверка, долетел ли запрос до сервиса.
- Логи как **источник бизнес-фактов** для BRD/отчёта — каждый факт
  трассируется до записи лога (индекс + timestamp).
- Обзор, какие индекс-паттерны доступны аккаунту (`patterns`).

## When Not to Use

- Изменение дашбордов/сейвед-объектов/настроек индексов — read-only.
- Сторонние лог-системы (Grafana Loki, CloudWatch) — используйте их тулы.
- Метрики/дашборды мониторинга — это не про логи.

## Authorization (credentials)

Credentials are resolved in this order (first non-empty wins):

1. Process environment variables;
2. The harness `.env` file (the scripts are **harness-aware**):

| Harness | Skill location | `.env` file |
|---------|----------------|-------------|
| Claude Code | `~/.claude/skills/kibana/` | `~/.claude/.env` |
| Kilo | `~/.config/kilo/skills/kibana/` | `~/.config/kilo/.env` |
| pi | `~/.pi/agent/skills/kibana/` | `~/.pi/agent/.env` |

| Variable | Required | Purpose |
|----------|:--------:|---------|
| `KIBANA_USER` | ✅ | Доменная/сервисная учётная запись с правом чтения нужных индексов |
| `KIBANA_PASSWORD` | ✅ | Пароль этой учётной записи |
| `KIBANA_BASE_URL` | — | Optional override; built-in default `https://kibana-test.akbars.tech` |

> **Права:** роль аккаунта задаёт, какие индексы читаются. Если роль —
> `g-kibana-test-afds`, то читаются `afds-test-*`; запросы к чужим индексам
> вернут HTTP 403 `no permissions for [indices:data/read/search]`. Нужны
> другие индексы — запросите расширение роли у администраторов кластера.

### Creating / updating the `.env`

Add two lines (no surrounding quotes, LF line endings) to the harness `.env`:

```
KIBANA_USER=<login>
KIBANA_PASSWORD=<password>
```

(`KIBANA_BASE_URL` is only needed when pointing at another environment.)

Or save interactively — the password is piped through stdin, never passed as a
command-line argument, and only a masked confirmation is printed:

**Windows (PowerShell):**
```powershell
# $user/$password captured via the question tool, kept in memory
"$user`n$password" | & <skill>/scripts/Save-KibanaCredentials.ps1
```

**Linux / macOS (bash):**
```bash
printf '%s\n%s\n' "$user" "$password" | bash <skill>/scripts/save-kibana-credentials.sh
```

The save script upserts `KIBANA_USER` / `KIBANA_PASSWORD`, removes previous
Kibana lines, preserves unrelated keys (e.g. `ABDT_GITLAB_TOKEN`, `JIRA_PAT`),
and prints the login plus a masked password confirmation (last 4 characters).
The optional flag `-KibanaBaseUrl` / `--kibana-base-url` upserts the override
URL line.

### Credential safety

- Never print the password to chat, logs, or response bodies; verify presence,
  not values.
- Never put credentials into any saved artifact (BRD, docs, code) — they are
  secrets.
- If a credential leaks, change it and re-save with the save script.

## Commands

All commands run from the project directory. `<skill>` below is the skill
root — for Claude Code `~/.claude/skills/kibana`, for Kilo
`~/.config/kilo/skills/kibana`, for pi `~/.pi/agent/skills/kibana`.

| Command | Windows (pwsh) | Linux / macOS (bash) |
|---------|----------------|----------------------|
| Cluster status | `& <skill>/scripts/Invoke-Kibana.ps1 status` | `bash <skill>/scripts/invoke-kibana.sh status` |
| Find index patterns | `& <skill>/scripts/Invoke-Kibana.ps1 patterns afds 50` | `bash <skill>/scripts/invoke-kibana.sh patterns afds 50` |
| Search logs | `& <skill>/scripts/Invoke-Kibana.ps1 search <pattern> [text] [opts]` | `bash <skill>/scripts/invoke-kibana.sh search <pattern> [text] [opts]` |
| Tail latest logs | `& <skill>/scripts/Invoke-Kibana.ps1 tail <pattern> [N]` | `bash <skill>/scripts/invoke-kibana.sh tail <pattern> [N]` |
| Raw ES DSL | `& <skill>/scripts/Invoke-Kibana.ps1 raw <es-path> [method] [json]` | `bash <skill>/scripts/invoke-kibana.sh raw <es-path> [method] [json]` |

### `search` options

```
search <pattern> [text] [--last 15m|1h|1d|7d] [--from ISO] [--to ISO]
                [--time-field @timestamp] [--filter FIELD=VALUE]...
                [--size 20] [--order desc|asc] [--source f1,f2] [--full]
```

- `text` — Lucene query_string (e.g. `TimeoutException`,
  `"GET /health"`, `RequestId: "abc-123"`); кавычки экранирует скрипт.
- `--last 1h` — фильтр по времени `gte: now-1h` (не совмещайте с `--from` —
  `--last` перекрывает его).
- `--time-field` — имя поля времени. По умолчанию `@timestamp` (app-логи);
  для k8s-логов (fluent-bit) укажите `--time-field timestamp`.
- `--filter Level.keyword=Error` — точный term-фильтр, повторяемый.
- `--size` — максимум 200 (по умолчанию 20). `--source` — оставить только
  указанные поля. `--full` — не обрезать JSON каждого хита (по умолчанию
  обрезается до ~800 символов).
- Сортировка всегда по `--time-field` c `unmapped_type: date` — не падает на
  индексах без этого поля.

### Output shapes

- `status` → `Name:`, `Version:`, `Overall: green — Looking good`.
- `patterns` → `Total: N`, затем по строке на паттерн (заголовок = имя
  индекс-паттерна, например `afds-test-*`).
- `search` / `tail` → `Total: N` (`+` после числа означает «больше 10000»),
  затем на каждый хит: строка-заголовок `--- #i <индекс> | <время>` и JSON
  `_source` (обрезанный). Время берётся из `--time-field`, иначе из
  `@timestamp`, иначе из `timestamp`. При частичном сбое шардирования после
  `Total:` добавляется `Shards: N of M failed — partial result. First failure:
  <причина>` — ответ при этом HTTP 200 (типичный случай — security_exception
  на части индексов, см. Troubleshooting).
- `raw` → сырой JSON ответа Elasticsearch (обрезан до ~20000 символов).

## API endpoints

Соответствие команд и эндпоинтов (норматив — elastic.co/docs/api/doc/kibana
и Elasticsearch API):

- `status` → `GET /api/status` — документированный API статуса.
- `patterns` → `GET /api/saved_objects/_find` — документированный поиск
  сейвед-объектов (в Kibana 8+ аналог — `/api/data_views`).
- `search`/`tail` → `POST /internal/search/opensearch` — **внутренний**
  эндпоинт OpenSearch Dashboards (не часть публичного API; в Elastic Kibana 9
  внутренние эндпоинты ограничивают). После обновления кластера, если он
  перестанет отвечать, эквивалент через консольный прокси:
  `raw "/<паттерн>/_search" POST '<тот же ES DSL>'`.
- `raw` → `GET|POST /api/console/proxy?path=…&method=…` — прокси Dev Tools
  Console к Elasticsearch API (`_search`, `_count`, `_field_caps`, `_msearch`).
- Заголовок XSRF: у OSD — `osd-xsrf`, у Elastic Kibana — `kbn-xsrf`; при
  переносе скриптов на Elastic-кластер замените имя заголовка.

## Workflow (mini-process)

1. `patterns <подстрока>` — найдите индекс-паттерн приложения (в кластере
   1000+ паттернов; имена вида `<system>-<env>-<app>-*`, индексы недельные:
   `afds-test-<app>-2026.38`).
2. `search <pattern> <текст> --last 1h` — проверьте, есть ли свежие записи.
   0 хитов? Попробуйте: расширить окно (`--last 24h`), другую схему времени
   (`--time-field timestamp`), убрать текст.
3. Сузьте выборку фильтрами (`--filter Level.keyword=Error`) и полями
   (`--source Level,message,ExStackTrace`), чтобы читать компактно.
4. Нужны агрегации/histogram — `raw` c `_search` DSL (`aggs`, `msearch`).
   Точный total при N>10000 — `"track_total_hits": true` в теле; быстрая
   проверка «есть ли записи вообще» — `raw "/<индекс>/_count" POST '{"query":{…}}'`.
5. Для BRD/отчёта цитируйте: `Kibana: <индекс> @ <timestamp>`, факты из логов
   — `STAKEHOLDER_STATEMENT`-уровень, не подтверждённый бизнес-факт.

## Field schemas

Схемы полей различаются по командам — не предполагайте одно имя поля:

- .NET-приложения: `@timestamp`, `Level`, `Message`, `ExStackTrace`,
  `Application`, `RequestId` (+ `.keyword`-версии для term-фильтров);
- k8s-логи (fluent-bit): `timestamp`, `hostname`, `stream`, `request`,
  `source_type: kubernetes_logs`;
- точный список полей паттерна: `raw "/<индекс>/_field_caps?fields=*"` —
  имя + тип каждого поля (`text`/`keyword`/`date`); дешевле аггрегаций.

## Bundled helper scripts

This skill ships cross-platform scripts in `scripts/`. Prefer these over
hand-writing curl/HTTP code — they resolve credentials internally (the
password never enters the agent context or output) and avoid passing it as a
process argument.

| Script | Windows (PowerShell) | Linux / macOS (bash) |
|--------|----------------------|----------------------|
| Resolve credentials (internal) | `Get-KibanaCredentials.ps1` | `get-kibana-credentials.sh` |
| Save credentials (masked stdin) | `Save-KibanaCredentials.ps1` | `save-kibana-credentials.sh` |
| Kibana tool | `Invoke-Kibana.ps1` | `invoke-kibana.sh` |

- `Get-KibanaCredentials.ps1` / `get-kibana-credentials.sh` — internal
  resolver (env → harness .env). The bash variant prints three lines
  (`KIBANA_BASE_URL`, `KIBANA_USER`, `KIBANA_PASSWORD`); capture silently,
  never print the password.
- `Save-KibanaCredentials.ps1` / `save-kibana-credentials.sh` — stdin
  contract: line 1 = login, line 2 = password. Optional flag
  `-KibanaBaseUrl` / `--kibana-base-url` upserts the override URL line.
  Masked output only.

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `Missing Kibana credentials: KIBANA_USER` | Save via save-script (stdin) or add lines to the harness `.env`. Restart the session if set after it started. |
| HTTP 401 Authentication failed | Wrong login/password or expired domain account — check them (e.g. re-enter) and re-save. |
| HTTP 403 no permissions for [indices:data/read/search] | Ваша роль не имеет доступа к этим индексам. Проверьте `patterns` (доступные паттерны) и запросите роль у админов кластера. Иногда недоступность проявляется не как 403, а как пустой результат (total 0, shards 0) — если в UI логи видны, а скрипт отдаёт 0, это оно. |
| HTTP 404 Not Found | Неверное имя паттерна/ES-пути. Найдите точный заголовок через `patterns`. |
| 0 hits, но логи в UI есть | Не то поле времени (`--time-field timestamp` vs `@timestamp`), слишком узкое окно, либо текстовый фильтр слишком строгий. Если выводит `Shards: N of M failed` с security_exception — роль не пускает часть индексов паттерна (см. 403 выше): результат пустой/частичный без ошибки HTTP. |
| HTTP 429 / circuit breaker | Кластер отклонил запрос как слишком тяжёлый (`es_rejected_execution`). Сузьте выборку: короче окно `--last`, `--filter`, меньше индексов в паттерне, меньше `--size`. |
| `Total: N+` | Показаны первые `--size` из N > 10000 — сузьте запрос окном/фильтрами. |
| Кириллица в ответе битая (bash) | Убедитесь в UTF-8 локали; PowerShell-вариант обрабатывает кодировку сам. |
| `install jq for compact output` (bash) | Установите `jq` — иначе сырой JSON, обрезанный по лимиту. |
| Network error / timeout | Проверьте `KIBANA_BASE_URL` и сеть (кластер доступен из корпоративной сети). |

## Rules

- **Read-only.** Никаких PUT/DELETE/POST на запись; `raw` допускает только
  GET/POST на поисковые пути Elasticsearch.
- **Stdout is the truth.** Опирайтесь только на данные скрипта; не выдумывайте
  записи логов, уровни, времена, которых нет в выводе.
- **Traceability.** Факт из лога в BRD/отчёте цитируется как
  `Kibana: <индекс> @ <timestamp>`.
- **No secrets.** Пароль не попадает в чат, логи и артефакты.
- **Сужайте выборку.** Не выгребайте миллионы записей: окно времени + фильтры
  + `--source`; для статистики — агрегации через `raw`, а не `--size 200`.
