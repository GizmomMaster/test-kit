---
name: dotnet-inspectcode
description: >
  Диагностика/инспекции C#-кода без IDE: JetBrains/Rider-слой через
  `jb inspectcode` (headless — те же инспекции, что в Rider). Использовать,
  когда пользователь просит «проверить код», «провести диагностику (файла
  или кода)», «прогони инспекции», «JetBrains/Rider-диагностику» — или
  англ. аналоги: run diagnostics, check code quality, JetBrains analysis,
  inspectcode, weak warnings; либо когда запрос диагностики делегирован
  tester/coder, или нужны находки уровня IDE поверх `dotnet build`
  (redundancies, style — невидимы для компилятора и Roslyn-only LSP).
  Пара к lsp-диагностике (lsp_diagnostics — компиляторный слой).
  Кроссплатформенно (Windows/Linux), Rider не требуется.
  DO NOT USE FOR: running tests (use run-tests), formatting or code style
  fixes (use cleanupcode / dotnet format), CI pipeline configuration,
  non-.NET languages.
license: MIT
---

# Headless JetBrains Inspections (jb inspectcode)

`jb inspectcode` applies all of Rider's inspections to a solution without
opening the IDE — no window, no dialogs, no IDE version concerns. This skill
bundles a bridge script that scopes the analysis to the owning project,
the report to the requested files, parses the SARIF output to one line per
finding, and degrades cleanly when the tool is absent.

## When to Use

- The user says «диагностика» / «проверь код» / «run diagnostics» /
  «прогони инспекции» for .NET files — this is the tool layer for that word
- Diagnostics gate after modifying .cs files in a .NET repository
- User asks for JetBrains/Rider-level inspection findings
- A quality pass needs findings that `dotnet build` does not surface
  (redundancies, style, solution-wide analysis)

## Диагностика кода: слои

Доктрина — в глобальной wiki (`concepts/mechanical-quality-gates.md`, «Лестница диагностики»):
build 0/0 → LSP → JetBrains (этот скилл); вердикт «чисто» = перечень применённых слоёв;
info/hint — исправить или явно в отчёт с обоснованием, молчаливый игнор запрещён.

Практика LSP-слоя: пустой `lsp_diagnostics` ≠ чистота — сервер без загруженного проекта
молчит на всём. Проба готовности: `lsp_workspace_symbols` по имени типа проекта — нашёл =
сервер готов; не нашёл — пометь «LSP-проверка недостоверна», вердикт держи на build.

## Prerequisites

- `jb` — dotnet global tool: `dotnet tool install -g JetBrains.ReSharper.GlobalTools`
  (checked at pi session start by deps-guard; absent → exit 3 → fall back to
  lsp diagnostics + `dotnet build` warnings, do NOT block the task)
- The target solution must be built first (`dotnet build *.sln`) — the script
  analyzes with `--no-build` and relies on build outputs for full fidelity.
  If the build fails, report the build errors and stop: inspecting a broken
  solution wastes the run.

## Usage

Run the bundled script with bash (resolve `<skill-dir>` against this skill's
location). `serviceRoot` — the directory holding the solution's `.sln`;
files are absolute or relative to `serviceRoot`:

```bash
bash "<skill-dir>/scripts/jb-inspect.sh" <serviceRoot> <file1> [file2 ...]
```

Behavior:

- Analysis is scoped to the owning project(s) of the requested files
  (`--project`, derived from the nearest `.csproj`), so one file does not
  trigger a whole-solution inspection run; if a project name does not match
  the solution's (custom `AssemblyName`), the script retries over the full
  solution automatically. The report is additionally scoped to the passed
  files (`--include` masks).
- Output: one line per finding — `path:line: [level] message (TypeId — description)`.
  Empty stdout means the requested files are clean.
- Exit codes: `0` OK (report produced, possibly empty); `2` configuration
  error (no `.sln` / no files); `3` tool unavailable — fall back honestly,
  never block.
- Threshold: `JB_INSPECT_SEVERITY` env (default `SUGGESTION` — Rider's weak
  warnings are `SUGGESTION`-level in InspectCode terms; `WARNING` hides them).
- Do NOT invoke `jb inspectcode` directly: the script encodes the severity
  threshold (see above), project scoping, and report parsing. A raw run with
  `--severity=WARNING` prints a valid-looking report while hiding exactly the
  findings this layer exists for; parsing the raw XML by hand (`grep "<Issue"`)
  reports 0 even on a non-empty report.
- First analysis of a solution takes minutes; subsequent runs reuse the warm
  cache (`%LOCALAPPDATA%` / `~/.local/share`) and are much faster.

## Workflow

1. Build the solution (gate's existing build step).
2. Run the script for the changed files (batch all of them in one call).
3. Fix reported findings that matter for the change; suppressions only via
   the repo's established mechanisms (`.editorconfig` severity rules or
   `#pragma`-free suppression attributes), never by ignoring the report.
4. Re-run the script for the touched files; clean stdout closes the layer.
5. If exit code is 3 (tool missing): say plainly that the JetBrains
   inspections layer was unavailable and which fallback produced the
   verdict. Never claim Rider-level analysis happened when it did not.

## Notes

- NuGet-vulnerable dependencies surfacing as `NU1903` build errors
  (`TreatWarningsAsErrors` repos) are not this skill's scope — report them
  as build failures; building with `-p:TreatWarningsAsErrors=false` is a
  local test workaround, not a repo change.
- Complementary tool: `jb cleanupcode` for style fixes (not bundled here).
- Ready-made companion skill for generic `jb` command guidance exists in
  external catalogs (`dotnet skills install resharper-clt`); this skill is
  self-contained and does not require it.
