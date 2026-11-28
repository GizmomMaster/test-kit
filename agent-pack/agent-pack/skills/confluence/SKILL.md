---
name: confluence
description: "Read-only access to corporate Confluence (Server/Data Center): search pages by CQL, read page content (clean text or raw HTML), list and download page attachments via bundled scripts. Use when you need architectural decisions, BRDs, regulations, API descriptions, or other knowledge-base documents from the company wiki to build context for BRD/specs or verify business facts. Auth is a personal access token (Bearer): CONFLUENCE_PAT with fallback to the shared JIRA_PAT; the base URL defaults to the built-in corporate instance and can be overridden with CONFLUENCE_BASE_URL. Credentials are resolved from the harness .env (~/.claude/.env for Claude Code, ~/.config/kilo/.env for Kilo, ~/.pi/agent/.env for pi). DO NOT USE FOR: creating or editing Confluence pages (this skill only reads), Jira tickets (use the jira skill), other knowledge systems."
---

# Corporate Confluence (read-only)

Access the corporate knowledge base without leaving the terminal. All
operations are **read-only**: the bundled scripts never create, edit, or
delete pages.

- **Example instance:** https://kb.akbars.ru/ (built-in default — no config needed)
- **API:** Confluence REST API v1 (Server / Data Center)
- **Auth:** personal access token sent as `Authorization: Bearer <token>` —
  `CONFLUENCE_PAT`, falling back to the shared `JIRA_PAT` when one token is
  issued for both products. The base URL is built in (`https://kb.akbars.ru`)
  and can be overridden with `CONFLUENCE_BASE_URL`.

## When to Use

- The user asks «найди страницу про …» / needs an architectural decision,
  BRD, regulation, or API description stored in the knowledge base.
- Pages must be found by keywords or space (CQL).
- Files attached to a page (PDF, XLSX, …) are needed as source material.
- Page data is used as **context** for a BRD/spec — each derived fact stays
  traceable to its page (`Confluence: <page-id> <title>`).

## When Not to Use

- Creating, editing, moving, or deleting pages — read-only.
- Reading Jira tickets, issues, statuses — use the `jira` skill.
- Searching other systems (GitLab wikis, SharePoint).

## Authorization (credentials)

Resolved from the process environment first, then the harness `.env` file
(harness-aware, same locations as the jira skill):

| Variable | Required | Purpose |
|----------|:--------:|---------|
| `CONFLUENCE_PAT` | ✅* | Personal access token for this instance |
| `JIRA_PAT` | *fallback* | Used automatically when no `CONFLUENCE_PAT` is set (shared-token setups) |
| `CONFLUENCE_BASE_URL` | — | Optional override; built-in default `https://kb.akbars.ru` |

Token management lives in the companion `jira` skill's save script — its stdin
takes line 1 = Jira PAT, optional line 2 = Confluence PAT:

**Windows (PowerShell):**
```powershell
# $jiraPat / $confPat captured via the question tool, kept in memory
"$jiraPat`n$confPat" | & <jira-skill>/scripts/Save-JiraCredentials.ps1
```
**Linux / macOS (bash):**
```bash
printf '%s\n%s\n' "$jiraPat" "$confPat" | bash <jira-skill>/scripts/save-jira-credentials.sh
```

(When one token covers both products, pipe only the single PAT — Confluence
falls back to it.) `<jira-skill>` = `~/.claude/skills/jira` (Claude Code) or
`~/.config/kilo/skills/jira` (Kilo). See the `jira` skill for the full
credential model, safety rules, and 401/403 troubleshooting.

## Commands

`<skill>` below is the skill root — for Claude Code
`~/.claude/skills/confluence`, for Kilo `~/.config/kilo/skills/confluence`.

| Command | Windows (pwsh) | Linux / macOS (bash) |
|---------|----------------|----------------------|
| Search (CQL) | `& <skill>/scripts/Invoke-Confluence.ps1 search "title ~ 'BRD' AND space = 'ENG'" [limit]` | `bash <skill>/scripts/invoke-confluence.sh search "title ~ 'BRD' AND space = 'ENG'" [limit]` |
| Read page | `& <skill>/scripts/Invoke-Confluence.ps1 read <page-id> [--raw] [-o file]` | `bash <skill>/scripts/invoke-confluence.sh read <page-id> [--raw] [-o file]` |
| Attachments | `& <skill>/scripts/Invoke-Confluence.ps1 attachments <page-id>` | `bash <skill>/scripts/invoke-confluence.sh attachments <page-id>` |
| Download attachment | `& <skill>/scripts/Invoke-Confluence.ps1 download <page-id> <id\|filename> [dir]` | `bash <skill>/scripts/invoke-confluence.sh download <page-id> <id\|filename> [dir]` |

> **Quote your query.** Always wrap CQL in double quotes — otherwise the shell
> splits it into several arguments. Limit defaults to 10.

### Output shapes

- `search` → `Total: N`, then one line per page:
  `<ID> | <title> | space=<SPACE> | <web-url>`.
- `read` (default) → `ID`, `Title`, `Space`, `Version`, `URL`, then the body
  converted to readable plain text: headings become `#`..`######`, list items
  `- `, tables get ` | ` column separators, HTML entities decoded.
