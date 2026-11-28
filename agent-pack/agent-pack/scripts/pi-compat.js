// agent-pack: pi version compatibility — shared pure logic.
//
// The pack declares the pi versions it is built and tested against in
// package.json ("piCompat", e.g. ">=0.99.1"). Two consumers check the running
// pi version against that range:
//   - scripts/check-pi-version.js at npm preinstall (the install/update log);
//   - pi/extensions/deps-guard/index.ts (ensurePiVersion) at every session
//     start — the guaranteed path for local-path installs and pack updates
//     (`pi update --extensions`),
//     where npm never re-runs. Keep both warning texts aligned.
//
// Warning-only by design: an incompatible pi still gets the pack installed
// (removing it would be worse), the human decides after seeing the warning.
// A missing/unreadable version or an unparsable range is NOT a mismatch —
// best-effort silence, no false alarms.
"use strict";

const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

/** Parse "v?X.Y.Z(-suffix)" into [major, minor, patch]; null when not a semver core. */
function parseVersion(v) {
	const m = String(v ?? "").match(/v?(\d+)\.(\d+)\.(\d+)/);
	return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : null;
}

/** Numeric compare of two X.Y.Z triples (sign of a-b). Callers parse first. */
function compareVersions(a, b) {
	for (let i = 0; i < 3; i++) {
		if (a[i] !== b[i]) return a[i] - b[i];
	}
	return 0;
}

/**
 * Minimal semver-range check. Supported tokens (whitespace separated):
 * ">=x.y.z", ">x.y.z", "<=x.y.z", "<x.y.z", "=x.y.z"/"x.y.z". Prerelease
 * suffixes on the VERSION side are ignored (core triple compared).
 * Tokens without a parsable bound are skipped; a range with no parsable bound
 * at all counts as satisfied (never warn on our own misconfiguration).
 */
function satisfies(version, range) {
	const v = parseVersion(version);
	if (!v) return false; // unparsable input is never "satisfied"; callers guard
	// probe results against null BEFORE treating a false as a real mismatch
	let constraints = 0;
	for (const raw of String(range ?? "").trim().split(/\s+/)) {
		const m = raw.match(/^(>=|<=|>|<|=)?\s*v?(\d+)\.(\d+)\.(\d+)$/);
		if (!m) continue;
		constraints += 1;
		const op = m[1] || "=";
		const target = [Number(m[2]), Number(m[3]), Number(m[4])];
		const c = compareVersions(v, target);
		const ok =
			op === ">=" ? c >= 0 :
			op === ">" ? c > 0 :
			op === "<=" ? c <= 0 :
			op === "<" ? c < 0 :
			c === 0;
		if (!ok) return false;
	}
	// Reaching here: every parsed constraint held. A range without any
	// parseable constraint counts as satisfied too (config errors must not
	// produce false incompatibility alarms).
	return true;
}

/** Read the declared range from the pack package.json; null when absent/broken. */
function loadRequiredRange(packRoot) {
	try {
		const pkg = JSON.parse(fs.readFileSync(path.join(packRoot, "package.json"), "utf8"));
		return typeof pkg.piCompat === "string" && pkg.piCompat.trim() !== "" ? pkg.piCompat.trim() : null;
	} catch {
		return null;
	}
}

function shell(command, timeoutMs) {
	// Route through the platform shell: pi/npm shims are .cmd batch files on
	// Windows, which CreateProcess cannot launch directly (EINVAL since the
	// CVE-2024-27980 hardening).
	const isWin = process.platform === "win32";
	try {
		const r = spawnSync(isWin ? "cmd.exe" : "sh", isWin ? ["/d", "/s", "/c", command] : ["-c", command], {
			encoding: "utf8",
			timeout: timeoutMs,
			stdio: ["ignore", "pipe", "pipe"],
		});
		return `${r.stdout ?? ""}${r.stderr ?? ""}`;
	} catch {
		return "";
	}
}

/**
 * Best-effort probe of the pi version this machine runs:
 * 1) `pi --version` on PATH (authoritative — the binary humans actually run);
 * 2) global npm root + @earendil-works/pi-coding-agent/package.json.
 * Returns "X.Y.Z" or null (null => caller must stay silent, never warn).
 */
function probePiVersion() {
	const out = shell("pi --version", 3000);
	const m = out.match(/(\d+)\.(\d+)\.(\d+)/);
	if (m) return `${m[1]}.${m[2]}.${m[3]}`;
	try {
		const lines = shell("npm root -g", 5000).trim().split(/\r?\n/).filter(Boolean);
		const globalRoot = lines[lines.length - 1];
		if (globalRoot) {
			const pj = path.join(globalRoot, "@earendil-works", "pi-coding-agent", "package.json");
			const pv = parseVersion(JSON.parse(fs.readFileSync(pj, "utf8")).version);
			if (pv) return `${pv[0]}.${pv[1]}.${pv[2]}`;
		}
	} catch {
		/* best effort */
	}
	return null;
}

if (require.main === module) {
	// Self-test sanity line (run: node scripts/pi-compat.js)
	const selfTest = [
		satisfies("0.99.1", ">=0.99.1") === true,
		satisfies("0.98.0", ">=0.99.1") === false,
		satisfies("1.2.0", ">=0.99.1 <2.0.0") === true,
		satisfies("2.0.0", ">=0.99.1 <2.0.0") === false,
		satisfies("0.99.1-canary.3", ">=0.99.1") === true,
		// unparsable INPUT version => "not satisfied"; callers null-check
		// parseVersion() before treating false as a real mismatch
		satisfies("garbage", ">=0.99.1") === false,
		parseVersion("0.99.1")?.join(".") === "0.99.1",
		parseVersion("not-a-version") === null,
	];
	console.log(selfTest.every(Boolean) ? "pi-compat self-test OK" : "pi-compat self-test FAILED");
	process.exitCode = selfTest.every(Boolean) ? 0 : 1;
}

module.exports = { parseVersion, compareVersions, satisfies, loadRequiredRange, probePiVersion };
