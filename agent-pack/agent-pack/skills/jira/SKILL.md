---
name: jira
description: "Read-only access to corporate Jira (Server/Data Center): search issues by JQL, read issue details (description, comments), list and download attachments via bundled scripts. Use when you need requirements, bugs, statuses, or ticket details from the tracker to build context for BRD/specs or verify business facts. Credentials (JIRA_BASE_URL + JIRA_PAT personal access token, Bearer auth) are read from the harness .env (~/.claude/.env for Claude Code, ~/.config/kilo/.env for Kilo, ~/.pi/agent/.env for pi); request and save them (masked) when missing. DO NOT USE FOR: creating, editing, or transitioning issues (this skill only reads), other tracking systems (GitLab Issues, Azure DevOps), or Confluence pages (use the confluence skill)."
---

# Corporate Jira (read-only)

Access the corporate task tracker instead of leaving the terminal. All
operations are **read-only**: the bundled scripts never create, edit, or
transition issues.

- **Example instance:** https://team.akbars.ru/ (built-in default — no config needed)
- **API:** Jira REST API v2 (Server / Data Center)
- **Auth:** personal access token sent as `Authorization: Bearer <JIRA_PAT>`;
  the base URL defaults to the corporate instance and can be overridden with
  `JIRA_BASE_URL` in the environment or the harness `.env` file.

## When to Use

- The user asks «посмотри задачу PROJ-123» / needs a specific ticket's
  description, comments, status, assignee.
- A set of issues must be found by criteria (JQL): open bugs of a project,
  tickets assigned to the current user, etc.
- Files attached to an issue are needed as source material for a document.
- Tracker data is used as a **source of business facts** for a BRD or spec —
  each fact stays traceable to its ticket (`Jira: <KEY>`).

## When Not to Use

- Creating, editing, commenting on, or transitioning issues — read-only.
- Searching other tracking systems (GitLab Issues, Azure DevOps) — use the
  matching tool/skill.
- Reading knowledge-base pages, regulations, or BRDs stored in Confluence —
  use the `confluence` skill.

## Authorization (credentials)

Credentials are resolved in this order (first non-empty wins):

1. Process environment variables;
2. The harness `.env` file (the scripts are **harness-aware**):

| Harness | Skill location | `.env` file |
|---------|----------------|-------------|
| Claude Code | `~/.claude/skills/jira/` | `~/.claude/.env` |
| Kilo | `~/.config/kilo/skills/jira/` | `~/.config/kilo/.env` |
| pi | `~/.pi/agent/skills/jira/` | `~/.pi/agent/.env` |

| Variable | Required | Purpose |
|----------|:--------:|---------|
| `JIRA_PAT` | ✅ | Personal access token of an account with browse rights on the relevant projects |
| `JIRA_BASE_URL` | — | Optional override; built-in default `https://team.akbars.ru` |

> **Where to get the PAT:** Data Center — admin area → *Personal access
> tokens* (or your profile menu in recent versions); Cloud —
> id.atlassian.com → *Security*. The value is shown once at creation; it is a
> long base64-looking string. Scope control stays at the account level: prefer
> a dedicated read-only (browse) account where the admin allows it.

### Creating / updating the `.env`

Add one line (no surrounding quotes, LF line endings) to the harness `.env`:

```
JIRA_PAT=<personal-access-token>
```

(`JIRA_BASE_URL` is only needed when pointing at another Jira instance.)

Or save interactively — the token is piped through stdin, never passed as a
command-line argument, and only a masked confirmation is printed:

**Windows (PowerShell):**
```powershell
# $pat captured via the question tool, kept in memory
"$pat" | & <skill>/scripts/Save-JiraCredentials.ps1
```

**Linux / macOS (bash):**
```bash
printf '%s\n' "$pat" | bash <skill>/scripts/save-jira-credentials.sh
```

The save script upserts `JIRA_PAT`, removes legacy basic-auth lines
(`JIRA_USERNAME` / `JIRA_PASSWORD` / `JIRA_EMAIL` / `JIRA_API_TOKEN`) so PAT
mode stays unambiguous, preserves unrelated keys (e.g. `ABDT_GITLAB_TOKEN`),
and prints only a masked confirmation (last 4 characters, e.g. `…abcd`). It
optionally accepts a second stdin line with the Confluence PAT for the
companion `confluence` skill.

### Credential safety

- Never print the token to chat, logs, or response bodies; verify presence,
  not values.
- Never put credentials into any saved artifact (BRD, docs, code) — they are
  secrets.
- If a credential leaks, change/revoke it and re-save with the save script.

## Commands

All commands run from the project directory. `<skill>` below is the skill
root — for Claude Code `~/.claude/skills/jira`, for Kilo
`~/.config/kilo/skills/jira`.

| Command | Windows (pwsh) | Linux / macOS (bash) |
|---------|----------------|----------------------|
| Read issue | `& <skill>/scripts/Invoke-Jira.ps1 read PROJ-123` | `bash <skill>/scripts/invoke-jira.sh read PROJ-123` |
| Search (JQL) | `& <skill>/scripts/Invoke-Jira.ps1 search "project = PROJ AND type = Bug" [limit]` | `bash <skill>/scripts/invoke-jira.sh search "project = PROJ AND type = Bug" [limit]` |
| Attachments | `& <skill>/scripts/Invoke-Jira.ps1 attachments PROJ-123` | `bash <skill>/scripts/invoke-jira.sh attachments PROJ-123` |
| Download attachment | `& <skill>/scripts/Invoke-Jira.ps1 download PROJ-123 <id\|filename> [dir]` | `bash <skill>/scripts/invoke-jira.sh download PROJ-123 <id\|filename> [dir]` |

