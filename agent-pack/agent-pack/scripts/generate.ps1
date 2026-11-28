#!/usr/bin/env pwsh
<#
.SYNOPSIS
    agent-pack: generate harness artifacts from the neutral canon.
    canon/*.md          -> dist/kilo/agent/*.md    + dist/claude/agents/*.md
    canon/commands/*.md -> dist/kilo/command/*.md  + dist/claude/commands/*.md
    canon               -> dist/kilo/plugin/agent-pack/ (kilo plugin: loader.ts
                           source copy + package.json + agents.json + commands.json)

.DESCRIPTION
    Pure PowerShell (no Windows-only APIs) — runs in a Linux CI container.
    Deterministic: same input -> byte-identical output (LF, UTF-8 no BOM).
    All validations run BEFORE dist is written (temp dir first, then swap).

    Validations:
      1. frontmatter parses; name/role present; names unique; file name == name.
      2. tools/shell/subagents/model/skills resolve via the mapping tables.
      3. subagents must not declare ask_user (hard-unavailable in Claude).
      4. every skills: [...] entry exists as skills/<name>/SKILL.md.
      5. no @-imports, machine path literals or harness tools in bodies;
         refs are referenced only via the ~/.agent-pack/refs/... anchor.
      6. laziness invariant: body size <= canon/baseline.json.
      7. claude output must not contain a skills: field (anti-eager).
      8. kilo permission maps: deny entries first, allow last; trailing deny is an error.

     command validations (canon/commands/, prefix C):
       C1. frontmatter parses; description present; kebab-case name == file name; names unique.
       C2. allowedTools resolve via the command mapping table.
       C5. argumentHint must be backed by argument placeholders in the body
           ($ARGUMENTS, $@, $1...); emitted to pi/claude only (kilo lacks the key).
       C3. conditional sections well-formed: BEGIN/END pairs, no nesting, markers on
           their own lines; unknown placeholders forbidden.
       C4. no kilo-exclusives in bodies (forbidden in canon).

     command emission: kilo — frontmatter with description only (allowed-tools unsupported);
     claude — description + allowed-tools (neutral names -> claude tool names, fixed order).

.NOTES
    name stop-list: architect, plan — they collide with built-in kilo agents whose
    permission presets kwf() merges after user-defined ones (not overridable via config).
#>

[CmdletBinding()]
param(
    [string]$CanonDir = "",
    [string]$DistDir = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

# ---------------------------------------------------------------- paths
$scriptRoot = $PSScriptRoot
if ([string]::IsNullOrEmpty($scriptRoot)) { $scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path }
$packRoot = Split-Path -Parent $scriptRoot
if ([string]::IsNullOrEmpty($CanonDir)) { $CanonDir = Join-Path $packRoot "canon" }
if ([string]::IsNullOrEmpty($DistDir))  { $DistDir  = Join-Path $packRoot "dist" }
$KiloOut = Join-Path $DistDir "kilo/agent"
$KiloPluginOut = Join-Path $DistDir "kilo/plugin/agent-pack"
$KiloPluginSource = Join-Path $packRoot "kilo/plugin"
$ClaudeOut = Join-Path $DistDir "claude/agents"
$CanonCmdDir = Join-Path $CanonDir "commands"
$KiloCmdOut = Join-Path $DistDir "kilo/command"
$ClaudeCmdOut = Join-Path $DistDir "claude/commands"
$PiAgentOut = Join-Path $DistDir "pi/agents"
$PiPromptOut = Join-Path $DistDir "pi/prompts"
$PiExtOut = Join-Path $DistDir "pi/extensions"
$PiExtSource = Join-Path $packRoot "pi/extensions"
$BaselinePath = Join-Path $CanonDir "baseline.json"
$SkillsDir = Join-Path $packRoot "skills"
$PluginManifestPath = Join-Path $packRoot ".claude-plugin/plugin.json"
$PackageJsonPath = Join-Path $packRoot "package.json"

# ---------------------------------------------------------------- tables
# neutral model name -> kilo provider-id / claude alias
$ModelMap = @{
    "qwen400b"  = @{ kilo = "abdt-all/qwen400b";  claude = "haiku"; pi = "aibars/qwen400b" }
    "glm52"     = @{ kilo = "abdt-all/glm52";     claude = "fable"; pi = "aibars/glm52" }
    "qwen27bx4" = @{ kilo = "abdt-all/qwen27bx4"; claude = "sonnet"; pi = "aibars/qwen27bx4" }
    "ds4-flash" = @{ kilo = "abdt-all/ds4-flash"; claude = "opus";  pi = "aibars/ds4-flash" }
}

# neutral tools -> claude (PascalCase); kilo emission is handled separately.
# $null = tool does not exist in claude (validator warns, emission skipped).
$ToolMap = [ordered]@{
    "read"          = @("Read")
    "grep"          = @("Grep")
    "glob"          = @("Glob")
    "edit"          = @("Edit")
    "write"         = @("Write")
    "shell"         = @("Bash", "PowerShell")   # emitted only when the shell list is non-empty
    "delegate"      = $null                     # special-cased: Agent / Agent(a, b)
    "ask_user"      = @("AskUserQuestion")      # primary/both only
    "webfetch"      = @("WebFetch")
    "websearch"     = @("WebSearch")
    "github_search" = $null                     # pi-extension tool; does not exist in claude
    "library_docs"  = $null                     # pi-extension tool; does not exist in claude
    # claude: MCP-тулы плагина у allowlist-агентов (allowlist режет mcp__* — верифицировано
    # live 2026-10-30), поэтому токен эммитит полный список wiki-тулов abdt-mcp.
    # Имена тула содержат префикс плагина (mcp__plugin_agent-pack_<сервер>__*, live
    # 2026-10-30; прежний префикс по имени сервера устарел) — при переименовании
    # плагина или сервера синхронизировать этот список (drift-риск принят, план
    # wiki-mcp-migration, правка 8 + вопрос 6bis, решение владельца 2026-10-30).
    # pi/kilo: $null — pi доставляет MCP селектором mcp:<server> (канон токена), kilo —
    # blanket permission-ключами; wiki-видимость allowlist-агентам этих harness —
    # их собственные механизмы (Этапы pi/Kilo плана), claude-часть здесь.
    "mcp"           = @(
        "mcp__plugin_agent-pack_abdt-mcp__wiki_index",
        "mcp__plugin_agent-pack_abdt-mcp__wiki_read",
        "mcp__plugin_agent-pack_abdt-mcp__wiki_search",
        "mcp__plugin_agent-pack_abdt-mcp__wiki_list",
        "mcp__plugin_agent-pack_abdt-mcp__mcp_ping"
    )
    "todo"          = @("TodoWrite")
    "skills"        = @("Skill")
    "lsp"           = $null                     # kilo-only; claude: warning
    "codemode"      = $null                     # pi builtin tool; does not exist in claude
    "workflow"      = @("Workflow")             # claude-exclusive; omitted for kilo
    "sendmessage"   = @("SendMessage")          # claude-exclusive
    "tasks"         = @("TaskCreate", "TaskList", "TaskGet", "TaskUpdate", "TaskOutput", "TaskStop")  # claude-exclusive
    "enterplanmode" = @("EnterPlanMode")        # claude-exclusive
    "exitplanmode"  = @("ExitPlanMode")         # claude-exclusive
    "memory"        = "__FORBIDDEN__"           # forbidden in canon: kilo_local_recall
}

# neutral tools -> pi (runner/extension tools).
# deterministic order = emission order; a value is a string or an array of strings
# (several tools under one neutral name). tools absent here are skipped for pi
# (delegate/claude-exclusives).
$PiToolMap = [ordered]@{
    "read"      = "read"
    "grep"      = "grep"
    "glob"      = "find"        # pi has no glob; find is the equivalent
    "edit"      = "edit"
    "write"     = "write"
    "shell"     = "bash"
    # Extension tools are listed by their BARE registered names (verified live
    # 2026-10-06 on pi-subagents 0.76 + pi 1.0.4): the runner splits the allowlist
    # into built-ins (no "/") and "extension paths" (contains "/" or .ts/.js);
    # "ext:tools/webfetch" was routed as an extension MODULE path and silently
    # vanished, so allowlist children got only core tools. Bare names go into the
    # session tools allowlist; pi-core setActiveToolsByName ignores unknown names
    # (no spawn error) and activates registered ones. Works in async children
    # (they load ambient extensions incl. the tools extension / built-in MCP /
    # pi-lsp); foreground children load NO ambient extensions — bare extension
    # names are silently ignored there (runner constraint, not a pack bug).
    "webfetch"  = "webfetch"
    "websearch" = "websearch"
    "github_search" = "github_search"
    "library_docs"  = "library_docs"
    # mcp — bare-имена mcp__<server>__<tool> с pi-санитизацией: дефис в имени сервера
    # заменяется на подчёркивание (mcp.json-ключ "abdt-mcp" -> тул "mcp__abdt_mcp__*";
    # live 2026-10-30, pi 1.4.0). Дети получают ВЕСЬ
    # builtin MCP родителя (~/.pi/agent/mcp.json: abdt-mcp wiki + microsoft-learn) через
    # child-only шим-расширение `child-mcp` (пакетный экспорт createMcpExtension из
    # @earendil-works/pi-coding-agent; доставка — subagents.defaultSubagentOnlyExtensions,
    # см. pi/extensions/child-mcp и scripts/setup-subagents.js; план wiki-mcp-migration).
    # Full-access дети получают mcp__* неявно; allowlist-агентам имена нужны явно:
    # bare-имя без "/" проходит в effectiveToolAllowlist ребёнка (pi-subagents
    # child-tool-plan) и активирует зарегистрированный шимом тул (setActiveToolsByName).
    # Селектор mcp:<server> с шимом не сочетается (две MCP-фабрики в одном ребёнке =
    # жёсткое падение запуска, верифицировано live 2026-10-28) — канонических
    # mcp:-селекторов в паке нет. Дрейф-риск: имена содержат имя сервера — при
    # переименовании сервера в mcp.json синхронизировать этот список.
    # microsoft-learn: ключ mcp.json "microsoft-learn" -> mcp__microsoft_learn__* (дефис→_),
    # live 2026-11-06, pi 1.5.0. Прецедент 2026-11-05/06: без bare-имён microsoft-learn
    # allowlist-агенты (solution-architect и др. с "mcp" в tools:) не получали этих тулов
    # вовсе и обходились webfetch (правка карты санкционирована владельцем).
    "mcp"       = @(
        "mcp__abdt_mcp__wiki_index",
        "mcp__abdt_mcp__wiki_read",
        "mcp__abdt_mcp__wiki_search",
        "mcp__abdt_mcp__wiki_list",
        "mcp__abdt_mcp__mcp_ping",
        "mcp__microsoft_learn__microsoft_docs_search",
        "mcp__microsoft_learn__microsoft_code_sample_search",
        "mcp__microsoft_learn__microsoft_docs_fetch"
    )
    # lsp (@ian-pascoe/pi-lsp): lean read/inspection set for allowlist agents
    # (diagnostics, hover, navigation, symbols, code actions). Editing agents
    # (coder/tester, no tools: line) get the full lsp_* family incl. lsp_apply.
    "lsp"       = @("lsp_diagnostics", "lsp_hover", "lsp_goto_definition", "lsp_find_references", "lsp_document_symbols", "lsp_code_actions")
    # codemode (pi builtin, Pi 0.99+): the child's JS script calls the session's own
    # tools in parallel and filters results before the model sees them. In subagent
    # children it is registered by pi-subagents (0.78+) via the host factory ONLY
    # when the agent's tools include "codemode" (full-access children get it
    # implicitly). Scripts have no fs/network and call tools through the same
    # guards; on Pi 0.99+ scripts cannot spawn subagents.
    "codemode"  = "codemode"
    # ask_user (child bridge) retired with the nicobailon migration — children
    # ask the supervisor natively (contact_supervisor); primary sessions keep
    # rpiv ask_user_question (registered direct, no tools: entry needed).
}

# kilo-exclusive tools forbidden in canon — checked in tool names and bodies
$ForbiddenInCanon = @("memory", "kilo_local_recall", "kilo_memory_recall", "kilo_memory_store", "background_process")

# banned literals in canon bodies
$BannedBodyPatterns = @(
    "@file",
    "Read tool",
    "Task tool",
    "Agent tool",
    "subagent tool",
    "AskUserQuestion",
    "kilo_local_recall",
    "kilo_memory_",
    "background_process",
    "~/.config/kilo/refs",
    "../refs/",
    "kilo.jsonc",
    ".kilo/plans/"
)

# name stop-list: kwf() merges built-in kilo agents' permission presets after user
# ones, so they cannot be overridden via config. ask/code/debug/explore are legit
# live overrides of built-ins and are not on the list.
$NameStopList = @("architect", "plan")

$Roles = @("subagent", "primary", "both")
$AllowedPlaceholders = @("{{TOOL_DELEGATE}}", "{{TOOL_ASK_USER}}")

# neutral tools -> single claude allowed-tools name for commands.
# separate table (not $ToolMap): claude command frontmatter takes single names and
# shell maps to Bash only. key order = emission order.
$CommandToolMap = [ordered]@{
    "shell"     = "Bash"
    "read"      = "Read"
    "grep"      = "Grep"
    "glob"      = "Glob"
    "edit"      = "Edit"
    "write"     = "Write"
    "webfetch"  = "WebFetch"
    "websearch" = "WebSearch"
}

# ---------------------------------------------------------------- helpers
function Write-Utf8NoBom([string]$Path, [string]$Content) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8)
}

function Read-Utf8([string]$Path) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::ReadAllText($Path, $utf8)
}

# pack version for the kilo plugin package.json (claude plugin.json syncs below)
$PackVersion = "0.0.0"
if (Test-Path -LiteralPath $PackageJsonPath) {
    $PackVersion = [string](Read-Utf8 $PackageJsonPath | ConvertFrom-Json).version
    if ([string]::IsNullOrEmpty($PackVersion)) { $PackVersion = "0.0.0" }
}

function ConvertTo-Lf([string]$s) { return ($s -replace "`r`n", "`n") }

function YamlQuote([string]$s) {
    $escaped = $s -replace '\\', '\\\\' -replace '"', '\"'
    return '"' + $escaped + '"'
}

function Parse-FlowList([string]$value) {
    # [a, "b c", d] -> @("a", "b c", "d")
    $inner = $value.Trim()
    if (-not ($inner.StartsWith("[") -and $inner.EndsWith("]"))) { return $null }
    $inner = $inner.Substring(1, $inner.Length - 2).Trim()
    if ($inner -eq "") { return @() }
    $items = New-Object System.Collections.Generic.List[string]
    $splitPattern = ',(?=(?:[^"]*"[^"]*")*[^"]*$)'
    foreach ($raw in ($inner -split $splitPattern)) {
        $t = $raw.Trim().Trim('"')
        if ($t -ne "") { $items.Add($t) }
    }
    return $items.ToArray()
}

function Remove-HarnessMarkers([string]$text) {
    # strips the markers themselves, keeping the content of own-side sections
    $re = '(?m)^<!-- BEGIN (claude-only|kilo-only|pi-only) -->\r?\n'
    return (($text -replace $re, '') -replace '(?m)^<!-- END (claude-only|kilo-only|pi-only) -->\r?\n?', '')
}

function Cut-HarnessSections([string]$rawBody, [string]$harness) {
    # claude-only sections stay in claude and are cut elsewhere; kilo-only and
    # pi-only likewise. used by both the validator and the generator; no substitutions.
    $others = @("claude", "kilo", "pi") | Where-Object { $_ -ne $harness }
    $body = $rawBody
    foreach ($o in $others) {
        $body = [regex]::Replace($body, "(?s)<!-- BEGIN $o-only -->.*?<!-- END $o-only -->\r?\n?", '')
    }
    return (Remove-HarnessMarkers $body)
}

function Get-HarnessBody([string]$rawBody, [string]$harness) {
    # emission body: cut foreign sections, substitute neutral placeholders.
    # {{TOOL_DELEGATE}}: kilo -> task, claude -> Agent, pi -> subagent
    # (nicobailon/pi-subagents; с 0.76 тул называется subagent, у Claude Code — Agent).
    # {{TOOL_ASK_USER}}: kilo -> question, claude -> AskUserQuestion,
    # pi -> ask_user_question (both support up to 4 questions per call).
    $body = Cut-HarnessSections $rawBody $harness
    $delegate = switch ($harness) { "kilo" { "task" } "pi" { "subagent" } default { "Agent" } }
    $askUser  = switch ($harness) { "claude" { "AskUserQuestion" } "pi" { "ask_user_question" } default { "question" } }
    return $body.Replace("{{TOOL_DELEGATE}}", $delegate).Replace("{{TOOL_ASK_USER}}", $askUser)
}

function Parse-Frontmatter([string]$text, [string]$fileName) {
    # returns @{ map = ordered hashtable; body = string }; throws on parse error.
    $text = ConvertTo-Lf $text
    if ($text.StartsWith([char]0xFEFF)) { $text = $text.Substring(1) }
    if (-not $text.StartsWith("---`n")) {
        throw "validation 1 [$fileName]: frontmatter not found (file must start with '---')."
    }
    $endIdx = $text.IndexOf("`n---`n", 4)
    if ($endIdx -lt 0) {
        throw "validation 1 [$fileName]: closing '---' of frontmatter not found."
    }
    $fmText = $text.Substring(4, $endIdx - 4)
    $body = $text.Substring($endIdx + 5)
    $map = [ordered]@{}
    $lastKey = $null
    foreach ($line in ($fmText -split "`n")) {
        if ($line -match '^\s+#') { continue }
        if ($line -match '^([A-Za-z_][A-Za-z0-9_]*):\s*(.*)$') {
            $key = $Matches[1]; $val = $Matches[2].Trim()
            $map[$key] = $val
            $lastKey = $key
        }
        elseif ($line -match '^\s+-\s+(.*)$' -and $lastKey) {
            # block-style list item -> merge into flow-style
            $item = $Matches[1].Trim().Trim('"')
            $existing = $map[$lastKey]
            if ($existing -is [string] -and $existing -match '^\[.*\]$') {
                $arr = @(Parse-FlowList $existing)
                $arr += $item
                $map[$lastKey] = "[" + (($arr | ForEach-Object { '"' + $_ + '"' }) -join ", ") + "]"
            }
            else { $map[$lastKey] = "[" + '"' + $item + '"' + "]" }
        }
        elseif ($line.Trim() -ne "") {
            throw "validation 1 [$fileName]: unrecognized frontmatter line: '$line'"
        }
    }
    return @{ map = $map; body = $body }
}

# ---------------------------------------------------------------- collect canon
$canonFiles = @(Get-ChildItem -LiteralPath $CanonDir -Filter "*.md" -File | Sort-Object Name)
if ($canonFiles.Count -eq 0) { throw "canon/ is empty: no *.md files in $CanonDir" }

# baseline is required for the laziness invariant
if (-not (Test-Path -LiteralPath $BaselinePath)) {
    throw "canon/baseline.json not found — laziness invariant unverifiable. Commit a baseline at canonization time."
}
$baseline = Read-Utf8 $BaselinePath | ConvertFrom-Json
$baselineTable = @{}
foreach ($prop in $baseline.PSObject.Properties) { $baselineTable[$prop.Name] = [int]$prop.Value }

$skillsAvailable = @()
if (Test-Path -LiteralPath $SkillsDir) {
    $skillsAvailable = @(Get-ChildItem -LiteralPath $SkillsDir -Directory | ForEach-Object { $_.Name })
}

$agents = New-Object System.Collections.Generic.List[object]
$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

foreach ($file in $canonFiles) {
    $fileName = $file.Name
    try {
        $parsed = Parse-Frontmatter (Read-Utf8 $file.FullName) $fileName
    }
    catch {
        $errors.Add($_.Message); continue
    }
    $fm = $parsed.map
    $body = $parsed.body

    # ---------- validation 1: required fields, uniqueness, file name
    $name = ([string]$fm["name"])
    $role = ([string]$fm["role"])
    if ([string]::IsNullOrWhiteSpace($name)) { $errors.Add("validation 1 [$fileName]: missing name."); continue }
    if ([string]::IsNullOrWhiteSpace($role)) { $errors.Add("validation 1 [$fileName]: missing role."); continue }
    if ($name -notmatch '^[a-z][a-z0-9-]*$') { $errors.Add("validation 1 [$fileName]: name '$name' is not kebab-case.") }
    if ($NameStopList -contains $name) { $errors.Add("validation 1 [$fileName]: name '$name' is on the stop-list (collides with built-in kilo agents).") }
    $baseName = [IO.Path]::GetFileNameWithoutExtension($fileName)
    if ($baseName -ne $name) { $errors.Add("validation 1 [$fileName]: file name '$baseName' != name '$name'.") }
    if ($Roles -notcontains $role) { $errors.Add("validation 1 [$fileName]: role '$role' not in ($($Roles -join ', ')).") }
    $desc = ([string]$fm["description"])
    if ([string]::IsNullOrWhiteSpace($desc)) { $errors.Add("validation 1 [$fileName]: missing description.") }

    $dup = $agents | Where-Object { $_.name -eq $name }
    if ($dup) { $errors.Add("validation 1: duplicate name '$name' ($($dup.file) and $fileName).") }

    # ---------- known/unknown keys
    $knownKeys = @("name", "role", "description", "steps", "model", "tools", "shell", "subagents", "skills", "editPaths", "defaultAgent")
    foreach ($k in $fm.Keys) {
        if ($knownKeys -notcontains $k) { $errors.Add("validation 1 [$fileName]: unknown frontmatter key '$k'.") }
    }

    # ---------- tools
    $tools = @()
    if ($fm.Contains("tools")) {
        $tools = @(Parse-FlowList ([string]$fm["tools"]))
        if ($null -eq $tools) { $errors.Add("validation 2 [$fileName]: tools is not a flow-list.") ; $tools = @() }
    }
    # tools: absent (or empty) = full access — the deny-list policy keeps an explicit
    # tools: only for read-only agents. An explicitly empty list is still a mistake.
    if ($tools.Count -eq 0 -and $fm.Contains("tools")) { $errors.Add("validation 2 [$fileName]: tools is empty — omit the key for full access.") }
    foreach ($t in $tools) {
        if (-not $ToolMap.Contains($t)) { $errors.Add("validation 2 [$fileName]: unknown tool '$t'.") }
        elseif ($ToolMap[$t] -eq "__FORBIDDEN__") { $errors.Add("validation 2 [$fileName]: tool '$t' is forbidden in canon.") }
    }

    # ---------- shell
    $shell = @()
    if ($fm.Contains("shell")) {
        $shell = @(Parse-FlowList ([string]$fm["shell"]))
        if ($null -eq $shell) { $errors.Add("validation 2 [$fileName]: shell is not a flow-list."); $shell = @() }
    }
    $hasShellTool = ($tools -contains "shell")
    if ($hasShellTool -and $shell.Count -eq 0) { $errors.Add("validation 2 [$fileName]: 'shell' in tools but the shell list is empty.") }
    if (-not $hasShellTool -and $shell.Count -gt 0 -and $tools.Count -gt 0) { $errors.Add("validation 2 [$fileName]: shell set but 'shell' not in tools.") }
    if (($shell -contains "*") -and $shell.Count -gt 1) {
        $errors.Add("validation 2 [$fileName]: glob '*' is only allowed as the single shell entry.")
    }

    # ---------- model
    $model = ([string]$fm["model"])
    if (-not [string]::IsNullOrWhiteSpace($model) -and -not $ModelMap.ContainsKey($model)) {
        $errors.Add("validation 2 [$fileName]: model '$model' is not in the mapping table.")
    }

    # ---------- defaultAgent (pi): startup-agent flag; at most one in canon
    $defaultAgent = $false
    if ($fm.Contains("defaultAgent")) {
        $daRaw = ([string]$fm["defaultAgent"]).Trim().ToLowerInvariant()
        if ($daRaw -ne "true" -and $daRaw -ne "false") {
            $errors.Add("validation 2 [$fileName]: defaultAgent must be true/false.")
        }
        $defaultAgent = ($daRaw -eq "true")
    }

    # ---------- steps
    $steps = $null
    if ($fm.Contains("steps")) {
        $stepsRaw = ([string]$fm["steps"])
        if ($stepsRaw -notmatch '^\d+$') { $errors.Add("validation 2 [$fileName]: steps '$stepsRaw' is not a number.") }
        else { $steps = [int]$stepsRaw }
    }

    # ---------- subagents
    $subagents = @()
    if ($fm.Contains("subagents")) {
        $subagents = @(Parse-FlowList ([string]$fm["subagents"]))
        if ($null -eq $subagents) { $errors.Add("validation 2 [$fileName]: subagents is not a flow-list."); $subagents = @() }
    }
    if ($subagents.Count -gt 0 -and $role -ne "primary") {
        $errors.Add("validation 2 [$fileName]: subagents allowed only for role: primary (current role: $role).")
    }
    if ($role -eq "primary" -and $subagents.Count -eq 0) {
        $warnings.Add("[$fileName]: primary without subagents — the agent cannot delegate.")
    }

    # ---------- skills
    $skills = @()
    if ($fm.Contains("skills")) {
        $skills = @(Parse-FlowList ([string]$fm["skills"]))
        if ($null -eq $skills) { $errors.Add("validation 4 [$fileName]: skills is not a flow-list."); $skills = @() }
    }
    foreach ($s in $skills) {
        if ($skillsAvailable -notcontains $s) {
            $errors.Add("validation 4 [$fileName]: skill '$s' not found (skills/$s/SKILL.md missing).")
        }
    }
    if ($skills.Count -gt 0 -and $tools.Count -gt 0 -and -not ($tools -contains "skills")) {
        $errors.Add("validation 2 [$fileName]: skills set but the 'skills' tool is not in tools.")
    }

    # ---------- editPaths: scoped write paths; inexpressible in claude, covered by soft body rules
    $editPaths = @()
    if ($fm.Contains("editPaths")) {
        $editPaths = @(Parse-FlowList ([string]$fm["editPaths"]))
        if ($null -eq $editPaths) { $errors.Add("validation 2 [$fileName]: editPaths is not a flow-list."); $editPaths = @() }
        if ($editPaths.Count -gt 0 -and $tools.Count -gt 0 -and -not (($tools -contains "edit") -or ($tools -contains "write"))) {
            $errors.Add("validation 2 [$fileName]: editPaths set but edit/write not in tools.")
        }
    }

    # ---------- validation 3: ask_user forbidden for subagents
    if ($role -eq "subagent" -and ($tools -contains "ask_user")) {
        $errors.Add("validation 3 [$fileName]: subagent cannot declare ask_user (hard-unavailable in Claude).")
    }

    # ---------- delegate/ask_user placeholders by role
    if ($role -ne "primary") {
        if ($body -like "*{{TOOL_DELEGATE}}*") { $errors.Add("[$fileName]: {{TOOL_DELEGATE}} in body of role '$role' — delegation is primary-only (kilo task: deny).") }
    }
    if ($role -eq "subagent" -and $body -like "*{{TOOL_ASK_USER}}*") {
        $errors.Add("validation 3 [$fileName]: {{TOOL_ASK_USER}} in a subagent body is forbidden.")
    }

    # ---------- validation 5: banned literals and placeholders
    # checked on harness bodies (after cutting conditional sections): each side's
    # actual text is validated; placeholders are checked before substitution.
    foreach ($harnessName in @("kilo", "claude", "pi")) {
        $harnessBody = Cut-HarnessSections $body $harnessName
        foreach ($pat in $BannedBodyPatterns) {
            if ($harnessBody -like "*$pat*") { $errors.Add("validation 5 [$fileName/$harnessName]: body contains banned literal '$pat'.") }
        }
        foreach ($fw in $ForbiddenInCanon) {
            if ($harnessBody -like "*$fw*") { $errors.Add("validation 5 [$fileName/$harnessName]: body contains kilo-exclusive '$fw' (forbidden in canon).") }
        }
        if ($harnessBody -match '(?<!solution-)(?<![\w-])architect(?![\w-])') {
            $errors.Add("validation 5 [$fileName/$harnessName]: body contains the name 'architect' outside 'solution-architect' (name stop-list).")
        }
    }
    $placeholderMatches = [regex]::Matches($body, '\{\{[A-Z_]+\}\}')
    foreach ($m in $placeholderMatches) {
        if ($AllowedPlaceholders -notcontains $m.Value) {
            $errors.Add("validation 5 [$fileName]: unknown placeholder $($m.Value).")
        }
    }

    # ---------- validation 6: baseline
    $bodyLen = $body.Length
    if (-not $baselineTable.ContainsKey($name)) {
        $errors.Add("validation 6 [$fileName]: no canon/baseline.json entry for '$name'.")
    }
    elseif ($bodyLen -gt $baselineTable[$name]) {
        $errors.Add("validation 6 [$fileName]: body grew ($bodyLen > baseline $($baselineTable[$name])). Laziness invariant violated; raise the baseline in the same MR with justification.")
    }

    $agents.Add([pscustomobject]@{
        name = $name; role = $role; file = $fileName; desc = $desc
        steps = $steps; model = $model; defaultAgent = $defaultAgent
        tools = $tools; shell = $shell; subagents = $subagents; skills = $skills
        editPaths = $editPaths
        body = $body; bodyLen = $bodyLen
    })
}

# ---------- cross-check subagents: targets must exist in canon
$allNames = @($agents | ForEach-Object { $_.name })
foreach ($a in $agents) {
    foreach ($s in $a.subagents) {
        if ($allNames -notcontains $s) {
            $errors.Add("validation 2 [$($a.file): subagents]: target '$s' does not exist in canon/.")
        }
    }
}

# ---------- cross-check defaultAgent: exactly one pi startup agent
$defaults = @($agents | Where-Object { $_.defaultAgent } | ForEach-Object { $_.file })
if ($defaults.Count -gt 1) {
    $errors.Add("validation 2: defaultAgent set on multiple agents: $($defaults -join ', '). Exactly one allowed.")
}

# ---------------------------------------------------------------- collect canon commands
$commands = New-Object System.Collections.Generic.List[object]
$cmdFiles = @()
if (Test-Path -LiteralPath $CanonCmdDir) {
    $cmdFiles = @(Get-ChildItem -LiteralPath $CanonCmdDir -Filter "*.md" -File | Sort-Object Name)
}

foreach ($file in $cmdFiles) {
    $fileName = $file.Name
    try {
        $parsed = Parse-Frontmatter (Read-Utf8 $file.FullName) $fileName
    }
    catch {
        $errors.Add($_.Message); continue
    }
    $fm = $parsed.map
    $body = $parsed.body

    # ---------- C1: description, name, uniqueness, known keys
    $baseName = [IO.Path]::GetFileNameWithoutExtension($fileName)
    if ($baseName -notmatch '^[a-z][a-z0-9-]*$') { $errors.Add("C1 [$fileName]: name '$baseName' is not kebab-case.") }
    $dup = $commands | Where-Object { $_.name -eq $baseName }
    if ($dup) { $errors.Add("C1: duplicate command name '$baseName' ($($dup.file) and $fileName).") }
    $cmdDupAgent = $agents | Where-Object { $_.name -eq $baseName }
    if ($cmdDupAgent) { $warnings.Add("[$fileName]: command name '$baseName' matches an agent name ($($cmdDupAgent.file)) — separate namespaces, but check readability.") }
    $cmdDesc = ([string]$fm["description"])
    if ([string]::IsNullOrWhiteSpace($cmdDesc)) { $errors.Add("C1 [$fileName]: missing description.") }
    $knownCmdKeys = @("description", "allowedTools", "argumentHint")
    foreach ($k in $fm.Keys) {
        if ($knownCmdKeys -notcontains $k) { $errors.Add("C1 [$fileName]: unknown frontmatter key '$k'.") }
    }

    # ---------- C2: allowedTools
    $allowedTools = @()
    if ($fm.Contains("allowedTools")) {
        $allowedTools = @(Parse-FlowList ([string]$fm["allowedTools"]))
        if ($null -eq $allowedTools) { $errors.Add("C2 [$fileName]: allowedTools is not a flow-list."); $allowedTools = @() }
    }
    foreach ($t in $allowedTools) {
        if (-not $CommandToolMap.Contains($t)) { $errors.Add("C2 [$fileName]: unknown tool '$t' in allowedTools.") }
    }

    # ---------- C5: argumentHint (autocomplete hint in pi / claude)
    $argumentHint = $null
    if ($fm.Contains("argumentHint")) {
        $argumentHint = ([string]$fm["argumentHint"]).Trim()
        if ([string]::IsNullOrWhiteSpace($argumentHint)) { $errors.Add("C5 [$fileName]: argumentHint is empty."); $argumentHint = $null }
        if ($null -ne $argumentHint) {
            $piBody = Cut-HarnessSections $body "pi"
            if ($piBody -notmatch '\$(ARGUMENTS|@|[0-9])') {
                $errors.Add("C5 [$fileName]: argumentHint set but the body has no argument placeholders (`$ARGUMENTS, `$@, `$1...).")
                $argumentHint = $null
            }
        }
    }

    # ---------- C3: conditional sections — pairs, no nesting, markers on their own lines
    $tokens = [regex]::Matches($body, '<!--\s*(BEGIN|END)\s+(claude-only|kilo-only|pi-only)\s*-->')
    $loose = [regex]::Matches($body, '(?m)^[ \t]*<!--\s*(BEGIN|END)\s+(claude-only|kilo-only|pi-only)\s*-->[ \t]*\r?$')
    if ($tokens.Count -ne $loose.Count) {
        $errors.Add("C3 [$fileName]: conditional section markers must occupy their own line.")
    }
    $stack = New-Object System.Collections.Generic.List[string]
    $malformed = $false
    foreach ($tk in $tokens) {
        $kind = $tk.Groups[1].Value; $side = $tk.Groups[2].Value
        if ($kind -eq "BEGIN") { $stack.Add($side) }
        elseif ($stack.Count -gt 0 -and $stack[$stack.Count - 1] -eq $side) { $stack.RemoveAt($stack.Count - 1) }
        else { $errors.Add("C3 [$fileName]: malformed conditional section nesting/order."); $malformed = $true; break }
    }
    if (-not $malformed -and $stack.Count -gt 0) { $errors.Add("C3 [$fileName]: unclosed conditional section ($($stack -join ', ')).") }
    foreach ($m in [regex]::Matches($body, '\{\{[A-Z_]+\}\}')) {
        if ($AllowedPlaceholders -notcontains $m.Value) { $errors.Add("C3 [$fileName]: unknown placeholder $($m.Value).") }
    }

    # ---------- C4: kilo-exclusives in bodies (on harness bodies, like agents)
    foreach ($harnessName in @("kilo", "claude", "pi")) {
        $harnessBody = Cut-HarnessSections $body $harnessName
        foreach ($fw in $ForbiddenInCanon) {
            if ($harnessBody -like "*$fw*") { $errors.Add("C4 [$fileName/$harnessName]: body contains kilo-exclusive '$fw' (forbidden in canon).") }
        }
    }

    $commands.Add([pscustomobject]@{
        name = $baseName; file = $fileName; desc = $cmdDesc
        allowedTools = $allowedTools; argumentHint = $argumentHint; body = $body
    })
}

if ($errors.Count -gt 0) {
    Write-Host "GENERATION ABORTED — validation errors:" -ForegroundColor Red
    foreach ($e in $errors) { Write-Host "  - $e" -ForegroundColor Red }
    exit 1
}
foreach ($w in $warnings) { Write-Host "  [warn] $w" -ForegroundColor Yellow }

# ---------------------------------------------------------------- generators
# kilo permission map as an ordered (key, value) PAIR list — the single semantic
# source for BOTH artifacts: ConvertTo-KiloAgent serializes it to YAML (md,
# byte-exact legacy format) and the kilo-plugin agents.json embeds it verbatim.
# NOT a hashtable: PowerShell dictionaries are case-insensitive and tester's
# editPaths hold keys differing only by case (**/*Tests*/** vs **/*tests*/**) —
# both must survive md and JSON. value = scalar string OR a nested pair list.
# Emission order is fixed: task, edit, bash, webfetch/websearch, skill, MCP allows.
# Kilo permission semantics (first-match over the merged preset chain) require
# deny entries before allow entries inside every map — do not reorder.
function Get-KiloPermissionObject($a) {
    $p = New-Object System.Collections.Generic.List[object]

    # task
    if ($a.role -eq "primary") {
        $t = New-Object System.Collections.Generic.List[object]
        $t.Add(@{ key = "*"; value = "deny" })
        foreach ($s in $a.subagents) { $t.Add(@{ key = $s; value = "allow" }) }
        $p.Add(@{ key = "task"; value = $t })
    } else {
        $p.Add(@{ key = "task"; value = "deny" })
    }

    # edit: scoped map from the editPaths canon key, else allow/deny from tools
    $editPaths = @($a.editPaths)
    if ($editPaths.Count -gt 0) {
        $e = New-Object System.Collections.Generic.List[object]
        $e.Add(@{ key = "*"; value = "deny" })
        foreach ($x in $editPaths) { $e.Add(@{ key = $x; value = "allow" }) }
        $p.Add(@{ key = "edit"; value = $e })
    }
    elseif (($a.tools.Count -eq 0) -or ($a.tools -contains "edit") -or ($a.tools -contains "write")) {
        $p.Add(@{ key = "edit"; value = "allow" })
    }
    else {
        $p.Add(@{ key = "edit"; value = "deny" })
    }

    # bash: deny first, allow last; trailing deny is forbidden
    if ($a.shell.Count -gt 0) {
        if ($a.shell.Count -eq 1 -and $a.shell[0] -eq "*") {
            $b = New-Object System.Collections.Generic.List[object]
            $b.Add(@{ key = "*"; value = "allow" })
            $p.Add(@{ key = "bash"; value = $b })
        } else {
            $b = New-Object System.Collections.Generic.List[object]
            $b.Add(@{ key = "*"; value = "deny" })
            foreach ($g in $a.shell) { $b.Add(@{ key = $g; value = "allow" }) }
            $p.Add(@{ key = "bash"; value = $b })
        }
    } else {
        $p.Add(@{ key = "bash"; value = "deny" })
    }

    # webfetch/websearch: both in tools -> omit (kilo default = allow); partial case -> allow present + deny absent
    $wf = ($a.tools -contains "webfetch"); $ws = ($a.tools -contains "websearch")
    if ($wf -and -not $ws) { $p.Add(@{ key = "webfetch"; value = "allow" }); $p.Add(@{ key = "websearch"; value = "deny" }) }
    elseif ($ws -and -not $wf) { $p.Add(@{ key = "webfetch"; value = "deny" }); $p.Add(@{ key = "websearch"; value = "allow" }) }

    # skill: per-skill allows (matches the permission.skill behavior of current files)
    if (($a.skills.Count -gt 0) -and (($a.tools.Count -eq 0) -or ($a.tools -contains "skills"))) {
        $sk = New-Object System.Collections.Generic.List[object]
        foreach ($s in $a.skills) { $sk.Add(@{ key = $s; value = "allow" }) }
        $p.Add(@{ key = "skill"; value = $sk })
    }

    # MCP servers: blanket allow for EVERY agent, allow-last (invariant "deny
    # first, allow last"). Without an explicit key all-deny subagents (ask,
    # explore) lose the session MCP tools entirely (verified live 2026-10-28,
    # plan wiki-mcp-migration). Kilo names MCP tools "<server>_<tool>" and
    # supports globs in permission keys. Caveat: fallthrough mechanics are
    # undocumented upstream — when adding a third MCP server to the pack,
    # re-verify visibility for all-deny subagents.
    $p.Add(@{ key = "microsoft-learn_*"; value = "allow" })
    $p.Add(@{ key = "abdt-mcp_*"; value = "allow" })

    return $p
}

# byte-exact serialization of Get-KiloPermissionObject to the legacy md format.
# Quoting quirks are deliberate (they predate the plugin artifact): the task map
# carries a quoted "*" key with raw keys/values, every other map is double-quoted
# via YamlQuote, scalars carry quoted values.
function ConvertFrom-KiloPermissionYaml($pairs) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($entry in $pairs) {
        $key = $entry.key
        $val = $entry.value
        if ($val -is [string]) {
            [void]$sb.Append("  $key`: `"$val`"`n")
        } else {
            [void]$sb.Append("  $key`:`n")
            foreach ($child in $val) {
                $k = $child.key
                $v = $child.value
                if ($key -eq "task") {
                    $kText = if ($k -eq "*") { "`"*`"" } else { $k }
                    [void]$sb.Append("    $kText`: $v`n")
                } else {
                    [void]$sb.Append("    $(YamlQuote $k): `"$v`"`n")
                }
            }
        }
    }
    return $sb.ToString()
}

# RFC 8259 string escaping for the hand-rolled plugin JSON writers. ConvertTo-Json
# is not used for agents/commands.json: it routes dictionaries through PowerShell's
# case-insensitive key tables, which would collapse tester's case-variant editPaths
# globs. Non-ASCII passes through (file is written UTF-8 no BOM).
function ConvertTo-JsonEscaped([string]$s) {
    $escaped = $s.Replace('\', '\\').Replace('"', '\"').Replace("`b", '\b').Replace("`f", '\f').Replace("`n", '\n').Replace("`r", '\r').Replace("`t", '\t')
    return '"' + $escaped + '"'
}

# permission pair list -> JSON object block. Keys at $indent+2, closing "}" at
# $indent; nested maps get $indent+2. Case-variant keys preserved 1:1.
function ConvertTo-KiloPermissionJson($pairs, [int]$indent) {
    $pad = " " * $indent
    $padIn = " " * ($indent + 2)
    $out = New-Object System.Text.StringBuilder
    [void]$out.Append("{`n")
    $i = 0
    foreach ($entry in $pairs) {
        $comma = ""
        if ($i -lt ($pairs.Count - 1)) { $comma = "," }
        if ($entry.value -is [string]) {
            [void]$out.Append("$padIn$(ConvertTo-JsonEscaped ([string]$entry.key)): $(ConvertTo-JsonEscaped $entry.value)$comma`n")
        } else {
            [void]$out.Append("$padIn$(ConvertTo-JsonEscaped ([string]$entry.key)): ")
            [void]$out.Append((ConvertTo-KiloPermissionJson $entry.value ($indent + 2)))
            [void]$out.Append("$comma`n")
        }
        $i++
    }
    [void]$out.Append("$pad}")
    return $out.ToString()
}

function ConvertTo-KiloAgentsJson($agentEntries) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("[`n")
    $ai = 0
    foreach ($a in $agentEntries) {
        $comma = ""
        if ($ai -lt ($agentEntries.Count - 1)) { $comma = "," }
        [void]$sb.Append("  {`n")
        [void]$sb.Append("    `"name`": $(ConvertTo-JsonEscaped ([string]$a["name"])),`n")
        [void]$sb.Append("    `"description`": $(ConvertTo-JsonEscaped ([string]$a["description"])),`n")
        [void]$sb.Append("    `"mode`": $(ConvertTo-JsonEscaped ([string]$a["mode"])),`n")
        if ($null -ne $a["steps"]) { [void]$sb.Append("    `"steps`": $($a["steps"]),`n") }
        if (-not [string]::IsNullOrEmpty($a["model"])) { [void]$sb.Append("    `"model`": $(ConvertTo-JsonEscaped ([string]$a["model"])),`n") }
        [void]$sb.Append("    `"permission`": ")
        [void]$sb.Append((ConvertTo-KiloPermissionJson $a["permission"] 4))
        [void]$sb.Append(",`n")
        [void]$sb.Append("    `"body`": $(ConvertTo-JsonEscaped ([string]$a["body"]))`n")
        [void]$sb.Append("  }$comma`n")
        $ai++
    }
    [void]$sb.Append("]`n")
    return $sb.ToString()
}

function ConvertTo-KiloCommandsJson($cmdEntries) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("[`n")
    $ci = 0
    foreach ($c in $cmdEntries) {
        $comma = ""
        if ($ci -lt ($cmdEntries.Count - 1)) { $comma = "," }
        [void]$sb.Append("  {`n")
        [void]$sb.Append("    `"name`": $(ConvertTo-JsonEscaped ([string]$c["name"])),`n")
        [void]$sb.Append("    `"description`": $(ConvertTo-JsonEscaped ([string]$c["description"])),`n")
        [void]$sb.Append("    `"template`": $(ConvertTo-JsonEscaped ([string]$c["template"]))`n")
        [void]$sb.Append("  }$comma`n")
        $ci++
    }
    [void]$sb.Append("]`n")
    return $sb.ToString()
}

function ConvertTo-KiloAgent($a) {
    $body = Get-HarnessBody $a.body "kilo"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("---`n")
    [void]$sb.Append("description: $($a.desc)`n")
    $mode = switch ($a.role) { "subagent" { "subagent" } "primary" { "primary" } "both" { "all" } }
    [void]$sb.Append("mode: $mode`n")
    if ($null -ne $a.steps) { [void]$sb.Append("steps: $($a.steps)`n") }
    if (-not [string]::IsNullOrEmpty($a.model)) { [void]$sb.Append("model: $($ModelMap[$a.model].kilo)`n") }

    # --- permission: fixed emission order; deny entries first, allow last (last-match-wins);
    # the structured object is shared with the kilo-plugin agents.json emission
    [void]$sb.Append("permission:`n")
    [void]$sb.Append((ConvertFrom-KiloPermissionYaml (Get-KiloPermissionObject $a)))
    [void]$sb.Append("---`n")
    [void]$sb.Append($body)
    return $sb.ToString()
}

function ConvertTo-ClaudeAgent($a) {
    $body = Get-HarnessBody $a.body "claude"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("---`n")
    [void]$sb.Append("name: $($a.name)`n")
    [void]$sb.Append("description: $($a.desc)`n")
    if (-not [string]::IsNullOrEmpty($a.model)) { [void]$sb.Append("model: $($ModelMap[$a.model].claude)`n") }
    if ($null -ne $a.steps) { [void]$sb.Append("maxTurns: $($a.steps)`n") }

    # tools: deterministic order of the $ToolMap table. Absent tools: = full access —
    # no tools: line (claude inherits all tools, incl. Task); restriction policy is
    # deny-list for read-only agents, which keep an explicit tools: allowlist.
    if ($a.tools.Count -gt 0) {
        $claudeTools = New-Object System.Collections.Generic.List[string]
        if ($a.role -eq "primary") {
            if ($a.subagents.Count -gt 0) {
                $claudeTools.Add("Agent(" + ($a.subagents -join ", ") + ")")
            } else {
                $claudeTools.Add("Agent")
            }
        }
        foreach ($t in $a.tools) {
            if (-not $ToolMap.Contains($t)) { continue }
            $mapped = $ToolMap[$t]
            if ($null -eq $mapped) {
                if ($t -eq "lsp") { Write-Host "  [warn] $($a.name): tool 'lsp' does not exist in claude — skipped." -ForegroundColor Yellow }
                continue
            }
            if ($t -eq "shell" -and $a.shell.Count -eq 0) { continue }
            if ($t -eq "delegate") { continue }  # handled above
            if ($t -eq "ask_user" -and $a.role -eq "subagent") { continue }  # guard; validation 3 already rejects this
            foreach ($c in $mapped) { if (-not $claudeTools.Contains($c)) { $claudeTools.Add($c) } }
        }
        [void]$sb.Append("tools: " + ($claudeTools -join ", ") + "`n")
    }
    [void]$sb.Append("---`n")
    [void]$sb.Append($body)
    return $sb.ToString()
}

function ConvertTo-KiloCommand($c) {
    # kilo: frontmatter is description-only (allowed-tools unsupported)
    $body = Cut-HarnessSections $c.body "kilo"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("---`n")
    [void]$sb.Append("description: $($c.desc)`n")
    [void]$sb.Append("---`n")
    [void]$sb.Append($body)
    return $sb.ToString()
}

function ConvertTo-ClaudeCommand($c) {
    # claude: description + allowed-tools + argument-hint; names in fixed $CommandToolMap order
    $body = Cut-HarnessSections $c.body "claude"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("---`n")
    [void]$sb.Append("description: $($c.desc)`n")
    if ($c.argumentHint) { [void]$sb.Append("argument-hint: $(ConvertTo-YamlQuoted $c.argumentHint)`n") }
    if ($c.allowedTools.Count -gt 0) {
        $mapped = @()
        foreach ($t in $c.allowedTools) { $mapped += $CommandToolMap[$t] }
        [void]$sb.Append("allowed-tools: " + (($mapped | Select-Object -Unique) -join ", ") + "`n")
    }
    [void]$sb.Append("---`n")
    [void]$sb.Append($body)
    return $sb.ToString()
}

# string values in pi/claude frontmatter: may contain ': ', '#', quotes etc. that
# break plain scalars — always emit double-quoted with \ and " escaped.
function ConvertTo-YamlQuoted([string]$value) {
    if ([string]::IsNullOrEmpty($value)) { return '""' }
    $escaped = $value.Replace('\', '\\').Replace('"', '\"')
    return '"' + $escaped + '"'
}

function ConvertTo-PiAgent($a) {
    # pi: autonomous agent (runner prompt). Claude-like format, but tools/model
    # are mapped to pi; delegate/claude-exclusives omitted, lsp maps to bare lsp_* names.
    $body = Get-HarnessBody $a.body "pi"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("---`n")
    [void]$sb.Append("name: $($a.name)`n")
    [void]$sb.Append("description: $(ConvertTo-YamlQuoted $a.desc)`n")
    # canon role: primary agents are picked via /agent, subagent is delegation-only
    [void]$sb.Append("role: $($a.role)`n")
    # nicobailon/pi-subagents: custom agents strip context files by default
    # (inheritProjectContext defaults to false; only builtin `delegate` opts in),
    # so children never saw AGENTS.md/CLAUDE.md. Pack policy: the global wiki
    # mandate and project rules are mandatory for EVERY agent — emit explicit
    # opt-in for both scopes (global ~/.pi/agent/AGENTS.md requires
    # inheritGlobalContext on top of inheritProjectContext). Same for skills:
    # inheritSkills defaults to false, children saw no skills catalog at all
    # (dangling SKILL pointers in bodies); pack policy — every child sees Pi's
    # discovered skills (gitlab, inspectcode, ...) — no per-agent skills: line
    # is emitted, so nothing narrows the catalog.
    [void]$sb.Append("inheritProjectContext: true`n")
    [void]$sb.Append("inheritGlobalContext: true`n")
    [void]$sb.Append("inheritSkills: true`n")
    if (-not [string]::IsNullOrEmpty($a.model)) { [void]$sb.Append("model: $($ModelMap[$a.model].pi)`n") }
    # pi-subagents reads max_turns (snake_case); camelCase maxTurns is silently ignored.
    if ($null -ne $a.steps) { [void]$sb.Append("max_turns: $($a.steps)`n") }
    if ($a.defaultAgent) { [void]$sb.Append("defaultAgent: true`n") }  # pi only: startup primary agent

    # tools: absent in canon = full access — no tools: line is emitted: pi-subagents
    # then hands the agent every built-in plus every loaded extension tool (incl.
    # mcp/mcpScript), and the ask_user bridge surfaces as an extension tool without
    # an explicit selector (an ext:-only tools: line would flip extension tools to
    # an opt-in allowlist and cut everything else). tools: present = allowlist
    # (read-only agents). Edge: tools: present but nothing maps in $PiToolMap →
    # also no line → full access; keep that in mind when adding neutral names.
    if ($a.tools.Count -gt 0) {
        # deterministic $PiToolMap order; a value is a string or array
        # (lsp -> six bare lsp_* names).
        $piTools = New-Object System.Collections.Generic.List[string]
        foreach ($t in $PiToolMap.Keys) {
            if (-not $a.tools.Contains($t)) { continue }
            $mapped = $PiToolMap[$t]
            if ($t -eq "shell" -and $a.shell.Count -eq 0) { continue }
            foreach ($m in @($mapped)) { if (-not $piTools.Contains($m)) { $piTools.Add($m) } }
        }
        # ask_user bridge retired with the nicobailon migration: children ask the
        # supervisor natively (contact_supervisor, intercomBridge "always");
        # primary sessions keep rpiv ask_user_question (direct, no injection).
        if ($piTools.Count -gt 0) { [void]$sb.Append("tools: " + ($piTools -join ", ") + "`n") }
    }

    # restrictions enforced at runtime by the agent-guard extension (Kilo parity:
    # permission.bash / permission.edit / task maps). Absent = unrestricted.
    if ($a.shell.Count -gt 0) { [void]$sb.Append("shell: [" + (($a.shell | ForEach-Object { YamlQuote $_ }) -join ", ") + "]`n") }
    if ($a.editPaths.Count -gt 0) { [void]$sb.Append("editPaths: [" + (($a.editPaths | ForEach-Object { YamlQuote $_ }) -join ", ") + "]`n") }
    if ($a.subagents.Count -gt 0) { [void]$sb.Append("subagents: [" + (($a.subagents | ForEach-Object { YamlQuote $_ }) -join ", ") + "]`n") }
    [void]$sb.Append("---`n")
    [void]$sb.Append($body)
    return $sb.ToString()
}

function ConvertTo-PiPrompt($c) {
    # pi: commands as prompt templates run by the current agent (like claude/kilo).
    # pi prompts format: description + body.
    $body = Cut-HarnessSections $c.body "pi"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("---`n")
    [void]$sb.Append("description: $(ConvertTo-YamlQuoted $c.desc)`n")
    if ($c.argumentHint) { [void]$sb.Append("argument-hint: $(ConvertTo-YamlQuoted $c.argumentHint)`n") }
    [void]$sb.Append("---`n")
    [void]$sb.Append($body)
    return $sb.ToString()
}

# validations 7/8 on emitted text (emission self-check)
function Test-Emitted([string]$claudeText, [string]$kiloText, [string]$name) {
    if ($claudeText -match '(?m)^skills:') {
        throw "validation 7 [$name]: claude output contains a skills: field (anti-eager)."
    }
    # kilo maps: the last entry of a map must not be the deny "*" (trailing deny)
    $kiloLines = $kiloText -split "`n"
    for ($i = 0; $i -lt $kiloLines.Count; $i++) {
        if ($kiloLines[$i] -match '^\s+(edit|bash):\s*$') {
            $j = $i + 1
            $lastVal = $null; $lastKey = $null
            while ($j -lt $kiloLines.Count -and $kiloLines[$j] -match '^\s{4,}(.+):\s*(.+)$') {
                $lastKey = $Matches[1].Trim('"'); $lastVal = $Matches[2].Trim('"').Trim()
                $j++
            }
            if ($null -ne $lastVal -and $lastKey -eq "*" -and $lastVal -eq "deny") {
                throw "validation 8 [$name]: trailing deny in map '$($kiloLines[$i].Trim())' (strips write tools from the subagent)."
            }
        }
    }
}

# ---------------------------------------------------------------- render to temp
$tmpRoot = Join-Path $DistDir (".gen-" + [System.IO.Path]::GetRandomFileName())
$tmpKilo = Join-Path $tmpRoot "kilo/agent"
$tmpClaude = Join-Path $tmpRoot "claude/agents"
$tmpKiloCmd = Join-Path $tmpRoot "kilo/command"
$tmpClaudeCmd = Join-Path $tmpRoot "claude/commands"
$tmpPiAgent = Join-Path $tmpRoot "pi/agents"
$tmpPiPrompt = Join-Path $tmpRoot "pi/prompts"
New-Item -ItemType Directory -Path $tmpKilo -Force | Out-Null
New-Item -ItemType Directory -Path $tmpClaude -Force | Out-Null
New-Item -ItemType Directory -Path $tmpKiloCmd -Force | Out-Null
New-Item -ItemType Directory -Path $tmpClaudeCmd -Force | Out-Null
New-Item -ItemType Directory -Path $tmpPiAgent -Force | Out-Null
New-Item -ItemType Directory -Path $tmpPiPrompt -Force | Out-Null

try {
    foreach ($a in $agents) {
        $kiloText = ConvertTo-KiloAgent $a
        $claudeText = ConvertTo-ClaudeAgent $a
        $piText = ConvertTo-PiAgent $a
        Test-Emitted $claudeText $kiloText $a.name
        Write-Utf8NoBom (Join-Path $tmpKilo "$($a.name).md") $kiloText
        Write-Utf8NoBom (Join-Path $tmpClaude "$($a.name).md") $claudeText
        Write-Utf8NoBom (Join-Path $tmpPiAgent "$($a.name).md") $piText
    }

    foreach ($c in $commands) {
        $kiloCmdText = ConvertTo-KiloCommand $c
        $claudeCmdText = ConvertTo-ClaudeCommand $c
        $piPromptText = ConvertTo-PiPrompt $c
        Write-Utf8NoBom (Join-Path $tmpKiloCmd "$($c.name).md") $kiloCmdText
        Write-Utf8NoBom (Join-Path $tmpClaudeCmd "$($c.name).md") $claudeCmdText
        Write-Utf8NoBom (Join-Path $tmpPiPrompt "$($c.name).md") $piPromptText
    }

    # atomic swap: everything generated and validated
    foreach ($target in @($KiloOut, $ClaudeOut, $KiloCmdOut, $ClaudeCmdOut, $PiAgentOut, $PiPromptOut)) {
        if (-not (Test-Path -LiteralPath $target)) { New-Item -ItemType Directory -Path $target -Force | Out-Null }
        Get-ChildItem -LiteralPath $target -Filter "*.md" -File -ErrorAction SilentlyContinue | Remove-Item -Force
    }
    foreach ($f in (Get-ChildItem -LiteralPath $tmpKilo -Filter "*.md" -File)) {
        Move-Item -LiteralPath $f.FullName -Destination (Join-Path $KiloOut $f.Name) -Force
    }
    foreach ($f in (Get-ChildItem -LiteralPath $tmpClaude -Filter "*.md" -File)) {
        Move-Item -LiteralPath $f.FullName -Destination (Join-Path $ClaudeOut $f.Name) -Force
    }
    foreach ($f in (Get-ChildItem -LiteralPath $tmpKiloCmd -Filter "*.md" -File)) {
        Move-Item -LiteralPath $f.FullName -Destination (Join-Path $KiloCmdOut $f.Name) -Force
    }
    foreach ($f in (Get-ChildItem -LiteralPath $tmpClaudeCmd -Filter "*.md" -File)) {
        Move-Item -LiteralPath $f.FullName -Destination (Join-Path $ClaudeCmdOut $f.Name) -Force
    }
    foreach ($f in (Get-ChildItem -LiteralPath $tmpPiAgent -Filter "*.md" -File)) {
        Move-Item -LiteralPath $f.FullName -Destination (Join-Path $PiAgentOut $f.Name) -Force
    }
    foreach ($f in (Get-ChildItem -LiteralPath $tmpPiPrompt -Filter "*.md" -File)) {
        Move-Item -LiteralPath $f.FullName -Destination (Join-Path $PiPromptOut $f.Name) -Force
    }

    # --- pi extensions: copied from the pi/extensions sources (static TS modules, not
    # canon-generated); full dir replacement keeps dist in sync with the sources ---
    $PiExtOutParent = Split-Path -Parent $PiExtOut
    if (-not (Test-Path -LiteralPath $PiExtOutParent)) { New-Item -ItemType Directory -Path $PiExtOutParent -Force | Out-Null }
    if (Test-Path -LiteralPath $PiExtOut) { Remove-Item -LiteralPath $PiExtOut -Recurse -Force }
    if (Test-Path -LiteralPath $PiExtSource) {
        New-Item -ItemType Directory -Path $PiExtOut -Force | Out-Null
        Get-ChildItem -LiteralPath $PiExtSource -Force | Copy-Item -Destination $PiExtOut -Recurse -Force
        # test files stay in the source tree only — dist ships runnable extensions
        Get-ChildItem -LiteralPath $PiExtOut -Recurse -File -Filter "*.test.ts" | Remove-Item -Force
        Write-Host "  pi-ext: $PiExtOut (copied from $PiExtSource)"
    }
    else {
        Write-Host "  [warn] pi-ext: source $PiExtSource not found — pi extensions not copied." -ForegroundColor Yellow
    }

    # --- claude-plugin manifest sync (.claude-plugin/plugin.json) ---
    # The plugin.json agents/commands lists must enumerate every dist/claude file
    # explicitly (the validator does not resolve globs) and the version follows
    # package.json. Done after validation, before the manifest; errors above
    # already aborted the run, so the lists reflect a validated state.
    if ((Test-Path -LiteralPath $PluginManifestPath) -and ($CanonDir -eq (Join-Path $packRoot "canon"))) {
        $pkgVersion = $null
        if (Test-Path -LiteralPath $PackageJsonPath) {
            $pkgVersion = [string](Read-Utf8 $PackageJsonPath | ConvertFrom-Json).version
        }
        $pluginJson = Read-Utf8 $PluginManifestPath | ConvertFrom-Json
        $claudeAgentPaths = @(Get-ChildItem -LiteralPath $ClaudeOut -Filter "*.md" -File | Sort-Object Name | ForEach-Object { "./dist/claude/agents/$($_.Name)" })
        $claudeCmdPaths = @(Get-ChildItem -LiteralPath $ClaudeCmdOut -Filter "*.md" -File | Sort-Object Name | ForEach-Object { "./dist/claude/commands/$($_.Name)" })
        $dirty = $false
        if (($pluginJson.agents -join "`n") -ne ($claudeAgentPaths -join "`n")) { $pluginJson.agents = $claudeAgentPaths; $dirty = $true }
        if (($pluginJson.commands -join "`n") -ne ($claudeCmdPaths -join "`n")) { $pluginJson.commands = $claudeCmdPaths; $dirty = $true }
        if ($pkgVersion -and [string]$pluginJson.version -ne $pkgVersion) { $pluginJson.version = $pkgVersion; $dirty = $true }
        if ($dirty) {
            # ConvertTo-Json joins lines with CRLF on Windows PowerShell; .gitattributes
            # normalizes to LF on commit, so write LF directly or the sha256 manifest
            # (hashed pre-normalization) fails in CI (checked-out LF blob).
            $pluginOut = ConvertTo-Lf (($pluginJson | ConvertTo-Json -Depth 10) + "`n")
            Write-Utf8NoBom $PluginManifestPath $pluginOut
            Write-Host "  plugin.json: agents/commands/version synced from dist + package.json"
        }
    }

    # --- kilo plugin: dist/kilo/plugin/agent-pack (thin loader + JSON artifacts) ---
    # Plugin delivery channel for Kilo (KILO-PLUGIN.md).
    # loader.ts is a static dependency-free source (kilo/plugin/loader.ts), copied
    # verbatim; package.json/agents.json/commands.json are emitted here from the
    # same validated canon records as the dist/kilo md artifacts (test-smoke.js
    # cross-checks the JSON against the md frontmatter). Full-dir replacement
    # keeps dist in sync with the sources.
    if (Test-Path -LiteralPath $KiloPluginSource) {
        if (Test-Path -LiteralPath $KiloPluginOut) { Remove-Item -LiteralPath $KiloPluginOut -Recurse -Force }
        New-Item -ItemType Directory -Path $KiloPluginOut -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $KiloPluginSource "loader.ts") -Destination (Join-Path $KiloPluginOut "loader.ts") -Force

        $agentEntries = New-Object System.Collections.Generic.List[object]
        foreach ($a in $agents) {
            $mode = switch ($a.role) { "subagent" { "subagent" } "primary" { "primary" } "both" { "all" } }
            $entry = [ordered]@{
                name = $a.name
                description = $a.desc
                mode = $mode
            }
            if ($null -ne $a.steps) { $entry["steps"] = $a.steps }
            if (-not [string]::IsNullOrEmpty($a.model)) { $entry["model"] = $ModelMap[$a.model].kilo }
            $entry["permission"] = Get-KiloPermissionObject $a
            $entry["body"] = (Get-HarnessBody $a.body "kilo")
            $agentEntries.Add($entry)
        }
        $cmdEntries = New-Object System.Collections.Generic.List[object]
        foreach ($c in $commands) {
            $cmdEntries.Add([ordered]@{
                name = $c.name
                description = $c.desc
                template = (Cut-HarnessSections $c.body "kilo")
            })
        }
        $kiloPkgJson = [ordered]@{
            name = "agent-pack"
            version = $PackVersion
            type = "module"
            private = $true
            description = "agent-pack plugin for Kilo: agents, commands, skills anchors"
            exports = [ordered]@{ "./server" = "./loader.ts" }
            engines = [ordered]@{ opencode = ">=1.0.0" }
        }
        Write-Utf8NoBom (Join-Path $KiloPluginOut "package.json") ((ConvertTo-Lf (($kiloPkgJson | ConvertTo-Json -Depth 10))) + "`n")
        # hand-rolled writers: ConvertTo-Json would collapse tester's case-variant
        # editPaths keys through PowerShell's case-insensitive dictionaries
        Write-Utf8NoBom (Join-Path $KiloPluginOut "agents.json") (ConvertTo-Lf (ConvertTo-KiloAgentsJson $agentEntries))
        Write-Utf8NoBom (Join-Path $KiloPluginOut "commands.json") (ConvertTo-Lf (ConvertTo-KiloCommandsJson $cmdEntries))
        Write-Host "  kilo-plugin: $KiloPluginOut (loader.ts copied from $KiloPluginSource)"
    }
    else {
        Write-Host "  [warn] kilo-plugin: source $KiloPluginSource/loader.ts not found — plugin artifacts not emitted." -ForegroundColor Yellow
    }

    # --- checksum manifest for CI (validated in a trusted alpine image, no pwsh) ---
    # covers canon (source), the generator itself, pi sources and dist (artifacts);
    # red CI build = dist hand-edited, sources changed without regeneration, or a partial commit.
    # written only at default paths: -CanonDir/-DistDir runs must not touch the repo manifest.
    if ($CanonDir -eq (Join-Path $packRoot "canon") -and $DistDir -eq (Join-Path $packRoot "dist")) {
        $entries = @(
            (Get-ChildItem -LiteralPath $CanonDir -Recurse -File)
            (Get-ChildItem -LiteralPath $DistDir -Recurse -File)
            (Get-Item -LiteralPath (Join-Path $scriptRoot "generate.ps1"))
            $(if (Test-Path -LiteralPath (Join-Path $packRoot "pi")) { (Get-ChildItem -LiteralPath (Join-Path $packRoot "pi") -Recurse -File) })
            $(if (Test-Path -LiteralPath (Join-Path $packRoot "kilo")) { (Get-ChildItem -LiteralPath (Join-Path $packRoot "kilo") -Recurse -File) })
            $(if (Test-Path -LiteralPath (Join-Path $packRoot "package.json")) { (Get-Item -LiteralPath (Join-Path $packRoot "package.json")) })
            $(if (Test-Path -LiteralPath $PluginManifestPath) { (Get-Item -LiteralPath $PluginManifestPath) })
            $(if (Test-Path -LiteralPath (Join-Path $packRoot ".claude-plugin/marketplace.json")) { (Get-Item -LiteralPath (Join-Path $packRoot ".claude-plugin/marketplace.json")) })
            $(if (Test-Path -LiteralPath (Join-Path $packRoot "templates/settings/claude-md.md")) { (Get-Item -LiteralPath (Join-Path $packRoot "templates/settings/claude-md.md")) })
        ) | Sort-Object FullName
        $lines = foreach ($f in $entries) {
            $rel = [System.IO.Path]::GetRelativePath($packRoot, $f.FullName) -replace '\\', '/'
            $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            "{0}  {1}" -f $hash, $rel
        }
        Write-Utf8NoBom (Join-Path $packRoot "dist-manifest.sha256") (($lines -join "`n") + "`n")
        Write-Host "  manifest: dist-manifest.sha256 updated"
    }

    Write-Host "OK: generated $($agents.Count) agents and $($commands.Count) commands:"
    foreach ($a in $agents) {
        Write-Host ("  {0,-22} role={1,-9} body={2,6} chars (baseline ok)" -f $a.name, $a.role, $a.bodyLen)
    }
    foreach ($c in $commands) {
        $at = if ($c.allowedTools.Count -gt 0) { ($c.allowedTools -join ',') } else { '-' }
        $ah = if ($c.argumentHint) { $c.argumentHint } else { '-' }
        Write-Host ("  cmd:{0,-16} allowedTools={1,-36} hint={2}" -f $c.name, $at, $ah)
    }
    Write-Host "  Kilo : $KiloOut + $KiloCmdOut"
    Write-Host "  Kilo plugin: $KiloPluginOut"
    Write-Host "  Claude: $ClaudeOut + $ClaudeCmdOut"
    Write-Host "  pi   : $PiAgentOut + $PiPromptOut"
}
finally {
    if (Test-Path -LiteralPath $tmpRoot) { Remove-Item -LiteralPath $tmpRoot -Recurse -Force }
}
