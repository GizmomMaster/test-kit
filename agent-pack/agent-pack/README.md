# agent-pack

Централизованная дистрибуция агентов, навыков и команд для Kilo Code, Claude Code и pi.

Один нейтральный источник — `canon/`: из него генерируются артефакты под каждый
harness (`dist/kilo/`, `dist/claude/`, `dist/pi/`). Навыки — `skills/` (общие для
всех harness), ленивые справочники агентов — `refs/`. Правки — только в `canon/`,
каталог `dist/` генерируется скриптом. Карта репозитория и устройство пака —
[CLAUDE.md](CLAUDE.md).

Пак поддерживает конвейер ведения задачи (AI SDLC): аналитика → планирование →
разработка → приёмка. Все git-передачи (коммит, push, MR) выполняет человек;
агенты только создают и правят файлы. Подробнее — https://kb.akbars.ru/x/u1oZGw

---

## Установка

Выберите свой harness:

- **pi** — [PI.md](PI.md): `pi install <локальный клон | git-url>` — пак
  самодостаточен, без установочных скриптов.
- **Claude Code** — [CLAUDE-PLUGIN.md](CLAUDE-PLUGIN.md):
  ```bash
  claude plugin marketplace add https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git
  claude plugin install agent-pack@agent-pack
  ```
- **Kilo Code** — [KILO-PLUGIN.md](KILO-PLUGIN.md): одна строка `"plugin"` в
  `kilo.jsonc` (локальный клон `file://...` или git `git:...`).

Во всех трёх действует один принцип: **один источник установки** — локальный клон
или git, не оба сразу (двойная установка ломает запуск и дублирует агентов).
Для доработки самого пака и поддержки нескольких harness ставьте только из
локального клона.

> **Условие для корпоративной базы знаний (`abdt-mcp`):** на машине должны быть
> установлены корневые сертификаты Минцифры — по инструкции для соответствующей
> среды: https://www.gosuslugi.ru/landing/crt. Без них MCP-сервер базы знаний
> не подключится (ошибка TLS).

### Установка скриптом (якоря и контекст-файлы)

Скрипты входят в состав пака — отдельной загрузки нет: клон, затем запуск из клона.
Скрипты настраивают якоря `~/.agent-pack/*` и глобальные контекст-файлы
(`~/.pi/agent/AGENTS.md`, `~/.claude/CLAUDE.md`), а также чистят stale-копии скиллов:
линки-поверхности (`~/.agent-pack/skills`, `~/.config/kilo/skills`) следуют за репо
сами, а копию скиллов в кэше Claude-плагина (`~/.claude/plugins/cache/agent-pack/*/skills`)
установщик при каждом запуске подрезает до текущего набора пака — скиллы, удалённые
из репозитория, не остаются обнаруживаемыми на машине.

**Windows** (дефолтный путь `C:\tools\agent-pack`; NTFS-junctions, прав администратора
не нужно; недостающие `pwsh 7+` и `jq` установщик ставит сам через winget,
`-SkipDeps` — отключить; если запущено под Windows PowerShell 5.1 — после установки
pwsh перезапустите под `pwsh`):

```powershell
git clone https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git C:\tools\agent-pack
pwsh -NoProfile -File C:\tools\agent-pack\scripts\setup.ps1
```

Клон в нестандартное место: `-PackPath D:\Repos\abdt.llm.agentpack`.

**Linux / macOS** (требования: git, bash, curl, jq — недостающее установщик
предложит поставить; pwsh опционален, симлинки; дефолтный путь `~/.local/share/agent-pack`):

```bash
git clone https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git ~/.local/share/agent-pack
~/.local/share/agent-pack/scripts/setup-linux.sh
```

Дальше для каждого harness:

- **Claude Code** — плагин (см. [CLAUDE-PLUGIN.md](CLAUDE-PLUGIN.md)):
  ```bash
  claude plugin marketplace add C:\tools\agent-pack
  claude plugin install agent-pack@agent-pack
  ```
- **Kilo Code** — [KILO-PLUGIN.md](KILO-PLUGIN.md): строка `"plugin"` в
  `kilo.jsonc` (примеры — там же).