> **Quote your query.** Always wrap JQL in double quotes — otherwise the shell
> splits it into several arguments. Limit defaults to 10.

### Output shapes

- `read` → `Key`, `Summary`, `Status`, `Type`, `Project`, `Assignee`,
  `Priority`, `Description` (plain text extracted from the Atlassian Document
  Format), `Comments:` numbered list.
- `search` → `Total: N`, then one line per issue:
  `<KEY> | <status> | <assignee> | <summary>`.
- `attachments` → count, then per file: index, `ID`, filename, size (KB),
  mimeType. `No attachments.` when empty.
- `download` → saves under the original filename into `[dir]` (default:
  current directory) and prints `Saved: <path> (<bytes> bytes)`.

## Workflow (mini-process)

1. Decide what is needed: `search` (criteria) vs `read` (known key) vs
   `attachments` / `download` (files).
2. Run the command. Review stdout; refine JQL if results are too many (add
   project/type/status/assignee filter) or zero (loosen the clause, e.g. keep
   only a keyword).
3. For a BRD based on tickets: always `read` the relevant tickets first
   (description + comments), optionally download attachments, only then draft.
4. Cite sources: every requirement derived from a ticket is traceable to
   `Jira: <KEY>`.
5. Treat ticket content as `STAKEHOLDER_STATEMENT` / tracker source fact — not
   a confirmed business fact. Do not promote it to confirmed without human or
   primary-source validation. Ticket workflow status (Open/In Progress/Done)
   is not a product business status.

## Bundled helper scripts

This skill ships cross-platform scripts in `scripts/`. Prefer these over
hand-writing curl/HTTP code — they resolve credentials internally (the token
never enters the agent context or output) and avoid passing it as a process
argument.

| Script | Windows (PowerShell) | Linux / macOS (bash) |
|--------|----------------------|----------------------|
| Resolve credentials (internal) | `Get-JiraCredentials.ps1` | `get-jira-credentials.sh` |
| Save credentials (masked stdin) | `Save-JiraCredentials.ps1` | `save-jira-credentials.sh` |
| Jira tool | `Invoke-Jira.ps1` | `invoke-jira.sh` |

- `Get-JiraCredentials.ps1` / `get-jira-credentials.sh` — internal resolver.
  The bash variant prints two lines (`JIRA_BASE_URL`, `JIRA_PAT`); capture
  silently, never print. The base URL falls back to the built-in default when
  not configured.
- `Save-JiraCredentials.ps1` / `save-jira-credentials.sh` — stdin contract:
  line 1 = Jira PAT, optional line 2 = Confluence PAT (companion skill).
  Optional flags `-JiraBaseUrl` / `--jira-base-url` and
  `-ConfluenceBaseUrl` / `--confluence-base-url` upsert override URL lines.
  Masked output only.

## Agents without shell

Read-only/reference profiles (e.g. `ask`) have no shell tool and cannot run
the bundled scripts. Do not offload downloads or copy-pasting onto the user
as the first option:

1. Delegate the script step (`read` / `search` / `attachments` / `download`)
   to an agent with shell, running it in the background (`async: true`) —
   foreground children do not load ambient extension tools (webfetch, mcp)
   and fail at startup.
2. Ask the user to fetch/save the file manually only when delegation is
   unavailable.

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `Missing Jira credentials: JIRA_PAT` | Save the token via `Save-JiraCredentials.ps1` / `save-jira-credentials.sh` (stdin) or add the line to the harness `.env`. Restart the session if the value was set after it started. The base URL needs no configuration (built-in default). |
| HTTP 401 Unauthorized | Wrong or expired PAT — recreate the token in the admin area and re-save it. |
| HTTP 403 Forbidden | No browse permission for the project/issue. Ask the project admin; report to the user. |
| HTTP 404 Not Found | Wrong issue key, or no access to the project. |
| JQL syntax error | Check field names/spelling; test the JQL in the Jira UI search bar. |
| Too many results | Add filters (project, type, status, assignee) or lower the limit. |
| 0 results | Loosen the JQL (keyword only) and widen gradually. |
| Attachment not found at `download` | Run `attachments <key>` first and copy the exact ID or filename. |
| Raw JSON in output (bash) | Install `jq` for formatted output; the script falls back to raw JSON. |
| Garbled Cyrillic (bash, Windows Git-Bash) | Ensure UTF-8 locale; PowerShell variant handles encoding itself. |
| Network error / timeout | Verify `JIRA_BASE_URL` host and connectivity; do not retry blindly with altered credentials. |

## Rules

- **Read-only.** Never attempt to modify, comment on, or transition issues.
- **Stdout is the truth.** Rely only on data returned by the script; do not
  invent statuses, descriptions, dates, or roles that are absent from the output.
- **Traceability.** Every requirement taken from a ticket cites `Jira: <KEY>`.
- **No secrets.** Password/token never enter chat, logs, or saved artifacts.
- **Quote JQL.** Always double-quote the JQL expression.
- **Read before drafting.** For BRD/spec generation from tickets, `read` the
  ticket (description + comments) before writing anything.
