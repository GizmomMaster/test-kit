# Claude Code: установка и обновление agent-pack

Как поставить и обновить пак в **Claude Code**.
Для Kilo Code — [KILO-PLUGIN.md](KILO-PLUGIN.md); для pi — [PI.md](PI.md).
Общий обзор пака, токены и откат — [README.md](README.md).

Пак ставится как **нативный плагин** (`claude plugin`): агенты, команды, навыки
и MCP-серверы подключаются автоматически, вручную настраивать ничего не нужно.

**Требования:** Claude Code 2.1.275+ (для одношаговой установки), `git` — только
для способа доработки.

**TLS (корпоративные MCP-серверы):** для серверов на цепочке Минцифры (`abdt-mcp`)
на машине должны стоять корневые сертификаты Минцифры (инструкция для вашей среды:
https://www.gosuslugi.ru/landing/crt). Node-рантайм Claude Code хранилище Windows
не читает, поэтому дополнительно нужен user-level env `NODE_USE_SYSTEM_CA=1`
(node ≥ 22.15) либо `NODE_EXTRA_CA_CERTS=<файл PEM Russian Trusted Root CA>`.
Без этого сервер недоступен (`SELF_SIGNED_CERT_IN_CHAIN`). Подробности —
в `~/.claude/CLAUDE.md` после установки.

---

## Установка

> **Важно: один источник.** Подключите пак либо из git, либо из локального клона —
> не оба сразу (второй источник с тем же именем не добавится, но кэшированная
> копия может разойтись с локальной). Перед сменой способа удалите старый:
>
> ```bash
> claude plugin uninstall agent-pack@agent-pack && claude plugin marketplace remove agent-pack
> ```

### Способ 1 — из git-репозитория (готовый пак)

```bash
claude plugin marketplace add https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git
claude plugin install agent-pack@agent-pack
```

Одной командой (Claude Code 2.1.275+):

```
/plugin install agent-pack --marketplace https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git
```

### Способ 2 — из локального клона (доработка пака)

```bash
git clone https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git C:\tools\agent-pack
claude plugin marketplace add C:\tools\agent-pack
claude plugin install agent-pack@agent-pack
```

Правки в клоне **видны не сразу**: плагин копируется в кэш при установке — после
правок выполните обновление (ниже). Если вы дорабатываете пак или пользуетесь
другими harness (Kilo Code / pi) — устанавливайте только из локального клона:
установщики других harness работают от локальной копии.

---

## Что подключает плагин

| Компонент | Где посмотреть |
|---|---|
| Агенты | `/agents` |
| Команды | `/agent-pack:<имя>` (или короткое имя, если нет конфликта со встроенным) |
| Навыки | общий набор с pi и Kilo Code, без дублей |
| MCP `microsoft-learn` и `abdt-mcp` (wiki) | `/mcp` |

Проверка установки: `/agents`, `/mcp` (оба сервера), команда `/agent-pack:build`.
Старт сессии сразу в персоне агента: `claude --agent <имя>`.

---

## Обновление

```bash
claude plugin marketplace update agent-pack
claude plugin update agent-pack@agent-pack
```

Новая сессия Claude Code подхватит изменения (запущенные — после перезапуска).

Автообновление: `scripts/setup.ps1 -InstallAutoUpdate` (Windows) создаёт задачу,
раз в день выполняющую `git pull` клона и обновление плагина. На Linux — cron:

```cron
17 9 * * * claude plugin marketplace update agent-pack && claude plugin update agent-pack@agent-pack
```

---

## Глобальный CLAUDE.md

Плагин не умеет обновлять `~/.claude/CLAUDE.md` — это делает установщик пака
(`scripts/setup.ps1` / `setup-linux.sh`) при каждом запуске:

- ваш файл без маркера пака сохраняется в backup (`CLAUDE.md.backup-<дата>`)
  и заменяется;
- **локальные правки `~/.claude/CLAUDE.md` теряются при обновлении** — вносите
  их в шаблон в репо пака (`templates/settings/claude-md.md`).

Настройки `~/.claude/settings.json` (алиасы моделей, permissions) — ручной шаг
по шаблону `templates/settings/claude-settings.json` (см. README).

---

## Если ставили старым способом (junction-ссылки)

Старая доставка (junctions `~/.claude/agents|skills|commands` → пак) заменена
плагином. Установщик снимает старые ссылки сам при прогоне. Вручную:

```powershell
Remove-Item -Force "$HOME\.claude\agents", "$HOME\.claude\skills", "$HOME\.claude\commands"
```

затем — установка (способ 1 или 2).

---

## Удаление

```bash
claude plugin uninstall agent-pack@agent-pack
claude plugin marketplace remove agent-pack
```

и `scripts/setup.ps1 -Uninstall` — для якорей и глобального CLAUDE.md.
