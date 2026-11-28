---
name: testrail-api
description: "TestRail REST API for test management. Use when the user mentions \"TestRail\", \"test cases\", \"test runs\", \"test results\", or test management operations. Reads anything (projects, sections, cases, runs, results, plans, users); write flows cover run/result management (create/update run, add results, close run) and case editing; delete operations only on an explicit user request. Credentials (TESTRAIL_USER + TESTRAIL_API_KEY) are read from the harness .env (~/.claude/.env for Claude Code, ~/.config/kilo/.env for Kilo, ~/.pi/agent/.env for pi); request and save them (masked) when missing. The base URL defaults to the corporate instance and can be overridden with TESTRAIL_BASE_URL."
---

# TestRail API

Direct TestRail REST API integration through bundled bash wrappers.

- **Instance:** https://tr.dev.akbars.ru (built-in default — no config needed)
- **API:** TestRail REST API v2 (`${TESTRAIL_URL}/index.php?/api/v2`)
- **Auth:** basic auth with the user email and an API key; the base URL
  defaults to the corporate instance and can be overridden with
  `TESTRAIL_BASE_URL` in the environment or the harness `.env` file
  (legacy alias: `TESTRAIL_URL`).

## When to Use

- The user asks «сколько тест-кейсов в проекте» / needs case counts, case
  lists, sections, plans, milestones, runs, or results.