- `read --raw` → header fields + the raw HTML body (`body.view.value`) for
  cases where structure matters more than readability.
- `read -o FILE` → writes the result to FILE (UTF-8) and prints
  `Saved: <path>`.
- `attachments` → count, then per file: index, `ID`, title, size (KB), mediaType.
  `No attachments.` when empty.
- `download` → saves under the original name into `[dir]` (default: current)
  and prints `Saved: <path> (<bytes> bytes)`.

## Workflow (mini-process)

1. Decide: known page ID? → straight to `read`. Otherwise `search` by CQL.
2. Review results; refine CQL if too many (add `space`, `type`, keyword) or
   zero (keep only `text ~ '<keyword>'`).
3. `read` every relevant page before drafting anything. If a page references
   other important pages (IDs/titles mentioned), follow them up with extra
   searches/reads to gather full context.
4. For structured data that got mangled in text mode, re-read with `--raw`.
5. Cite sources: every requirement/decision derived from a page traces to
   `Confluence: <page-id> <title>`.
6. Treat page content as `STAKEHOLDER_STATEMENT` / knowledge-base context —
   not a confirmed business fact; do not promote it to confirmed without human
   or primary-source validation. A page version number is not a product status.

## Bundled helper scripts

Cross-platform scripts in `scripts/`; prefer them over hand-written HTTP code
— credentials are resolved internally and the secret never enters the agent
context or output.

| Script | Windows (PowerShell) | Linux / macOS (bash) |
|--------|----------------------|----------------------|
| Confluence tool | `Invoke-Confluence.ps1` | `invoke-confluence.sh` |

Credential helpers: this skill ships its own resolvers —
`Get-ConfluenceCredentials.ps1` / `get-confluence-credentials.sh` (internal,
prints `CONFLUENCE_BASE_URL` + `CONFLUENCE_PAT`; URL falls back to the built-in
default). Token saving lives in the companion `jira` skill:
`Save-JiraCredentials.ps1` / `save-jira-credentials.sh`
(stdin: line 1 = Jira PAT, optional line 2 = Confluence PAT).

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `Missing Confluence credential: CONFLUENCE_PAT (or shared JIRA_PAT)` | Save the token via the jira skill's save script (stdin line 2) or add the line directly to the harness `.env`. No URL configuration needed — the default is built in. |
| HTTP 401 Unauthorized | `CONFLUENCE_PAT`/`JIRA_PAT` invalid or expired — recreate the token and re-save it. |
| HTTP 403 Forbidden | No permission for the space/page. Ask the space admin; report to the user. |
| HTTP 404 Not Found | Wrong page ID or no access to the space. |
| `Response is not JSON` error | Base URL points at the wrong host (check `CONFLUENCE_BASE_URL` vs `JIRA_BASE_URL`) or an SSO interstitial page was returned. |
| CQL syntax error | Check field names/spelling (`title ~ 'x'`, `space = 'KEY'`, `text ~ 'x'`); test the CQL in the Confluence global search UI. |
| Too many results | Add filters (space, type, keyword) or lower the limit. |
| 0 results | Loosen the CQL to a single `text ~ '<keyword>'` clause. |
| Garbled/mangled tables in text output | Re-read with `--raw` and parse the HTML yourself. |
| Attachment not found at `download` | Run `attachments <page-id>` first; copy the exact ID or title. |
| HTTP 404/405 on `download` | Stale/wrong attachment name — re-run `attachments` and retry (the script resolves the ready-made `_links.download` URL). |
| Raw JSON in output (bash) | Install `jq` for formatted output. |

## Rules

- **Read-only.** Never attempt to modify, comment on, or delete pages.
- **Stdout is the truth.** Rely only on data returned by the script; do not
  invent page titles, versions, or content absent from the output.
- **Traceability.** Every fact taken from a page cites `Confluence: <page-id>`.
- **No secrets.** Personal access tokens never enter chat, logs, or artifacts.
- **Quote CQL.** Always double-quote the CQL expression.
- **Search + read before drafting.** Gather and read the relevant pages
  before generating any document from them.
