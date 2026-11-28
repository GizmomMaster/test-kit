---
name: abdt-gitlab
description: "Access source code of Abdt* libraries from the corporate GitLab at gitlab.akbars.tech/sharedprojects. Use when needing to clone, browse, search, or analyze the source of NuGet packages whose names start with Abdt (e.g. Abdt.Common, Abdt.Data, Abdt.Infrastructure, Abdt.Extensions), search corporate GitLab projects, or read the ABDT_GITLAB_TOKEN from the harness .env (~/.claude/.env for Claude Code, ~/.config/kilo/.env for Kilo, ~/.pi/agent/.env for pi) and interactively request and save it (masked) when missing. The same read-only token and API pattern apply to any other corporate repo on gitlab.akbars.tech (e.g. back/*) for reading issues, MRs, discussions and diffs. Provides cross-platform helper scripts (PowerShell and bash) for token-safe, read-only cloning and API search. DO NOT USE FOR: looking up Abdt libraries on public NuGet.org or GitHub, or modifying Abdt repositories without an explicit user request."
---

# Corporate GitLab & Abdt Libraries

Access the source code of `Abdt*` libraries from the internal corporate
GitLab instead of public registries. All access is **read-only**.

- **Server:** https://gitlab.akbars.tech/sharedprojects/
- **Repo URL pattern:** `https://gitlab.akbars.tech/sharedprojects/<LibraryName>.git`
- **Access mode:** read-only (token scopes: `read_api`, `read_repository`)

## When to Use

- The source of a package whose name starts with `Abdt` is needed (e.g. `Abdt.Common`, `Abdt.Data`, `Abdt.Infrastructure`).
- A search of the corporate GitLab for a project is needed.
- An Abdt library must be cloned for reading, debugging, or analysis.
- The tag or branch matching the package version used in a project must be located.
- The `ABDT_GITLAB_TOKEN` is missing and needs to be requested from the user and saved.
- Any other corporate repo on `gitlab.akbars.tech` (not only `sharedprojects/Abdt*`): the same read-only token (`read_api`, `read_repository`) and API pattern apply — e.g. reading issues, MRs, discussions and diffs on `back/*` projects.
- MR review comments / discussions must be read (e.g. to prepare a response to reviewer feedback) — see Step 6.

## When Not to Use

- Looking up `Abdt*` source on public sources (NuGet.org, GitHub) — it is internal only.
- Modifying Abdt repositories (the token scopes enforce read-only; push will fail).
- Publishing or copying Abdt source to external/public resources.

## Restricted-shell agents (agent-pack)

Read-only agents in agent-pack (`solution-architect`, `reviewer`, `tech-writer`) run
under a shell allowlist — the agent-guard blocks executing these helper scripts
(`bash`/`pwsh` invocations are not on the list; `analyst` carries an explicit
`*abdt-gitlab*` shell grant and can run them). If script execution is denied by the
shell guard, do NOT retry script variants — fall back to:

- an existing local clone: `git -C <clone-dir> log/show/branch` (read-only git forms are allowlisted);
- the LLM wiki entity pages via the wiki MCP (`wiki_read("wiki/entities/abdt-<domain>.md")`);
- asking the user to run the script or clone the repo.

## Authorization (token)

Repositories require authentication. The token is stored locally in a
harness-specific `.env` file. The skill scripts are **harness-aware**: they
detect which copy of the skill invoked them and use the matching `.env` path.

| Harness | Skill location | `.env` file |
|---------|----------------|-------------|
| Claude Code | `~/.claude/skills/abdt-gitlab/` | `~/.claude/.env` |
| Kilo | `~/.config/kilo/skills/abdt-gitlab/` | `~/.config/kilo/.env` |
| pi | `~/.pi/agent/skills/abdt-gitlab/` | `~/.pi/agent/.env` |

For **Claude Code** the `.env` file is `~/.claude/.env` and stores **only** the
GitLab token (nothing else):

```
# ~/.claude/.env
ABDT_GITLAB_TOKEN=<token>
```

> The `.env` file is gitignored by Claude Code and never committed.

### Creating / updating the `.env` (Claude Code)

1. Sign in to https://gitlab.akbars.tech
2. User Settings -> Access Tokens
3. Create a token with scopes: `read_api`, `read_repository` (no more)
4. Create `~/.claude/.env` (if it does not exist) and add exactly one line:
   `ABDT_GITLAB_TOKEN=<token>` (no surrounding quotes)
5. Tokens expire — refresh the value in the file when needed.

Alternatively, pipe the token to `Set-AbdtToken` / `set-abdt-token` (see
below), which creates or updates the correct `.env` automatically.

### Token scopes and read-only enforcement

The token must have **only** these scopes:
- `read_api` — read project metadata via the API
- `read_repository` — clone (read) repository contents

