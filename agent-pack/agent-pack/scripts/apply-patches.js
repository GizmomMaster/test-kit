#!/usr/bin/env node
// agent-pack: apply local patches to bundled dependencies (node_modules).
//
// Runs automatically via package.json "postinstall" (pi executes npm install
// for package dependencies), so the pi-package install flow gets the same
// patched sidebar as the junction flow (scripts/setup.ps1 Invoke-PackPatches).
//
// Heuristic matches setup.ps1: `git apply --check` failure = already applied
// or version drift — the patch is skipped, never fatal: these patches are
// cosmetic (sidebar panels), a broken apply must not fail `npm install`.
"use strict";

const { spawnSync } = require("node:child_process");
const { readdirSync } = require("node:fs");
const { join, dirname } = require("node:path");

const root = join(__dirname, "..");
const patchesDir = join(__dirname, "patches");

let files = [];
try {
	files = readdirSync(patchesDir).filter((f) => f.endsWith(".patch")).sort();
} catch {
	process.exit(0); // no patches dir — nothing to do
}
if (files.length === 0) process.exit(0);

const git = spawnSync("git", ["--version"], { encoding: "utf8" });
if (git.status !== 0) {
	console.log("apply-patches: git not found — skipping sidebar patches (cosmetic)");
	process.exit(0);
}

let applied = 0;
let skipped = 0;
for (const file of files) {
	const patch = join(patchesDir, file);
	const check = spawnSync(
		"git",
		["apply", "--check", "--unsafe-paths", "--directory=.", patch],
		{ cwd: root, encoding: "utf8" },
	);
	if (check.status !== 0) {
		skipped += 1;
		console.log(`apply-patches: skip ${file} (already applied or version drift)`);
		continue;
	}
	const apply = spawnSync(
		"git",
		["apply", "--unsafe-paths", "--directory=.", patch],
		{ cwd: root, encoding: "utf8" },
	);
	if (apply.status !== 0) {
		skipped += 1;
		console.warn(`apply-patches: FAILED ${file}:\n${apply.stderr || apply.stdout}`);
		continue;
	}
	applied += 1;
	console.log(`apply-patches: applied ${file}`);
}
console.log(`apply-patches: ${applied} applied, ${skipped} skipped`);
process.exit(0);
