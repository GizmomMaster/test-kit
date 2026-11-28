---
name: vault
description: "Read-only access to the corporate HashiCorp Vault (KV v2 secrets) at https://vault.akbars.tech: browse the key tree, read configuration variables (ENV_*-style) of any service for a given IS/tenant/environment, health/token checks, raw API GET/LIST. Use when you need a service's current config/secrets (connection strings, API keys, feature flags) without asking a human, or to find out which tenants/environments/services an information system (AFDS etc.) has (e.g. «какой connection string у documentservice в afds-dev», «какие окружения есть у AFDS»). Credentials (VAULT_TOKEN, optional VAULT_ADDR) are read from the harness .env (~/.claude/.env for Claude Code, ~/.config/kilo/.env for Kilo, ~/.pi/agent/.env for pi); request and save them (masked) when missing. DO NOT USE FOR: creating/updating/deleting secrets, token creation/renewal/rotation, policy changes (writes go through Vault admins), other Vault instances."
---

# Корпоративный Vault (read-only)

Чтение секретов корпоративного HashiCorp Vault из терминала без входа в UI.
Все операции **только чтение** (GET/LIST): скрипты физически не умеют писать —
методы POST/PUT/PATCH/DELETE отклоняются на уровне скрипта.

- **Instance:** https://vault.akbars.tech/ (built-in default; override `VAULT_ADDR`)
- **Platform:** HashiCorp Vault **1.3.0**, кластер `vault-cluster-4e59fe12`,
  storage Consul, active+standby за балансировщиком (`standby: true` в `status` — норма)
- **Auth:** token в header `X-Vault-Token` (`VAULT_TOKEN`); политика токена
  определяет, какие поддеревья читаются/листятся (часть политик приходит
  через identity-группы, в `lookup-self` виден только базовый набор)
- **Main mount:** `secret/` — KV **v2** (читается `/secret/data/<path>`,
  листинг — `/secret/metadata/<path>`)

## Дерево ключей (проверено 2026-07)

Основной шаблон пути к конфигурации сервиса (ASP.NET-env-переменные вида
`ENV_<Section>__<Key>`, `__` — вложенность секций appsettings):

```
hubs/general/informationsystems/<ИС>/tenants/<ТЕНАНТ>/environments/<ОКРУЖЕНИЕ>/<ПЛАТФОРМА>/<СЕРВИС>
```

Пример: `hubs/general/informationsystems/afds/tenants/test/environments/afds-dev/kubernetes/documentservice`
— ИС AFDS, tenant `test`, окружение `afds-dev`, платформа `kubernetes`,
сервис `documentservice`.

- `<ТЕНАНТ>`: `test/`, `preprod/`, `prod/` (+dmz-варианты в зависимости от ИС,
  напр. у loyaltyrapid: `preprod-dmz/`, `prod-dmz/`); под тенантом — `_common` и `environments/`.
- Названия `<ОКРУЖЕНИЕ>` индивидуальны для каждого ИС (у AFDS в test: `afds-dev/`,
  `afds-dev2/`) — узнавать через `list`.
- Позиции с trailing `/` — папки, без — сами секреты (leaves).

Другие ветки верхнего уровня (`secret/metadata/`):

| Ветка | Что лежит |
|-------|-----------|
| `informationsystems/<ИС>/` | системные секреты (многие ИС — leaf-ключи, часть — папки) |
| `teamcity/<проект>` | leaves, ~200 проектов TeamCity |
| `users/<ФамилияИО>/` | личные секреты сотрудников |
| `openshift/<cluster>/` | `dev/`, `live-dmz/`, `live-int/`, `stage-dmz/`, `stage-int/` |
| `pipelines/` | `_common`, `informationsystems/<ИС>` |
| `virtualmachines/informationsystems/<ИС>` | VM-секреты |
| `serviceteam/`, `infrastructure/`, `clan/{admin,qa,security}` | инфраструктурные |
| `terraform/`, `application/dev/`, `abb-dit/` | прочее |