These scopes **do not include** `write_repository` or `api` (full), so:
- `git push` will fail with 401/403 at the GitLab level.
- Local commits are possible but cannot be pushed.
- The bundled scripts never provide push, commit, or modify operations.

### Obtaining the token

1. Sign in to https://gitlab.akbars.tech
2. User Settings -> Access Tokens
3. Create a token with scopes: `read_api`, `read_repository` (no more)
4. Save the value to the harness `.env` (see table above) after
   `ABDT_GITLAB_TOKEN=` — for Claude Code that is `~/.claude/.env`.
5. Tokens expire — refresh the value in the file when needed.

If the token is missing or empty when a clone/search is attempted, the agent
may request it interactively (see Step 0 below) and save it with
`Set-AbdtToken` / `set-abdt-token`, which read the value from the pipeline
or stdin and mask it in all output (only the last 4 characters are shown,
e.g. `…abcd`).

### Token safety

- Never print the token value to logs, chat output, or response bodies.
- Never commit the harness `.env` files (`~/.claude/.env`, `~/.config/kilo/.env`) to git.
- Never share the token with third parties.
- If compromised — revoke in GitLab and create a new one.
- When requesting the token interactively, never echo the full value back; confirm only with a masked form (last 4 characters, e.g. `…abcd`).
- Pass the token to `Set-AbdtToken` via the pipeline/stdin (not as a command-line argument) so it does not appear in the process argument list.
- Once a token has been typed into the session, treat the session as sensitive: do not share it and avoid committing anything that embeds the value.

## Workflow

### Step 0: Ensure the token is present

Before clone/search, verify the token is available.

**Windows (PowerShell):**
```powershell
& ~/.config/kilo/skills/abdt-gitlab/scripts/Get-AbdtToken.ps1
```

**Linux / macOS (bash):**
```bash
bash ~/.config/kilo/skills/abdt-gitlab/scripts/get-abdt-token.sh
```

If the script returns empty or errors (file or key missing, or value empty):
1. Use the `question` tool to ask the user for the token. Include how to
   create it (GitLab -> User Settings -> Access Tokens, scopes
   `read_api`, `read_repository`).
2. Save it **without echoing the full value** by piping the token to the
   save script (the value never appears in the process argument list):

   **Windows (PowerShell):**
   ```powershell
   $token | & ~/.config/kilo/skills/abdt-gitlab/scripts/Set-AbdtToken.ps1
   ```
   **Linux / macOS (bash):**
   ```bash
   printf '%s' "$token" | bash ~/.config/kilo/skills/abdt-gitlab/scripts/set-abdt-token.sh
   ```

3. The save script prints only a masked confirmation (e.g.
   `Token saved (…abcd) to …`). Do **not** repeat the full token in the
   response.
4. Proceed with Step 1+.

If the user declines to provide a token, stop and explain that access
requires a valid token — do not attempt clone/search without one.

### Step 1: Identify the library

Determine the exact package name starting with `Abdt` (e.g. from `.csproj`
`PackageReference` entries or `dotnet list package` output).

### Step 2: Search the corporate GitLab (optional)

If the exact repository name is uncertain, search via the API.

**Windows (PowerShell):**
```powershell
& ~/.config/kilo/skills/abdt-gitlab/scripts/Find-AbdtRepo.ps1 -Search Abdt.Infrastructure
```

**Linux / macOS (bash):**
```bash
bash ~/.config/kilo/skills/abdt-gitlab/scripts/find-abdt-repo.sh Abdt.Infrastructure
```

Review the printed `path_with_namespace` to confirm the repository.

### Step 3: Clone the repository (read-only)

Clone with the token-safe wrapper. The token is read internally and never
exposed to the agent context. The clone is for reading/analysis only — do
not push or modify.

**Windows (PowerShell):**
```powershell
& ~/.config/kilo/skills/abdt-gitlab/scripts/Clone-AbdtRepo.ps1 -Name Abdt.Infrastructure
& ~/.config/kilo/skills/abdt-gitlab/scripts/Clone-AbdtRepo.ps1 -Name Abdt.Infrastructure -Branch v1.2.3
```

**Linux / macOS (bash):**
```bash
bash ~/.config/kilo/skills/abdt-gitlab/scripts/clone-abdt-repo.sh Abdt.Infrastructure
bash ~/.config/kilo/skills/abdt-gitlab/scripts/clone-abdt-repo.sh Abdt.Infrastructure ./Abdt.Infrastructure v1.2.3
```

### Step 4: Analyze the source

Read, debug, or analyze the cloned source. Do not modify library repos
without an explicit user request. Do not push — the token scopes enforce
read-only at the GitLab level.

### Step 5: Clean up (optional)

Remove the cloned directory when analysis is complete if it is no longer
needed.

