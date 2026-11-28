#!/usr/bin/env node
/**
 * agent-pack: install/update of the pi global instructions file.
 *
 * pi has no package-manifest channel for context files (manifest covers
 * extensions/skills/prompts/themes only), so the pack mandate
 * (pi/instructions/AGENTS.md) is copied to ~/.pi/agent/AGENTS.md — pi's native
 * global context file, loaded into the system prompt at startup regardless of
 * project trust (wrapped in <project_instructions>).
 *
 * Called by setup.ps1 / setup-linux.sh and by npm postinstall. Idempotent:
 * re-run == refresh (that is how the mandate follows pack updates).
 *
 * Ownership marker: the first line "<!-- agent-pack-managed -->" marks the file
 * as pack-owned. A foreign file at the target is backed up, never clobbered —
 * same semantics as the junction installers.
 *
 * Usage:
 *   node scripts/setup-instructions.js [packRoot]              # install/update
 *   node scripts/setup-instructions.js [packRoot] --uninstall  # remove if managed
 */

"use strict";

const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");

const MARKER = "<!-- agent-pack-managed"; // prefix match: trailing annotation is allowed
const argv = process.argv.slice(2);
const uninstall = argv.includes("--uninstall");
const packRoot = path.resolve(argv.find((a) => !a.startsWith("--")) ?? path.join(__dirname, ".."));

const source = path.join(packRoot, "pi", "instructions", "AGENTS.md");
const targetDir = path.join(os.homedir(), ".pi", "agent");
const target = path.join(targetDir, "AGENTS.md");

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
	console.error(`[warn] source not found: ${source} — instructions not installed`);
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
		console.log(`[warn] foreign file at ${target} -> backup: ${backup}`);
	}
} else {
	action = "installed";
}
fs.writeFileSync(target, body, "utf8");
console.log(`${action}: ${target} <- ${path.relative(packRoot, source)}`);
