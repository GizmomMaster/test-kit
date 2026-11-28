/**
 * Pure file-mutation matching for file-mutation-guard. No pi imports —
 * unit-testable standalone (node <file> runs it directly via type stripping).
 *
 * Enforces the pack rule «Файлы правь тулами edit/write» at runtime:
 * in-place/append mutations of REPO files are reported unless they are
 * deliberate batch operations. A command "mutates a repo file" when a segment
 *
 *   (a) runs sed/gsed/perl as its command word with an in-place flag
 *       (`-i`, `-i.bak`, `--in-place`),
 *   (b) appends with a `>>` redirect, or
 *   (c) appends with PowerShell `Add-Content`,
 *
 * and the mutation target is a repo-relative path.
 *
 * Deliberately NOT matched (fail-open by design):
 * - absolute, home, drive-letter and var-based targets (`/tmp/x`, `~/.bashrc`,
 *   `C:\x`, `$TEMP/x`, `$PROBE/x`) — outside the repo is not our business;
 * - create-style writes (`>`, `tee`, `Set-Content`, `Out-File`, heredoc
 *   `cat > f <<EOF`) — generating a NEW file is an allowed script case
 *   («генерация» in the pack rule);
 * - stream transforms without in-place (`sed 's/a/b/' in > out`);
 * - batch forms: `xargs` / `find -exec` / `for … do` (first-token discipline
 *   makes them invisible), explicit ≥3-file targets, glob targets (`*.md`) —
 *   the allowed «батч по десяткам файлов» case;
 * - heredoc BODIES — lines between `<<EOF` and its terminator are data, not
 *   commands (documenting shell redirection must not false-positive).
 */

// ESM marker early in the file: node --check parses this file as CommonJS and
// would trip on the first TS annotation before seeing any import/export below.
export {};

export interface MutationHit {
	/** Operation label for the block reason, e.g. "sed -i", ">>", "Add-Content". */
	op: string;
	/** Best-effort mutation target as written (quotes stripped). */
	target: string;
}

const SUBST = /\$\(([^()]*)\)|`([^`]*)`/g;
const WRAPPERS = new Set(["sudo", "exec", "env", "command", "time", "nice"]);
const FLAGS_WITH_VALUE = new Set(["-e", "-f", "--expression", "--file"]);
const IN_PLACE_SED = /(^|\s)(?:--in-place(\b|=)|-i(\.[A-Za-z0-9_]+)?(?=\s|$))/;
const IN_PLACE_PERL = /(^|\s)(?:--in-place\b|-i[A-Za-z0-9.]*(?=\s|$))/;
const GLOB = /(^|[\s="'`])[*?]/;

/** Split into segments only outside quotes: the `|` of `sed -i 's|a|b|'` stays intact. */
function splitSegments(command: string): string[] {
	const segs: string[] = [];
	let cur = "";
	let q: string | null = null;
	for (let i = 0; i < command.length; i++) {
		const ch = command[i]!;
		if (q) {
			cur += ch;
			if (ch === q) q = null;
			continue;
		}
		if (ch === '"' || ch === "'") {
			q = ch;
			cur += ch;
			continue;
		}
		if ((ch === "&" || ch === "|") && command[i + 1] === ch) {
			segs.push(cur);
			cur = "";
			i++;
			continue;
		}
		if (ch === ";" || ch === "|" || ch === "\n" || ch === "\r") {
			segs.push(cur);
			cur = "";
			continue;
		}
		cur += ch;
	}
	segs.push(cur);
	return segs;
}