### Step 6: Read MR discussions / review comments (API)

To read review comments on a merge request in any corporate repo (e.g. before
responding to reviewer feedback), resolve the project id from the web URL (namespace
path with `/` URL-encoded as `%2F`), then fetch the MR and its discussions. Keep the
token in a temporary curl config file — never in the command line or output.

```bash
TOKEN=$(grep '^ABDT_GITLAB_TOKEN=' ~/.pi/agent/.env | cut -d= -f2-)  # harness .env — see table above
HF="$(mktemp)"; echo "header = \"PRIVATE-TOKEN: ${TOKEN}\"" > "$HF"
B=https://gitlab.akbars.tech/api/v4
PID=$(curl -sS --config "$HF" "$B/projects/back%2Fllm-mcp-server" | jq -r '.id')
# open MRs for a source branch:
curl -sS --config "$HF" "$B/projects/$PID/merge_requests?state=opened&source_branch=<branch>" \
  | jq -r '.[] | "\(.iid) \(.title) \(.sha[0:8])"'
# discussions (system notes included — author/body separate real comments):
curl -sS --config "$HF" "$B/projects/$PID/merge_requests/<iid>/discussions?per_page=100" \
  | jq -r '.[] | "[\(.id[0:8])] resolved=\((.notes[0].resolved // false)|tostring) \(.notes[0].author.username // "?"): \((.notes | map(.body) | join(" ~~ "))[0:200])"'
rm -f "$HF"
```

The same pattern reads issues (`/issues`) and diffs (`/merge_requests/<iid>/diffs`).
Replying to comments or resolving a thread is an API **write** — the default
read-only token returns 403, and remote writes are human-only (pack contract):
draft the reply text and a ready-to-run command, the human posts it.

## Bundled helper scripts

This skill ships **cross-platform** scripts in `scripts/` that read the
token internally, so the token value never enters the agent context or
output. **Prefer these wrappers over hand-writing token-handling code.**

All scripts live at the skill scripts directory, which for Claude Code is
`~/.claude/skills/abdt-gitlab/scripts/` and for Kilo is
`~/.config/kilo/skills/abdt-gitlab/scripts/`.

| Script | Windows (PowerShell) | Linux / macOS (bash) |
|--------|----------------------|----------------------|
| Read token | `Get-AbdtToken.ps1` | `get-abdt-token.sh` |
| Save token | `Set-AbdtToken.ps1` | `set-abdt-token.sh` |
| Clone repo | `Clone-AbdtRepo.ps1` | `clone-abdt-repo.sh` |
| Search API | `Find-AbdtRepo.ps1` | `find-abdt-repo.sh` |

### Get-AbdtToken / get-abdt-token

Reads `ABDT_GITLAB_TOKEN` from the harness `.env` (Claude Code:
`~/.claude/.env`; Kilo: `~/.config/kilo/.env`). Used internally by the other
scripts. Calling it directly returns the raw token — do not print its
output; prefer the wrappers below.

```powershell
# Claude Code
& ~/.claude/skills/abdt-gitlab/scripts/Get-AbdtToken.ps1
# Kilo
& ~/.config/kilo/skills/abdt-gitlab/scripts/Get-AbdtToken.ps1
```
```bash
# Claude Code
bash ~/.claude/skills/abdt-gitlab/scripts/get-abdt-token.sh
# Kilo
bash ~/.config/kilo/skills/abdt-gitlab/scripts/get-abdt-token.sh
```

### Set-AbdtToken / set-abdt-token

Upserts the `ABDT_GITLAB_TOKEN` line in the harness `.env` (Claude Code:
`~/.claude/.env`; Kilo: `~/.config/kilo/.env`). The token is read from the
pipeline (PowerShell) or stdin (bash) — never from a command-line argument —
so it does not appear in the process argument list. Output is a masked
confirmation (last 4 characters only); the full token is never printed.

For **Claude Code** the `.env` (`~/.claude/.env`) is created/updated by this
script and contains **only** the `ABDT_GITLAB_TOKEN` line.

**Windows (PowerShell):**
```powershell
$token | & ~/.config/kilo/skills/abdt-gitlab/scripts/Set-AbdtToken.ps1
```
**Linux / macOS (bash):**
```bash
printf '%s' "$token" | bash ~/.config/kilo/skills/abdt-gitlab/scripts/set-abdt-token.sh
```

### Clone-AbdtRepo / clone-abdt-repo

Clones `https://gitlab.akbars.tech/sharedprojects/<Name>.git` with `oauth2`
auth. The token is read internally and scrubbed from any error output.
Prints a read-only reminder on success.

