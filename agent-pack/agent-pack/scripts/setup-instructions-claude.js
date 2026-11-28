#!/usr/bin/env node
/**
 * agent-pack: install/update of the global CLAUDE.md for Claude Code.
 *
 * Claude Code loads ~/.claude/CLAUDE.md natively as the global context file
 * (a plugin manifest has no channel for context files), so the pack template
 * (templates/settings/claude-md.md) is copied there. Policy decision (2026-10-15,
 * docs/plans/claude-plugin/plan.md): FULL synchronization — the file on the
 * machine is overwritten on every setup run, so the mandate follows pack updates
 * (same semantics as ~/.pi/agent/AGENTS.md for pi).
 *
 * Ownership marker: the first line "<!-- agent-pack-managed" marks the file as
 * pack-owned. A foreign file at the target is backed up, never clobbered —
 * same semantics as setup-instructions.js and the junction installers.
 * A previously manual (template-merged) file WITHOUT the marker is also backed
 * up on the first sync — the backup preserves any local edits.
 *
 * Called by setup.ps1 / setup-linux.sh. Idempotent: re-run == refresh.
 *
 * Usage:
 *   node scripts/setup-instructions-claude.js [packRoot]              # install/update
 *   node scripts/setup-instructions-claude.js [packRoot] --uninstall  # remove if managed
 */

"use strict";

const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");

const MARKER = "<!-- agent-pack-managed"; // prefix match: trailing annotation is allowed
const argv = process.argv.slice(2);
const uninstall = argv.includes("--uninstall");
const packRoot = path.resolve(argv.find((a) => !a.startsWith("--")) ?? path.join(__dirname, ".."));

const source = path.join(packRoot, "templates", "settings", "claude-md.md");
const targetDir = path.join(os.homedir(), ".claude");
const target = path.join(targetDir, "CLAUDE.md");

function stamp() {
	// yyyyMMdd-HHmmss, same format as the setup scripts' backups
	return new Date().toISOString().replace(/[-:T]/g, "").replace(/^(\d{8})(\d{6}).*$/, "$1-$2");
}

const isManaged = (content) => content.startsWith(MARKER);

if (uninstall) {
	if (!fs.existsSync(target)) {
		console.log(`absent, nothing to remove: ${target}`);
	} else if (isManaged(fs.readFileSync(target, "utf8"))) {
		fs.rmSync(target);
		console.log(`removed: ${target}`);
	} else {
		console.log(`SKIPPED (not pack-managed, resolve manually): ${target}`);
	}
	process.exit(0);
}

if (!fs.existsSync(source)) {
	console.error(`[warn] source not found: ${source} — CLAUDE.md not installed`);
	process.exit(1);
}
const body = fs.readFileSync(source, "utf8");
if (!isManaged(body)) {
	// the marker is what uninstall uses to recognize its own file; a source
	// without it would create an orphan we cannot safely remove later
	console.error(`source is missing the managed marker '${MARKER}': ${source}`);
	process.exit(1);
}

fs.mkdirSync(targetDir, { recursive: true });
let action = "updated";
if (fs.existsSync(target)) {
	const current = fs.readFileSync(target, "utf8");
	if (current === body) {
		console.log(`skip (already up to date): ${target}`);
		process.exit(0);
	}
	if (!isManaged(current) && current.trim() !== "") {
		const backup = `${target}.backup-${stamp()}`;
		fs.copyFileSync(target, backup);
		console.log(`[warn] file without managed marker at ${target} -> backup: ${backup}`);
	}
} else {
	action = "installed";
}
fs.writeFileSync(target, body, "utf8");
console.log(`${action}: ${target} <- ${path.relative(packRoot, source)}`);
