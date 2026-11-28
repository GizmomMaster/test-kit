/**
 * Per-project pin state for the primary-agent persona. Shared by the
 * primary-agent and agent-guard extensions (imported from both).
 *
 * Storage: JSON map { <cwdKey>: <value> } at ~/.pi/agent/primary-agent.json.
 * Value per project (tri-state, same semantics the old global file had):
 *   absent entry -> auto mode (first agent with defaultAgent: true)
 *   "none"       -> persona off for this project
 *   "<name>"     -> pinned agent for this project
 *
 * History: until 2026-09-21 the pin was one global file
 * (~/.pi/agent/primary-agent.txt) — switching an agent in one session leaked
 * the persona (and its editPaths guards) into neighboring sessions of other
 * projects (incident 2026-09-21: a harness-optimizer pin blocked docs/**
 * writes in a parallel llm-mcp-server session). The legacy .txt is no longer
 * applied; readLegacyPin() surfaces it once so the user can delete the file.
 */

import * as fs from "node:fs";
import * as path from "node:path";

export const STATE_FILE = "primary-agent.json";
export const LEGACY_STATE_FILE = "primary-agent.txt";
export const SENTINEL_OFF = "none";
// Resolved active agent per project, written by the extension after every
// resolution (session_start, /agent switch). Unlike the pin map this includes
// auto mode (defaultAgent) and one-shot --agent flag runs, so the Atelier
// AGENT panel can display the effective persona without duplicating the
// resolution logic (see scripts/patches/pi-atelier-sidebar-only-primary-agent.patch).
export const ACTIVE_FILE = "primary-agent.active.json";

/** Cache key for a working directory: absolute, forward slashes, lowercased on
 *  case-insensitive platforms (Windows) so C:/Repos/X and c:\repos\x match. */
export function cwdKey(cwd: string): string {
	const abs = path.resolve(cwd).replace(/\\/g, "/");
	return process.platform === "win32" ? abs.toLowerCase() : abs;
}

export function statePath(agentDir: string): string {
	return path.join(agentDir, STATE_FILE);
}

/** Read the whole map; missing/corrupt file -> empty map (fail-open). */
export function readMap(agentDir: string): Record<string, string> {
	try {
		const parsed: unknown = JSON.parse(fs.readFileSync(statePath(agentDir), "utf8"));
		if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) return {};
		const out: Record<string, string> = {};
		for (const [k, v] of Object.entries(parsed as Record<string, unknown>)) {
			if (typeof v === "string" && k.trim()) out[k] = v;
		}
		return out;
	} catch {
		return {};
	}
}

/** Pin value for a cwd: entry value, or null when unset (auto mode). */
export function readPinForCwd(agentDir: string, cwd: string): string | null {
	return readMap(agentDir)[cwdKey(cwd)] ?? null;
}

/** Write/remove the pin for a cwd (null removes the entry -> auto mode).
 *  Never throws: local convenience state, a broken write must not wedge the
 *  session (same fail-open stance as agent-guard). */
export function writePinForCwd(agentDir: string, cwd: string, value: string | null): void {
	try {
		const map = readMap(agentDir);
		const key = cwdKey(cwd);
		if (value === null) delete map[key];
		else map[key] = value;
		fs.mkdirSync(agentDir, { recursive: true });
		fs.writeFileSync(statePath(agentDir), JSON.stringify(map, null, "\t") + "\n", "utf8");
	} catch {
		/* non-fatal: local state only */
	}
}

/** Active agent name for a cwd: entry value, or null when unset/none.
 *  Missing/corrupt file -> null (fail-open, same stance as the pin map). */
export function readActiveForCwd(agentDir: string, cwd: string): string | null {
	try {
		const parsed: unknown = JSON.parse(fs.readFileSync(path.join(agentDir, ACTIVE_FILE), "utf8"));
		if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) return null;
		const v = (parsed as Record<string, unknown>)[cwdKey(cwd)];
		return typeof v === "string" && v.trim() ? v : null;
	} catch {
		return null;
	}
}

/** Record the resolved active agent for a cwd (null clears the entry ->
 *  no persona). Best-effort like the pin map: a broken write must not wedge
 *  the session. Called by the extension on session_start and /agent switches. */
export function writeActiveForCwd(agentDir: string, cwd: string, name: string | null): void {
	try {
		const file = path.join(agentDir, ACTIVE_FILE);
		let map: Record<string, string> = {};
		try {
			const parsed: unknown = JSON.parse(fs.readFileSync(file, "utf8"));
			if (typeof parsed === "object" && parsed !== null && !Array.isArray(parsed)) {
				for (const [k, v] of Object.entries(parsed as Record<string, unknown>)) {
					if (typeof v === "string" && k.trim()) map[k] = v;
				}
			}
		} catch {
			/* fresh map */
		}
		const key = cwdKey(cwd);
		if (name === null) delete map[key];
		else map[key] = name;
		fs.mkdirSync(agentDir, { recursive: true });
		fs.writeFileSync(file, JSON.stringify(map, null, "\t") + "\n", "utf8");
	} catch {
		/* non-fatal: local state only */
	}
}

/** Legacy global pin (pre 2026-09-21): its content is NOT applied anymore.
 *  Returns the raw value so callers can notify the user once. */
export function readLegacyPin(agentDir: string): string | null {
	try {
		const v = fs.readFileSync(path.join(agentDir, LEGACY_STATE_FILE), "utf8").trim();
		return v || null;
	} catch {
		return null;
	}
}
