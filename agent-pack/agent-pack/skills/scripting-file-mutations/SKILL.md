---
name: scripting-file-mutations
description: >
  Editing files through shell scripts (bash, pwsh, sed/perl/node one-liners) — when the
  edit/write tools are impractical — batch replacements across many files, generated
  content, structured transformations. Covers quoting, line endings, encodings (Windows
  UTF-16/ANSI traps, pwsh 7 vs PowerShell 5.1), console mojibake, temp paths.
  USE FOR: batch file mutations, script-based transformations, fixing mojibake in console
  output. TRIGGER: any in-place or append mutation of a repo file — even one `sed -i`,
  `perl -i`, `>>` append, or heredoc-append line — is a script mutation, INCLUDING when it is
  buried inside a compound diagnostic bash command; read this skill BEFORE such a mutation
  (for single-file changes prefer the edit/write tools instead). DO NOT USE FOR: ordinary
  single-file edits — INCLUDING appending prose sections to reports/docs via heredoc/echo,
  which corrupts typography first (use the edit/write tools) — or git operations.
license: MIT
---

# Scripting File Mutations — Without Encoding Traps

## Golden rule

Edit files with the `edit`/`write` tools. They preserve the file's encoding and line endings and pass editPaths guards. Reach for scripts only when tools are impractical: batch changes across dozens of files, generated content, structured transformations. Script mutations must stay inside your allowed write paths — a script bypasses the guard, so path discipline is on you.

## Universal rules (any OS)

1. **No line-number edits**: `sed -i '64s/.*/new/'` or `perl -i -pe 'if ($. == 64)'` break when any earlier edit shifts lines. Anchor on a unique literal string.
2. **Complex logic → script file, not a one-liner**: write the script with the `write` tool, then run it (`bash fix.sh` / `pwsh -File fix.ps1`). Escaping quotes inside a one-liner is the top source of silently-wrong edits — several `diag.sh` iterations in a row is the smell.
3. **After any script mutation, re-read the file with `read` before `edit`** — your oldText snapshot is stale. Two failed `edit` matches in a row → rewrite the whole file with `write`. Copy `oldText`/`newText` verbatim from the file you just read — never reconstruct from memory: escape sequences (`\n`, `\\`) and sentence-boundary whitespace are exactly where reconstructions break. Escape-heavy blocks (`\e[`, `\x`, regex with backslashes) — skip long oldText entirely: matching fails repeatedly even after byte-checks (each retype re-breaks the escapes); rebuild the file by script from a pristine source (`git show HEAD:file` + awk) instead.
4. **Verify before trusting a mass replace**: after a batch run, `git diff --stat` + spot-check one file; regex metacharacters (`.` `*` `$`) in the pattern need escaping.
5. **Non-ASCII in command-line arguments is fragile everywhere** (console codepage on Windows; quote-depth escaping in bash). Take replacement values from a UTF-8 data file or use the `edit` tool for such literals.
6. **After a script writes TEXT (markdown, reports, docs), verify typography**: grep the touched file for script-typography artifacts — ` -- ` where an em dash belongs, Latin letters inside Cyrillic words, stray quotes/backticks, stray `\r` (`cat -A` shows them as `^M`). Prose typed inside heredocs/one-liners is where these surface. Fix what you find with the `edit` tool.

## Windows specifics

### pwsh 7 vs powershell 5.1 (both are usually installed)

| | `pwsh` (7+) | `powershell` (5.1) |
|---|---|---|
| `Out-File` default | UTF-8 no BOM | UTF-16LE |
| `Set-Content` default | UTF-8 no BOM | ANSI (system codepage) |
| `-Encoding UTF8` | no BOM | with BOM |
| `utf8NoBOM` value | exists | unrecognized |
| `.ps1` without BOM, non-ASCII text | fine | parsed as ANSI → Cyrillic corrupts |

Invoke `pwsh`, not `powershell`. If 5.1 is unavoidable, pass explicit `-Encoding` on every read/write.

### Rules

1. **Explicit encoding on every read/write**: `Get-Content -Encoding utf8`, `Set-Content -Encoding utf8NoBOM`, or .NET: `[IO.File]::ReadAllText($p, [Text.UTF8Encoding]::new($false))` / `WriteAllText($p, $text, same enc)`. `ReadAllText` without encoding auto-detects BOM — fine for reading; writing needs `new($false)` so no BOM is added.
2. **Line endings**: `Out-File`/`Set-Content` emit CRLF and a trailing newline. Repos with LF sources: read `-Raw`/`ReadAllText` and write `-NoNewline`/`WriteAllText` so you control every byte. Never pipe source code line-by-line into `Out-File`.
3. **Console output mojibake**: don't parse live stdout with `tr -d '\0'` or byte-class `sed` filters. Redirect to a file (`cmd > out.txt 2>&1`) and read with explicit encoding: `Get-Content out.txt -Encoding Unicode` (UTF-16) or `iconv -f UTF-16LE -t UTF-8`. .NET/MSBuild tools on Windows may emit OEM or UTF-16 through pipes.
4. **Paths**: Git Bash `/tmp` maps to `~/AppData/Local/Temp`, not `C:\tmp` — passing `/tmp/x.log` to pwsh fails. Use a path under the repo or `$env:TEMP` in pwsh.

Silently wrong — do not do:

```powershell
powershell -Command "Get-Content f.cs | Set-Content f.cs"   # 5.1: ANSI in, UTF-16LE out, CRLF added
sed -i "s/should throw/должно бросать/" f.cs                # Cyrillic through the console codepage
```

## Linux/macOS specifics

- Locale is UTF-8 by default — no ANSI/OEM mojibake in normal flows. Legacy files (CP1251 etc.): detect with `file -i`, convert with `iconv -f CP1251 -t UTF-8`.
- Line endings: mind `git config core.autocrlf`; convert byte-exact with `sed -i 's/\r$//'` (CRLF→LF) or `unix2dos`.
- `pwsh` may be absent — bash is the default runtime; keep one-liners in single quotes so nothing interpolates.
- Temp dirs: `/tmp` is real; `$TMPDIR` in bash, `$env:TEMP` only under pwsh.

Silently wrong — do not do:

```bash
perl -i -pe 'if ($. == 64) { $_ = qq{...} }' f.cs            # line numbers shift after each edit
sed -i "s/OldName/$var/g" *.cs                               # unquoted $var + shell interpolation in pattern
```

## Examples

Windows batch replace, LF + UTF-8 no BOM preserved (pwsh):

```powershell
$enc = [Text.UTF8Encoding]::new($false)
Get-ChildItem -Recurse -Filter *.cs | ForEach-Object {
  $t = [IO.File]::ReadAllText($_.FullName, $enc)
  if ($t.Contains('FileSystemException')) {
    [IO.File]::WriteAllText($_.FullName, $t.Replace('FileSystemException', 'IOException'), $enc)
  }
}
```

Linux/macOS batch replace (bash):

```bash
grep -rl 'FileSystemException' --include='*.cs' . | while IFS= read -r f; do
  sed -i 's/FileSystemException/IOException/g' "$f"
done
git diff --stat
```