```powershell
& ~/.config/kilo/skills/abdt-gitlab/scripts/Clone-AbdtRepo.ps1 -Name Abdt.Infrastructure
& ~/.config/kilo/skills/abdt-gitlab/scripts/Clone-AbdtRepo.ps1 -Name Abdt.Infrastructure -Branch v1.2.3
```
```bash
bash ~/.config/kilo/skills/abdt-gitlab/scripts/clone-abdt-repo.sh Abdt.Infrastructure
bash ~/.config/kilo/skills/abdt-gitlab/scripts/clone-abdt-repo.sh Abdt.Infrastructure ./Abdt.Infrastructure v1.2.3
```

### Find-AbdtRepo / find-abdt-repo

Searches the GitLab project API and prints id, name, path, default branch,
and web URL. Token is read internally.

```powershell
& ~/.config/kilo/skills/abdt-gitlab/scripts/Find-AbdtRepo.ps1 -Search Abdt.Infrastructure
& ~/.config/kilo/skills/abdt-gitlab/scripts/Find-AbdtRepo.ps1 -Search Abdt.Infrastructure -SearchNamespaces
```
```bash
bash ~/.config/kilo/skills/abdt-gitlab/scripts/find-abdt-repo.sh Abdt.Infrastructure
bash ~/.config/kilo/skills/abdt-gitlab/scripts/find-abdt-repo.sh Abdt.Infrastructure 100 --search-namespaces
```

## Validation

- [ ] `Get-AbdtToken.ps1` / `get-abdt-token.sh` returns a non-empty string starting with `glpat-` when the `.env` file contains a valid token.
- [ ] `Find-AbdtRepo.ps1` / `find-abdt-repo.sh` returns a table of matching projects without exposing the token in output.
- [ ] `Clone-AbdtRepo.ps1` / `clone-abdt-repo.sh` successfully clones the repository; on failure, the error output contains `***` instead of the token.
- [ ] On success, the clone script prints a READ-ONLY reminder.
- [ ] No script (PowerShell or bash) prints the raw token value to stdout, stderr, or logs.
- [ ] No script provides push, commit, or modify operations.
- [ ] `Set-AbdtToken.ps1` / `set-abdt-token.sh` upserts the `ABDT_GITLAB_TOKEN` line and prints only a masked confirmation (last 4 characters); the full token never appears in stdout, stderr, or the process argument list.

## Common Pitfalls

| Pitfall | Solution |
|---------|----------|
| Token not found in `.env` | Request the token from the user interactively and save it with `Set-AbdtToken` / `set-abdt-token`; or manually add `ABDT_GITLAB_TOKEN=<value>` (no surrounding quotes) to the harness `.env` — `~/.claude/.env` for Claude Code, `~/.config/kilo/.env` for Kilo. |
| Token expired (401 Unauthorized) | Generate a new token in GitLab User Settings -> Access Tokens, then save it with `Set-AbdtToken` / `set-abdt-token` (or update the `.env` file). |
| Wrong repository name | Run `Find-AbdtRepo` / `find-abdt-repo` first to confirm the exact `path_with_namespace`. |
| Token leaked in git error output | The wrapper scripts scrub the token, but hand-written commands may not — always use the bundled scripts. |
| Token passed as a command-line argument | Pass it via pipeline/stdin to `Set-AbdtToken`; command-line arguments appear in the process list and logs. |
| Cloning to a directory that already exists | `git clone` fails; remove or rename the existing directory first, or specify a different destination. |
| bash script not executable | Run `chmod +x scripts/*.sh` or invoke with `bash <script>.sh`. |
| jq not installed (bash search) | `find-abdt-repo.sh` falls back to raw JSON output; install `jq` for formatted table output. |
| Attempting to push changes | The token scopes (`read_api`, `read_repository`) do not include write access — push will fail at the GitLab level. The clone is read-only. |
| POST to discussions / notes returns 403 | Expected: the default token is read-only. Prepare the reply text and a ready-to-run command for the user — remote writes are human-only (pack contract). |

## Rules

- Do not look up `Abdt*` source in public sources (NuGet.org, GitHub) — it lives in the internal corporate repo.
- To study, debug, or analyze source, clone the needed repo with the token (use the wrapper script).
- For a specific version, check tags and branches; prefer the tag matching the package version used in the project.
- Do not publish or copy `Abdt*` source to external public resources.
- Access is **read-only** — do not push, commit, or modify library repos. The token scopes enforce this at the GitLab level.
- Reading MR discussions / review comments is supported (Step 6). Replying or resolving a thread is a remote write — out of scope for this skill: draft the reply text and hand the user a ready command; the read-only token cannot POST (403).
- Use the bundled wrapper scripts on the appropriate platform (PowerShell on Windows, bash on Linux/macOS).
- When the token is missing, request it from the user and save it with `Set-AbdtToken` / `set-abdt-token`; never echo the full value back.