/** Drop lines between a `<<MARKER` and its terminator: heredoc bodies are data. */
function stripHeredocBodies(command: string): string {
	const lines = command.split(/\r?\n/);
	const out: string[] = [];
	let term: string | null = null;
	for (const line of lines) {
		if (term !== null) {
			if (line.trim() === term) term = null;
			continue;
		}
		out.push(line);
		const m = line.match(/<<-?\s*(['"]?)([A-Za-z_][A-Za-z0-9_]*)\1\s*(?:#.*)?$/);
		if (m) term = m[2]!;
	}
	return out.join("\n");
}

/** Repo-relative path check. Returns the cleaned target or null (fail-open). */
function repoTarget(raw: string): string | null {
	const t = raw.trim().replace(/^["']+|["']+$/g, "").trim();
	if (!t || t.startsWith("$")) return null; // var-based target — не резолвим
	if (/^[/~]/.test(t)) return null; // absolute / home
	if (/^[A-Za-z]:[\\/]/.test(t)) return null; // drive letter
	if (/(?:^|[/\\])tmp(?:[/\\]|$)/i.test(t)) return null; // any tmp segment
	if (/^-/.test(t)) return null; // flag, not a path
	// path-ish: has a directory component or an extension
	if (!/[/\\]/.test(t) && !/\.[A-Za-z0-9]{1,12}$/.test(t)) return null;
	return t;
}

/** Tokens of ONE segment; quoted spans stay single tokens (quotes stripped in .value). */
interface Tok {
	value: string;
	quoted: boolean;
}

function tokens(segment: string): Tok[] {
	const toks: Tok[] = [];
	let cur = "";
	let q: string | null = null;
	let quoted = false;
	const flush = (): void => {
		if (cur || quoted) toks.push({ value: cur, quoted });
		cur = "";
		quoted = false;
	};
	for (let i = 0; i < segment.length; i++) {
		const ch = segment[i]!;
		if (q) {
			if (ch === q) q = null;
			else cur += ch;
			continue;
		}
		if (ch === '"' || ch === "'") {
			if (cur) flush();
			q = ch;
			quoted = true;
			continue;
		}
		if (/\s/.test(ch)) {
			flush();
			continue;
		}
		cur += ch;
	}
	flush();
	return toks;
}

/** First meaningful token: skip VAR=value assignments and wrapper words. */
function commandWord(segment: string): string | null {
	for (const t of tokens(segment)) {
		if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(t.value)) continue;
		if (WRAPPERS.has(t.value)) continue;
		const base = t.value.split(/[\\/]/).pop() ?? t.value;
		return base.replace(/\.(exe|bat|cmd|com)$/i, "").toLowerCase();
	}
	return null;
}

/** sed/perl positional tokens after the flags; a leading quoted SCRIPT is dropped. */
function positionalCandidates(segment: string): Tok[] {
	const toks = tokens(segment);
	const out: Tok[] = [];
	for (let i = 1; i < toks.length; i++) {
		const t = toks[i]!;
		const v = t.value;
		if (FLAGS_WITH_VALUE.has(v)) {
			i++; // skip the flag's value too
			continue;
		}
		if (v.startsWith("-")) continue;
		out.push(t);
	}
	if (out.length > 1 && out[0]!.quoted) out.shift(); // the script expression
	return out;
}

/** All `>>` redirect targets of one segment (quote-aware). */
function appendTargets(segment: string): string[] {
	const targets: string[] = [];
	let q: string | null = null;
	for (let i = 0; i < segment.length; i++) {
		const ch = segment[i]!;
		if (q) {
			if (ch === q) q = null;
			continue;
		}
		if (ch === '"' || ch === "'") {
			q = ch;
			continue;
		}
		if (ch === ">" && segment[i + 1] === ">") {
			i += 2;
			while (i < segment.length && /\s/.test(segment[i]!)) i++;
			let raw = "";
			if (segment[i] === '"' || segment[i] === "'") {
				const qc = segment[i]!;
				i++;
				while (i < segment.length && segment[i] !== qc) raw += segment[i++]!;
			} else {
				while (i < segment.length && !/[\s;&|]/.test(segment[i]!)) raw += segment[i++]!;
				i--;
			}
			const t = repoTarget(raw);
			if (t) targets.push(t);
		}
	}
	return targets;
}

function addContentTarget(segment: string): string | null {
	const toks = tokens(segment);
	for (let i = 1; i < toks.length; i++) {
		const v = toks[i]!.value;
		if (v === "-Path" || v === "-LiteralPath") {
			const t = repoTarget(toks[i + 1]?.value ?? "");
			if (t) return t;
			continue;
		}
		if (v.startsWith("-")) continue;
		const t = repoTarget(v);
		if (t) return t;
	}
	return null;
}

/** Every repo-file in-place/append mutation in a bash/powershell command (deduped). */
export function findFileMutations(command: string): MutationHit[] {
	const cleaned = stripHeredocBodies(command);
	const hits = new Map<string, MutationHit>();
	for (const segment of splitSegments(cleaned)) {
		const word = commandWord(segment);
		// (a) sed/gsed/perl with an in-place flag as the command word
		if (word === "sed" || word === "gsed" || word === "perl") {
			const inPlace = word === "perl" ? IN_PLACE_PERL : IN_PLACE_SED;
			if (inPlace.test(segment)) {
				const files = positionalCandidates(segment).filter((t) => !GLOB.test(t.value));
				if (files.length < 3) {
					for (let i = files.length - 1; i >= 0; i--) {
						const target = repoTarget(files[i]!.value);
						if (target) {
							hits.set(`${word}-i:${target}`, { op: `${word} -i`, target });
							break;
						}
					}
				}
			}
		}
		// (b) `>>` redirect append — any command word
		for (const target of appendTargets(segment)) {
			hits.set(`>>:${target}`, { op: ">>", target });
		}
		// (c) PowerShell Add-Content append
		if (word === "add-content") {
			const target = addContentTarget(segment);
			if (target) hits.set(`add-content:${target}`, { op: "Add-Content", target });
		}
	}
	// $(…)/`…` substitution bodies can smuggle mutations past segment splits
	for (const m of cleaned.matchAll(SUBST)) {
		for (const hit of findFileMutations(m[1] ?? m[2] ?? "")) {
			hits.set(`${hit.op}:${hit.target}`, hit);
		}
	}
	return [...hits.values()];
}