Остальные маунты (доступны через `raw`): `pki_abcloud_ru/`, `pki_test_abcloud_ru/`
(PKI CA), `gitlab/` (transit), `identity/`, `cubbyhole/`.

## When to Use

- «Найди connection string / API-key / фоллбек-конфиг сервиса X в окружении Y».
- Перед правкой кода приложения: какое окружение/настройки сейчас активны —
  сверить реальные значения, а не гадать по appsettings.json.
- Узнать состав: какие tenants/environments/services у ИС, список сервисов
  деплоя (`list .../kubernetes/`).
- Секреты как **источник бизнес-фактов** для BRD/отчёта — цитата
  `Vault: secret/data/<path> @ v<N>`.
- Диагностика: токен жив? (`token`), сервер доступен? (`status`).

## When Not to Use

- Создание/обновление/удаление секретов, ротация токенов, изменение политик —
  это работа администраторов Vault (read-only).
- PKI-выпуск сертификатов, transit-шифрование — только чтение (`raw` GET).
- Другие Vault-инстансы (за пределами корпоративного — свой инструмент).

## Authorization (credentials)

Credentials are resolved in this order (first non-empty wins):

1. Process environment variables;
2. The harness `.env` file (the scripts are **harness-aware**):

| Harness | Skill location | `.env` file |
|---------|----------------|-------------|
| Claude Code | `~/.claude/skills/vault/` | `~/.claude/.env` |
| Kilo | `~/.config/kilo/skills/vault/` | `~/.config/kilo/.env` |
| pi | `~/.pi/agent/skills/vault/` | `~/.pi/agent/.env` |

| Variable | Required | Purpose |
|----------|:--------:|---------|
| `VAULT_TOKEN` | ✅ | Vault-токен (временный/служебный). Токены истекают — при истечении запросить новый у админа Vault и пересохранить |
| `VAULT_ADDR` | — | Optional override; built-in default `https://vault.akbars.tech` |
| `VAULT_KV_MOUNT` | — | Имя KV-v2-маунта, default `secret` |

> **Права:** политика токена задаёт видимые поддеревья. Чужие ветки и
> admin-эндпоинты (`sys/policies/*`, `auth/token/roles`, `sys/capabilities-self`)
> отвечают HTTP 403 `permission denied` — это ожидаемо, обходить не надо;
> нужен другой доступ — запросите политику у администраторов Vault.

### Creating / updating the `.env`

Add two lines (no surrounding quotes, LF line endings) to the harness `.env`:

```
VAULT_TOKEN=<token>
# VAULT_ADDR=https://vault.akbars.tech   # только при другом адресе
```

Or save interactively — the token is piped through stdin, never passed as a
command-line argument, and only a masked confirmation is printed:

