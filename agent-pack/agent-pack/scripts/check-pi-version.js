#!/usr/bin/env node
/**
 * agent-pack: pi version compatibility check at install/update time.
 *
 * Wired as npm `preinstall` in package.json, so it runs before the rest of
 * the install chain on every `npm install`/`npm ci` inside the pack:
 *   - remote git/npm installs (`pi install <url>` runs npm);
 *   - deps-guard's background `npm ci` self-repair on local-path installs.
 * Local-path installs without dependency drift and `pi update --extensions`
 * never run npm — those are covered by the same check re-run at every
 * session start in pi/extensions/deps-guard/index.ts (shared logic).
 *
 * The required range is read from the pack package.json field `piCompat`.
 * WARNING-ONLY: an incompatible or undetectable pi never fails the install —
 * the human sees the reason and decides. Pure logic (parse/compare/probe)
 * lives in scripts/pi-compat.js, shared with the extension-side guard.
 */
"use strict";

const path = require("node:path");
const { loadRequiredRange, satisfies, parseVersion, probePiVersion } = require("./pi-compat.js");

const packRoot = path.join(__dirname, "..");

function main() {
	const range = loadRequiredRange(packRoot);
	if (!range) {
		console.log("check-pi-version: no piCompat field in package.json — check skipped");
		return;
	}
	const version = probePiVersion();
	if (!version || !parseVersion(version)) {
		console.log(`check-pi-version: pi version not detected — check skipped (required: ${range})`);
		return;
	}
	if (satisfies(version, range)) {
		console.log(`check-pi-version: OK — pi ${version} satisfies "${range}"`);
		return;
	}
	// Mismatch: prominent warning, install continues (warning-only design).
	console.error("");
	console.error("══════════════════════════════════════════════════════════════════════");
	console.error(`⚠ НЕСОВМЕДИМОСТЬ ПАКА И ПИ: пак рассчитан на пи ${range},`);
	console.error(`  установлен pi ${version}. Функции пака могут работать некорректно.`);
	console.error("  Обновите pi:  «pi update» (самообновление pi) или");
	console.error("                npm i -g @earendil-works/pi-coding-agent@latest");
	console.error("  Установка пака продолжается — при сохранении проблем закрепите");
	console.error("  совместимую версию пи.");
	console.error("══════════════════════════════════════════════════════════════════════");
	console.error("");
}

main();
// exit 0 on every path — a version mismatch must never fail the install
