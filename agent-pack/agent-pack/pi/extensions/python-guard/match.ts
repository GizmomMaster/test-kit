/**
 * Pure python-invocation matching for python-guard. No pi imports —
 * unit-testable standalone (node <file> runs it directly via type stripping).
 *
 * The unit of detection is the FIRST meaningful token of every command segment
 * (compound commands are split the same way agent-guard splits them:
 * && || ; | newlines). A segment "invokes Python" when that token — after
 * skipping leading VAR=value assignments and wrapper tokens (sudo/exec/env/
 * command) — names a Python interpreter or a pip-family package manager:
 *
 *   python  python3  python3.12  pythonw  py  pip  pip3  pip3.12
 *
 * Names are matched as basenames (paths and .exe/.bat/.cmd/.com suffixes are
 * stripped, case-insensitive): C:\Python311\python.exe and /usr/bin/python3
 * both count. Substitution bodies ($(...) and `...`) are scanned recursively
 * so `echo $(python gen.py)` does not smuggle past a first-token check.
 *
 * Deliberately NOT matched (fail-open by design): words containing "python"
 * (grep python, cat python_notes.md), availability checks (which python,
 * command -v python, where python) and the uv/poetry family — uv can bring
 * its own interpreters, so blocking it without a probe would be wrong.
 */

// ESM marker early in the file: node --check parses this file as CommonJS and
// would trip on the first TS annotation before seeing any import/export below.
export {};

const PYTHONISH = /^py(?:thon(?:3(?:\.\d+)?)?|thonw)?$|^pip3?(?:\.\d+)?$/;

const COMMAND_SPLIT = /&&|\|\||;|\||\r?\n/;

/** Wrapper tokens that may precede the real command. */
const WRAPPERS = new Set(["sudo", "exec", "env", "command"]);

/**
 * First-token check of ONE command segment. Returns the normalized Python
 * name ("python", "pip3", …) or null when the segment does not invoke Python.
 */
function segmentHit(segment: string): string | null {
	let rest = segment.trim();
	if (!rest) return null;
	for (let guard = 0; guard < 8; guard++) {
		const m = rest.match(/^"([^"]*)"|^'([^']*)'|^(\S+)/);
		if (!m) return null;
		const token = m[1] ?? m[2] ?? m[3] ?? "";
		rest = rest.slice(m[0].length).trim();
		if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(token)) continue; // VAR=value assignment
		if (WRAPPERS.has(token)) continue; // sudo python3 …, env python …
		const base = token.split(/[\\/]/).pop() ?? token;
		const name = base.replace(/\.(exe|bat|cmd|com)$/i, "").toLowerCase();
		return PYTHONISH.test(name) ? name : null;
	}
	return null;
}

const SUBSTITUTION = /\$\(([^()]*)\)|`([^`]*)`/g;

/**
 * All Python interpreter/package names invoked by a bash/powershell command
 * (unique, lowercased). Empty array = nothing Python-ish to guard.
 */
export function findPythonCommands(command: string): string[] {
	const hits = new Set<string>();
	const scan = (text: string): void => {
		for (const seg of text.split(COMMAND_SPLIT)) {
			const hit = segmentHit(seg);
			if (hit) hits.add(hit);
		}
	};
	scan(command);
	for (const m of command.matchAll(SUBSTITUTION)) {
		scan(m[1] ?? m[2] ?? ""); // $(python gen.py), `python gen.py`
	}
	return [...hits];
}