- **pi** — установщик не нужен: пак ставится как pi-пакет, `pi install <путь>`
  (см. [PI.md](PI.md)).

**Проверка:** Kilo — `kilo agent list` (19 агентов), команды `/build` и `/task-start`;
Claude Code — `/agents`, `/agent-pack:build`, `/mcp`; pi — старт сессии и `/agent`.
Проверяется только установленный harness.

Нестандартное место клона: Windows — `-PackPath`, Linux — `--pack-path`.
Если на месте связи был реальный каталог с файлами — он уходит в бэкап
`<имя>.backup-<дата>` рядом; сверьте отчёт скрипта и перенесите уникальные файлы
в канон пака.

---

## Токены (первый запуск)

Пак работает с корпоративными системами через персональные токены, которые
хранятся в gitignored `.env` на машине (пак их не создаёт и не хранит; в
коммитах и MR токены не фигурируют). Файл кладётся рядом с конфигом harness:

| Harness | Файл `.env` |
|---|---|
| Claude Code | `~/.claude/.env` (Windows: `C:\Users\<имя>\.claude\.env`) |
| Kilo | `~/.config/kilo/.env` (Windows: `C:\Users\<имя>\.config\kilo\.env`) |
| pi | `~/.pi/agent/.env` |

Содержимое у всех трёх одинаковое (лишние строки можно опустить):

```
# <путь к .env>
ABDT_GITLAB_TOKEN=<токен gitlab>          # скилл abdt-gitlab
JIRA_PAT=<токен jira>                     # скилл jira (опционально)
CONFLUENCE_PAT=<токен confluence>         # скилл confluence (опционально; без него реюзается JIRA_PAT)
TESTRAIL_USER=<email testrail>            # скилл testrail-api (опционально)
TESTRAIL_API_KEY=<ключ testrail>          # скилл testrail-api (опционально)
KIBANA_USER=<логин kibana>                # скилл kibana (опционально)
KIBANA_PASSWORD=<пароль kibana>           # скилл kibana (опционально)
VAULT_TOKEN=<токен vault>                 # скилл vault (опционально)
```

Как получить:

- **GitLab**: gitlab.akbars.tech → User Settings → Access Tokens → создать
  со scope `read_api`, `read_repository` (не больше — токен read-only, push не даёт).
- **Jira / Confluence**: персональные PAT соответствующих систем.
- **Kibana**: доменный логин/пароль учётки с правом чтения логов; по умолчанию
  читается тестовый стенд (переопределяется `KIBANA_BASE_URL`).
- **Vault**: одноразовый read-only токен от root (`https://vault.akbars.tech`).

Токены истекают — обновляйте значение в файле. Без токенов не работают клон/поиск
по корпоративному GitLab и чтение тикетов/страниц базы знаний.

---

## AI SDLC-конвейер

Пак поддерживает конвейер ведения задачи: аналитика → планирование → разработка →
приёмка. Все git-передачи (коммит, push, MR) выполняет человек; агенты создают
и правят только файлы. Подробнее — https://kb.akbars.ru/x/u1oZGw

## Обновление

```powershell
# Windows — клоно-установки (Kilo/Claude Code)
pwsh -NoProfile -File scripts/setup.ps1 -Update     # git pull --ff-only
```

```bash
# Linux / macOS
./scripts/setup-linux.sh --update
```

- pi — `pi update --extensions` (см. [PI.md](PI.md)).
- Claude Code — `claude plugin marketplace update agent-pack && claude plugin update agent-pack@agent-pack`
  (см. [CLAUDE-PLUGIN.md](CLAUDE-PLUGIN.md)).
- Kilo Code — способ 1: `git pull` клона; способ 2: смена `@tag` в спеке
  (см. [KILO-PLUGIN.md](KILO-PLUGIN.md)).

Опциональное автообновление (ежедневный `git pull --ff-only` + обновление плагина):

