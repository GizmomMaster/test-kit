/**
 * Pure glob/allowlist matching for agent-guard. No pi imports — unit-testable
 * standalone (node <file> runs it directly via type stripping).
 *
 * Two glob flavors (both case-insensitive, Windows `\` normalized to `/`):
 *
 * - path globs (canon `editPaths`, mirrors Kilo permission.edit maps):
 *     `docs/**`        -> the dir itself + everything under it
 *     `**\/*Tests*\/**` -> `**` crosses segments (zero or more), `*` stays within one
 *     `*.md`           -> no slash in the pattern: basename match at any depth
 * - command globs (canon `shell`, mirrors Kilo permission.bash maps):
 *     `git status*`    -> prefix match, `*` spans anything (including spaces)
 *     `*abdt-gitlab*`  -> substring match
 *
 * Compound commands are split QUOTE-AWARE: operators (&& || ; | newline, lone
 * &) inside single/double quotes are literal text, not separators — a naive
 * split produced false denials on legitimate quoted grep patterns like
 * "a\|b". `&>` / `>&` (fd redirects, incl. `2>&1`) are not separators. Backslash
 * escapes the next character (bash semantics). Unpaired quotes fall back to
 * the legacy naive split — fail-closed on anything bash could pair them with.
 *
 * Case-insensitivity is deliberate: Windows filesystems are case-insensitive,
 * so a case-sensitive path match would let `DOCS/...` bypass `docs/**`.
 */

// ESM marker early in the file: node --check parses this file as CommonJS and
// would trip on the first TS annotation before seeing any import/export below.
export {};

/** Escape everything except the wildcards we translate ourselves. */
function escapeRegex(s: string): string {
	return s.replace(/[.+^${}()|[\]\\]/g, "\\$&");
}

/** Translate wildcards inside ONE path segment: `*` and `?`, no separators. */
function segmentToRegex(segment: string): string {
	return escapeRegex(segment).replace(/\*/g, "[^/]*").replace(/\?/g, "[^/]");
}

/** Path glob (editPaths) -> anchored RegExp over normalized (`/`) paths. */
export function pathGlobToRegExp(glob: string): RegExp {
	const norm = glob.replace(/\\/g, "/").trim();

	// no slash in the pattern: basename match at any depth (gitignore-style)
	if (!norm.includes("/")) {
		const seg = escapeRegex(norm).replace(/\*\*/g, ".*").replace(/\*/g, "[^/]*").replace(/\?/g, "[^/]");
		return new RegExp(`^(?:.*/)?${seg}$`, "i");
	}

	const parts = norm.split("/");
	while (parts.length > 0 && parts[parts.length - 1] === "") parts.pop(); // "docs/" == "docs"

	let suffix = "";
	if (parts.length > 0 && parts[parts.length - 1] === "**") {
		parts.pop();
		suffix = "(?:/.*)?"; // trailing /**: the dir itself + everything under it
	}

	let body = parts
		.map((p) => (p === "**" ? "(?:[^/]+/)*" : `${segmentToRegex(p)}/`))
		.join("");
	body = body.replace(/\/$/, ""); // each concrete segment contributed a trailing "/"

	return new RegExp(`^${body}${suffix}$`, "i");
}

/** Command glob (shell) -> anchored RegExp over the whole command string. */
export function commandGlobToRegExp(glob: string): RegExp {
	const src = escapeRegex(glob.trim()).replace(/\*/g, ".*").replace(/\?/g, ".");
	return new RegExp(`^${src}$`, "i");
}

/** Test one already-normalized candidate path against a glob set. */
export function matchPathGlobs(candidates: string[], globs: string[]): boolean {
	const regexps = globs.map(pathGlobToRegExp);
	return candidates.some((c) => regexps.some((re) => re.test(c)));
}

const COMMAND_SPLIT = /&&|\|\||;|\||\r?\n/;

/**
 * Returns the first command segment not covered by the allowlist, or null.
 * Compound commands (&& || ; | newlines, lone &) are split quote-aware: every
 * segment must match. Shell substitution ($() and ``) is always a violation —
 * it would otherwise smuggle arbitrary commands past prefix globs like
 * `git status*`.
 */
export function findCommandViolation(command: string, globs: string[]): string | null {
	if (/`|\$\(/.test(command)) return command;
	const segments = splitCommandSegments(command);
	if (segments.length === 0) return null;
	for (const seg of segments) {
		if (!globs.some((g) => commandGlobToRegExp(g).test(seg))) return seg;
	}
	return null;
}

/**
 * Split a command at shell operators (&& || ; | newline, lone &), ignoring
 * operators inside single/double quotes (in bash they are literal text).
 * Backslash escapes the next character. `&>`/`>&` redirects (incl. `2>&1`)
 * are not separators. Unpaired quotes -> legacy naive COMMAND_SPLIT fallback.
 */
function splitCommandSegments(command: string): string[] {
	const segments: string[] = [];
	let current = "";
	let inSingle = false;
	let inDouble = false;
	let escaped = false;
	const push = () => {
		const s = current.trim();
		if (s.length > 0) segments.push(s);
		current = "";
	};
	for (let i = 0; i < command.length; i++) {
		const ch = command[i];
		if (inDouble) {
			if (escaped) escaped = false;
			else if (ch === "\\") escaped = true;
			else if (ch === '"') inDouble = false;
			current += ch;
			continue;
		}
		if (inSingle) {
			if (ch === "'") inSingle = false;
			current += ch;
			continue;
		}
		if (escaped) {
			escaped = false;
			current += ch;
			continue;
		}
		if (ch === "\\") {
			escaped = true;
			current += ch;
			continue;
		}
		if (ch === "'") {
			inSingle = true;
			current += ch;
			continue;
		}
		if (ch === '"') {
			inDouble = true;
			current += ch;
			continue;
		}
		if (ch === ";" || ch === "\n") {
			push();
			continue;
		}
		if (ch === "\r") {
			if (command[i + 1] === "\n") {
				i++;
				push();
			} else {
				current += ch;
			}
			continue;
		}
		if (ch === "|") {
			push();
			if (command[i + 1] === "|") i++;
			continue;
		}
		if (ch === "&") {
			if (command[i + 1] === "&") {
				push();
				i++;
				continue;
			}
			if (command[i + 1] === ">" || command[i - 1] === ">") {
				current += ch; // &> / >& (incl. 2>&1) — redirect, not a separator
				continue;
			}
			push(); // lone & — command separator in bash
			continue;
		}
		current += ch;
	}
	if (inSingle || inDouble) {
		return command
			.split(COMMAND_SPLIT)
			.map((s) => s.trim())
			.filter((s) => s.length > 0);
	}
	push();
	return segments;
}