- Acceptance results must be recorded: create a run, push results per case,
  close the run (the `qa` agent's acceptance flow); the written checklist can
  be uploaded as cases via `add_case.sh`.
- Case content needs editing (title, priority) or bulk export to JSON.
- Tracker data is used as a **source of test-management facts** — counts,
  statuses, run results stay traceable to TestRail responses.

## When Not to Use

- Deleting cases, runs, or attachments — only on an explicit user request
  (`delete_case.sh`, `delete_attachment.sh`).
- Reading requirements, BRDs, or regulations — use the `confluence` skill;
  reading tickets — use the `jira` skill.
- Writing automated tests — that is the `tester` agent's job; TestRail stores
  manual/acceptance results, not test code.

## Authorization (credentials)

Credentials are resolved in this order (first non-empty wins):

1. Process environment variables;
2. The harness `.env` file (the scripts are **harness-aware**):

| Harness | Skill location | `.env` file |
|---------|----------------|-------------|
| Claude Code | `~/.claude/skills/testrail-api/` | `~/.claude/.env` |
| Kilo | `~/.config/kilo/skills/testrail-api/` | `~/.config/kilo/.env` |
| pi | `~/.pi/agent/skills/testrail-api/` | `~/.pi/agent/.env` |

| Variable | Required | Purpose |
|----------|:--------:|---------|
| `TESTRAIL_USER` | ✅ | Email of a TestRail account with access to the relevant projects |
| `TESTRAIL_API_KEY` | ✅ | API key of that account |
| `TESTRAIL_BASE_URL` | — | Optional override; built-in default `https://tr.dev.akbars.ru` |

> **Where to get the API key:** TestRail → *My Settings* → *API Keys*. The
> value is shown once at creation. Scope control stays at the account level:
> prefer a dedicated account where the admin allows it.

### Creating / updating the `.env`

Add two lines (no surrounding quotes, LF line endings) to the harness `.env`:

```
TESTRAIL_USER=<email>
TESTRAIL_API_KEY=<api-key>
```

Or save interactively — the values are piped through stdin, never passed as
command-line arguments, and only a masked confirmation is printed:

**Windows (PowerShell):**
```powershell
"$user", "$key" | & <skill>/scripts/Save-TestRailCredentials.ps1
# optional third line or -TestRailBaseUrl overrides the base URL
```

**Linux / macOS (bash):**
```bash
printf '%s\n%s\n' "$user" "$key" | bash <skill>/scripts/save-testrail-credentials.sh
```

The save script upserts `TESTRAIL_USER` and `TESTRAIL_API_KEY`, removes the
legacy `TESTRAIL_URL` line so base-URL mode stays unambiguous, preserves
unrelated keys (e.g. `JIRA_PAT`, `ABDT_GITLAB_TOKEN`), and prints only a
masked confirmation (last 4 characters, e.g. `…abcd`).

### Credential safety

- Never print the API key to chat, logs, or response bodies; verify presence,
  not values.
- Never put credentials into any saved artifact (reports, docs, code) — they
  are secrets.
- If a credential leaks, revoke it in TestRail and re-save with the save script.

## Requirements

- `bash` (Git Bash on Windows), `curl`, `node` (JSON handling; no `jq`).
- `doctor.sh` validates all of the above plus API access in one call.

## Commands

All commands run with the skill root as `<skill>` — for pi
`~/.pi/agent/skills/testrail-api`, for Claude Code `~/.claude/skills/testrail-api`.

| Intent | Command |
|--------|---------|
| Setup/auth smoke check | `bash <skill>/scripts/doctor.sh` |
| Discover projects (unknown `PROJECT_ID`) | `bash <skill>/scripts/get_projects.sh` |
| Total case count | `bash <skill>/scripts/count_cases.sh PROJECT_ID [SECTION_ID] [--suite SUITE_ID]` |
| Case list (plain `C{id}: {title}`) | `bash <skill>/scripts/list_cases.sh PROJECT_ID [SECTION_ID] [--format json]` |
| Raw paginated case page | `bash <skill>/scripts/get_cases.sh PROJECT_ID [SECTION_ID]` |
| One case | `bash <skill>/scripts/get_case.sh CASE_ID` |
| Single field without JSON parsing | `bash <skill>/scripts/get_case_field.sh CASE_ID FIELD` |
| Precondition shortcut | `bash <skill>/scripts/get_case_precondition.sh CASE_ID` |
| Reference data (statuses, users, fields…) | `bash <skill>/scripts/get_reference_data.sh RESOURCE [ARG]` |
| Runs / results of a run / single test | `get_runs.sh`, `get_results_for_run.sh`, `get_results_for_case.sh`, `get_test.sh` |
| Plans / milestones / sections | `get_plans.sh`, `get_milestones.sh`, `get_sections.sh` |
| Create section (e.g. `Change Request/<KEY>`; nested via parent) — write: only after explicit user consent | `bash <skill>/scripts/add_section.sh PROJECT_ID SUITE_ID NAME [PARENT_SECTION_ID] [DESCRIPTION]` — `PARENT_SECTION_ID` из `get_sections.sh`; без него секция создаётся в корне suite |
| Create run (`CASE_IDS` optional, comma-separated) | `bash <skill>/scripts/create_run.sh PROJECT_ID SUITE_ID NAME [CASE_IDS]` |
| Update / close run | `update_run.sh RUN_ID NAME [DESCRIPTION]`, `close_run.sh RUN_ID` |
| Add result (by test / by run+case / bulk) | `add_result.sh TEST_ID STATUS_ID COMMENT [ELAPSED]`, `add_result_for_case.sh RUN_ID CASE_ID STATUS_ID COMMENT [ELAPSED] [PAYLOAD_JSON_FILE]`, `bulk_results.sh RUN_ID RESULTS_FILE` |
| Create case in section (upload checklist items) | `bash <skill>/scripts/add_case.sh SECTION_ID TITLE [REFS] [PRIORITY_ID] [ESTIMATE]` — `ESTIMATE` в формате TestRail (`30s`, `5m`, `1h`); инстанс tr.dev.akbars.ru требует его как обязательное поле |
| Edit / import cases | `update_case.sh CASE_ID TITLE [PRIORITY_ID]`, `import_cases.sh PROJECT_ID [OUTPUT_FILE]` |
| Attachments | `get_attachments.sh`, `add_attachment.sh`, `delete_attachment.sh` |
| Delete (explicit request only) | `delete_case.sh CASE_ID` |

Result `STATUS_ID` (standard set; `get_reference_data.sh statuses` shows the
instance's actual list): **1** = Passed, **2** = Blocked, **3** = Untested,
**4** = Retest, **5** = Failed.

Per-step results: pass a full JSON payload file as the 6th arg of
`add_result_for_case.sh` — the file carries `status_id`, `comment` and
`custom_step_results`: one object per case step
`{"content", "expected", "actual", "status_id"}` where `content`/`expected`
match the case steps verbatim. Enriching/deleting already-submitted results
is version-dependent: on `tr.dev.akbars.ru` `edit_result` / `update_result` /
`delete_result` are NOT available (checked 2026-09-17, «Unknown method») —
record step data at initial submission.

Creating a task subsection under `Change Request` (find the parent id first,
then create only after the user agreed to the upload set):

```bash
bash <skill>/scripts/get_sections.sh 12 34          # find "Change Request" -> id 567
bash <skill>/scripts/add_section.sh 12 34 "PRJ-4812" 567
```

### Output shapes

| Intent | Output |
|--------|--------|
| `count_cases.sh` | plain integer |
| `list_cases.sh` | plain text `C{id}: {title}`; `--format json` → object with `count` and `cases` |
| `get_case.sh` | raw JSON case object |
| `get_case_field.sh` | plain scalar/string, compact JSON for arrays/objects |
| `get_case_precondition.sh` | plain text / raw field value |
| write scripts | raw JSON of the created/updated entity |

Scripts print a `Using env: ...` diagnostic to **stderr** (suppress with
`TESTRAIL_SHOW_ENV_SOURCE=0`) so stdout stays parse-friendly.

## Pagination

- `get_cases`, `get_runs`, `get_results*` and similar endpoints are paginated.
- Do **not** assume `.size` is a safe total unless `_links.next` is empty.
- Use `count_cases.sh` / `list_cases.sh` — they auto-paginate and merge pages.

## Workflow (qa acceptance)

1. Unknown project: `get_projects.sh` → match by name → `PROJECT_ID`.
2. Build the checklist from the requirement, not from TestRail; use
   `list_cases.sh` / `get_case.sh` to map checklist items to existing cases.
3. `create_run.sh PROJECT_ID SUITE_ID NAME [CASE_IDS]` → `RUN_ID`.
4. Per checked item: `add_result_for_case.sh RUN_ID CASE_ID STATUS_ID COMMENT`
   (or `add_result.sh` for plain tests). `bulk_results.sh` for batches.
5. `close_run.sh RUN_ID` after the last result; summarize the run's results in
   the test report.

## Troubleshooting

| Problem | Solution |
|---------|----------|
| `Missing TestRail credentials: ...` | Save them via `Save-TestRailCredentials.ps1` / `save-testrail-credentials.sh` (stdin) or add the lines to the harness `.env`. Restart the session if the value was set after it started. |
| `required command 'node' not found` | Install Node.js (the agent harnesses already run on it); scripts use `node` instead of `jq`. |
| `required command 'curl' not found` | Use a shell with curl (Git Bash on Windows ships it). |
| HTTP 401 Unauthorized | Wrong `TESTRAIL_USER`/`TESTRAIL_API_KEY` or API access disabled for the account (enable in *My Settings* → *API Keys*). |
| HTTP 403 Forbidden | No permission for the project/endpoint. Ask the TestRail admin; report to the user. |
| HTTP 404 Not Found | Wrong entity id, or the entity belongs to another project. |
| HTTP 429 | The script retries with backoff automatically; if it still fails, wait and retry. |
| Case count looks wrong | `size` is per-page; use `count_cases.sh`, not a single `get_cases` page. |
| Cyrillic garbled in Git Bash | Ensure a UTF-8 locale. |

## API reference

Full endpoint/payload reference: wiki MCP `wiki_read("wiki/entities/testrail-api.md")`
— read on demand, do not load it by default. Raw source: `raw/api/testrail.md`
in the wiki repo clone (`~/.local/share/llm-wiki`, contributors only).

Official docs: https://support.testrail.com/hc/en-us/categories/7076541806228-API-Manual

## Rules

- **Secrets never enter chat, logs, or saved artifacts.** Pipe credentials
  through the save scripts; masked output only.
- **Stdout is the truth.** Rely only on data returned by the scripts; do not
  invent counts, statuses, or results absent from the output.
- **Delete operations require an explicit user request.** Everything else
  (create/update runs, results, cases) is allowed within the task scope.
- **Results reflect the actual check.** Record a `STATUS_ID` only for items
  that were actually executed; skipped items stay without a result.