- Windows — `setup.ps1 -InstallAutoUpdate` (scheduled task).
- Linux — cron:
  ```cron
  17 9 * * * git -C "$HOME/.local/share/agent-pack" pull --ff-only
  ```
  Claude Code — дополнительно `claude plugin marketplace update agent-pack && claude plugin update agent-pack@agent-pack`
  (или включите это в ту же cron-строку; см. [CLAUDE-PLUGIN.md](CLAUDE-PLUGIN.md)).

## Откат (пин на версию)

```powershell
# Windows
pwsh -NoProfile -File scripts/setup.ps1 -Pin v2026.08.28   # fetch --tags + checkout
```

```bash
# Linux / macOS
./scripts/setup-linux.sh --pin v2026.08.28
```

Новые сессии Kilo/Claude Code увидят старую версию (запущенные процессы — после
перезапуска). Снять пин: Windows — `git -C C:\tools\agent-pack checkout master`,
Linux — `git -C ~/.local/share/agent-pack checkout master`.

## Удаление

```powershell
# Windows
pwsh -NoProfile -File scripts/setup.ps1 -Uninstall
```

```bash
# Linux / macOS
./scripts/setup-linux.sh --uninstall
```

Kilo Code — убрать строку `"plugin"` из `kilo.jsonc`; pi — `pi remove <источник>`
(см. [PI.md](PI.md)).

---

## Настройки Kilo/Claude (шаблоны-референсы, без секретов)

Пак распространяет настройки harness'ов как **без-секретные шаблоны** в
`templates/settings/` — без авто-установки (референс). Настройки pi —
отдельная страница [PI.md](PI.md) и `templates/settings/pi-settings.md`:

| Файл | Куда копировать (Windows) | Куда копировать (Linux/macOS) | Примечание |
|---|---|---|---|
| `templates/settings/kilo.jsonc` | `C:\Users\<имя>\.config\kilo\kilo.jsonc` | `~/.config/kilo/kilo.jsonc` | провайдеры, permission, agent, lsp; секции пака (plugin/mcp/external_directory) инжектит Kilo-плагин |
| `templates/settings/claude-settings.json` | `C:\Users\<имя>\.claude\settings.json` | `~/.claude/settings.json` | env-алиасы, permissions, plugins, theme |
| `templates/settings/claude-md.md` | `C:\Users\<имя>\.claude\CLAUDE.md` | `~/.claude/CLAUDE.md` | синхронизируется установщиком автоматически; править в репо пака, не на машине |
| `templates/settings/pi-settings.md` | — | — | не копируется: референс-памятка по файлам `~/.pi/agent/*` |

При переносе своих live-конфигов сначала вынесите токены в `.env`, затем сведите
без-секретную часть с шаблоном (merge, не затирая локальных правок). Бэкап перед
заменой: `Copy-Item ...settings.json ...settings.json.bak` (Windows) или
`cp ~/.claude/settings.json ~/.claude/settings.json.bak` (Linux/macOS).

---

## Внешние зависимости (не входят в пак, настраиваются на машине)

### MCP-сервер `microsoft-learn`

Ставится автоматически всеми тремя harness (Kilo — плагином, Claude Code —
плагином, pi — паком), вручную ничего делать не нужно. Детали — в доке вашего
harness.

### Модельные алиасы Claude (файл `~/.claude/settings.json`)

Канонические имена моделей маппятся на алиасы Claude; без этих env агенты с
`model:` в каноне не получат нужную модель:

| env | Значение | Кто использует |
|---|---|---|
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | `<эндпоинт qwen400b>` | explore |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | `<эндпоинт qwen27bx4>` | резерв |
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | `<эндпоинт ds4-flash>` | резерв |
| `ANTHROPIC_DEFAULT_FABLE_MODEL` | `<эндпоинт glm52>` | reviewer |

### Провайдер Kilo

Провайдер `abdt-all` с моделями `qwen400b`, `glm52`, `qwen27bx4`, `ds4-flash`
(машинная специфика — endpoint/ключи; в пак не входит; секция в `kilo.jsonc`).

### Скиллы Claude: сторонние источники

Пак — единственный источник скиллов (поставляет плагин agent-pack, каталог
`skills/`). Плагин `dotnet@dotnet-agent-skills` отключить (`/plugin` в Claude
Code), иначе дубли.