**Windows (PowerShell):**
```powershell
# $token captured via the question tool, kept in memory
"$token" | & <skill>/scripts/Save-VaultCredentials.ps1
# второй ряд stdin — опциональный адрес: "$token`n$addr"
```

**Linux / macOS (bash):**
```bash
printf '%s\n' "$token" | bash <skill>/scripts/save-vault-credentials.sh
# или с адресом: printf '%s\n%s\n' "$token" "$addr" | ... [--vault-addr https://...]
```

The save script upserts `VAULT_TOKEN` (+ `VAULT_ADDR`), removes previous Vault
lines, preserves unrelated keys (e.g. `ABDT_GITLAB_TOKEN`, `JIRA_PAT`),
and prints only a masked confirmation (last 4 characters).

### Credential safety

- Never print the token to chat, logs, or response bodies; verify presence,
  not values.
- Never put the token into any saved artifact (BRD, docs, code) — it is a
  secret. Values из `read` тоже секреты: в артефакты попадают ссылки
  `Vault: secret/data/<path>`, не сами значения (кроме явно разрешённого
  пользователем, напр. для локального запуска).
- If a credential leaks, revoke it at the Vault admin and re-save.

## Commands

All commands run from the project directory. `<skill>` below is the skill
root — for Claude Code `~/.claude/skills/vault`, for Kilo
`~/.config/kilo/skills/vault`, for pi `~/.pi/agent/skills/vault`.

| Command | Windows (pwsh) | Linux / macOS (bash) |
|---------|----------------|----------------------|
| Server status | `& <skill>/scripts/Invoke-Vault.ps1 status` | `bash <skill>/scripts/invoke-vault.sh status` |
| Token info (TTL, policies) | `& <skill>/scripts/Invoke-Vault.ps1 token` | `bash <skill>/scripts/invoke-vault.sh token` |
| Mounts | `& <skill>/scripts/Invoke-Vault.ps1 mounts` | `bash <skill>/scripts/invoke-vault.sh mounts` |
| List keys | `& <skill>/scripts/Invoke-Vault.ps1 list [path] [-Depth N] [-Limit N]` | `bash <skill>/scripts/invoke-vault.sh list [path] [--depth N] [--limit N]` |
| Read secret | `& <skill>/scripts/Invoke-Vault.ps1 read <key-path> [-Version N] [-Fields "f1,f2"] [-Lengths] [-Full]` | `bash <skill>/scripts/invoke-vault.sh read <key-path> [--version N] [--fields f1,f2] [--lengths] [--full]` |
| Raw API GET/LIST | `& <skill>/scripts/Invoke-Vault.ps1 raw <api-path> [LIST]` | `bash <skill>/scripts/invoke-vault.sh raw <api-path> [LIST]` |

Paths are relative to the KV mount root (default `secret`), no leading slash:
`list hubs/general/informationsystems/afds/tenants/test/environments/afds-dev/kubernetes/`.

### Subcommands

- **`status`** — `sys/health`: `Initialized`, `Sealed`, `Standby`, `Version`,
  `Cluster`. Sealed=true — сервер запечатан (норма обращения: админ).
- **`token`** — `auth/token/lookup-self`: `Id` (усечён до 8+…), `Policies`,
  `TTL left` (человекочитаемо + секунды), `Renewable`, `Orphan`, `Meta`.
  Маленькое TTL → скоро истечёт, предупредить пользователя.
- **`mounts`** — таблица `TYPE PATH DESCRIPTION` всех видимых маунтов.
- **`list [path] [--depth N] [--limit N]`** — LIST metadata/path. Без path —
  корень маунта. Папки отмечаются trailing `/`; `--depth N` (default 0 =
  один уровень) рекурсирует по папкам; `--limit N` (default 400) — потолок
  общего числа позиций, превышение помечается `(limit reached)`.
- **`read <key-path> [--version N] [--fields f1,f2] [--lengths] [--full]`** —
  GET data/key-path. Шапка: `Version`, `Created`, `Updated`, warnings.
  По умолчанию каждый field строкой `KEY<TAB>value` (значение >2000 символов
  обрезается с `…`; `--full` снимает обрезку). `--lengths` — только имена
  fields + тип + длина (без значений — безопасно для разведки).
  `--version N` — старая версия секрета. Leaf-paths берите из `list` (без
  trailing `/`).
- **`raw <api-path> [LIST]`** — сырой JSON GET `/v1/<api-path>`
  (или LIST при 2-м аргументе `LIST`), обрезан до 20000 символов. Для всего
  нестандартного: `raw auth/token/lookup-self`, `raw sys/mounts`,
  `raw pki_abcloud_ru/root/certificates`. Методы записи недоступны
  принципиально — это защита, а не ограничение интерфейса.

### Output shapes

- `status` → строчки `Name:`-стиля: `Initialized: true`, `Sealed: false`, …
- `token` → `Id: s.Ah3s…`, `Policies: default,…`, `TTL left: 31d 3h (2764226 s)`, …
- `mounts` → три колонки; `list` → одна позиция на строку (папки c `/`).
- `read` → шапка метаданных + `KEY<TAB>value` на поле (values mode) или
  `KEY<TAB><type>\tlen=N` (lengths mode).

## Workflow (мини-процесс): найти конфиг сервиса

1. `list hubs/general/informationsystems/<ис>/tenants/` — выбрать tenant
   (test/preprod/prod; имя ИС — латиницей, как в TeamCity/UI).
2. `list .../tenants/<t>/environments/` — окружения этого ИС (имена
   индивидуальные: `afds-dev`, `cds-test`, …).
3. `list .../environments/<e>/` — платформы (обычно `kubernetes/`, иногда
   `pipelines/`, `virtualmachines/`).
4. `list .../kubernetes/` — сервисы (имена = deployment-имена:
   `documentservice`, `requests-service`, …; `_common` — общий конфиг,
   `credentials` — общие креды деплоя).
5. `read .../kubernetes/<svc>` — сам конфиг. Если секрет огромный — сначала
   `--lengths`, затем точечно `--fields ENV_App__DbConnectionString`.
6. Не нашлось в `hubs/...`? Фоллбеки: leaf `informationsystems/<ис>`
   (системный уровень), `teamcity/<проект>`, `users/<логин>/`.

Для BRD/отчёта цитируйте: `Vault: secret/data/<path> @ v<N>` (N — из
шапки `read`); значение в документ не копируется, если пользователь явно
не разрешил.

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `Missing Vault credentials: VAULT_TOKEN` | Сохранить через save-скрипт (stdin) или добавить строку в harness `.env`. Сессия увидит новое значение после рестарта. |
| HTTP 403 permission denied | Политика токена не покрывает этот путь (или это admin-эндпоинт — см. выше). Другой путь/поддерево — проверить через `list`; доступ — запросить у админов Vault. |
| HTTP 404 Not Found | Несуществующий путь: путаница папка/leaf (trailing `/`), опечатка в tenant/окружении, неверное имя маунта. Сверить через `list`. |
| HTTP 400 `invalid token` / пустой TTL в `token` | Токен истёк — получить новый и пересохранить (save-скрипт). |
| HTTP 429 от `status` / `sys/health` | Это НЕ rate limit: по семантике Vault health 429 = standby-нода. Скрипт печатает пометку и полный отчёт — читать как есть; данные (`read`/`list`) на standby могут не отвечать. |
| HTTP 429 на `read`/`list`/`raw` | Реальный rate limit (load-balancer). Скрипт ретраит раз через 5 с; если повторилось — подождать и повторить. |
| `Sealed: true` в `status` | Сервер запечатан для всех — обращение к админам Vault. |
| Ответ пришёл, но позиций 0 | Папка пуста либо leaf (для leaf читать `read`, не `list`). |
| Кириллица в ответе битая (bash) | Убедитесь в UTF-8 локали; PowerShell-вариант обрабатывает кодировку сам. |
| `install jq or node for compact output` (bash) | Установите `jq` или `node` — иначе сырой JSON, обрезанный по лимиту. |
| Network error / timeout | Проверьте `VAULT_ADDR` и сеть (Vault доступен из корпоративной сети). |

## Rules

- **Read-only.** Только GET/LIST — скрипты отклоняют любые методы записи.
- **Stdout is the truth.** Опирайтесь только на вывод скрипта; не выдумывайте
  поля, значения, версии, которых там нет.
- **Traceability.** Факт из Vault в BRD/отчёте цитируется как
  `Vault: secret/data/<path> @ v<N>`.
- **No secrets.** Токен не попадает в чат/логи/артефакты; значения секретов —
  только когда прямо нужны (и только тем, кому нужны).
- **Не выгребать дерево целиком.** Сначала точечный `list` по шаблону выше,
  `--depth`/`--limit` под контролем; массовое чтение секретов — антипаттерн.
