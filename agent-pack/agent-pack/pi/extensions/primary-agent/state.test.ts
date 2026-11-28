/**
 * Standalone self-test for primary-agent/state.ts (per-project pin map).
 * Run: node state.test.ts — exits non-zero on the first failure.
 */
import assert from "node:assert";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
	ACTIVE_FILE,
	cwdKey,
	readActiveForCwd,
	readLegacyPin,
	readPinForCwd,
	SENTINEL_OFF,
	writeActiveForCwd,
	writePinForCwd,
} from "./state.ts";

let passed = 0;
function ok(name: string, fn: () => void) {
	try {
		fn();
		passed++;
	} catch (e) {
		console.error(`FAIL: ${name}`);
		console.error(e);
		process.exit(1);
	}
}

function tmpAgentDir(): string {
	return fs.mkdtempSync(path.join(os.tmpdir(), "pa-state-test-"));
}

ok("unset cwd -> null (auto mode)", () => {
	const dir = tmpAgentDir();
	assert.strictEqual(readPinForCwd(dir, path.join(os.tmpdir(), "proj-a")), null);
});

ok("write + read roundtrip", () => {
	const dir = tmpAgentDir();
	const cwd = path.join(os.tmpdir(), "proj-a");
	writePinForCwd(dir, cwd, "teamlead");
	assert.strictEqual(readPinForCwd(dir, cwd), "teamlead");
});

ok("null write removes the entry (auto)", () => {
	const dir = tmpAgentDir();
	const cwd = path.join(os.tmpdir(), "proj-a");
	writePinForCwd(dir, cwd, "teamlead");
	writePinForCwd(dir, cwd, null);
	assert.strictEqual(readPinForCwd(dir, cwd), null);
});

ok('"none" sentinel roundtrips (off)', () => {
	const dir = tmpAgentDir();
	const cwd = path.join(os.tmpdir(), "proj-a");
	writePinForCwd(dir, cwd, SENTINEL_OFF);
	assert.strictEqual(readPinForCwd(dir, cwd), SENTINEL_OFF);
});

// The incident: two projects must not see each other's pins.
ok("pins are per-project isolated", () => {
	const dir = tmpAgentDir();
	const a = path.join(os.tmpdir(), "proj-a");
	const b = path.join(os.tmpdir(), "proj-b");
	writePinForCwd(dir, a, "harness-optimizer");
	assert.strictEqual(readPinForCwd(dir, b), null);
	assert.strictEqual(readPinForCwd(dir, a), "harness-optimizer");
});

ok("cwdKey normalizes separators and case (win32)", () => {
	if (process.platform !== "win32") return; // case-insensitive FS only
	assert.strictEqual(cwdKey("C:\\Repos\\X"), cwdKey("c:/repos/x"));
});

ok("corrupt json -> empty map, no throw", () => {
	const dir = tmpAgentDir();
	fs.writeFileSync(path.join(dir, "primary-agent.json"), "{ not json", "utf8");
	const cwd = path.join(os.tmpdir(), "proj-a");
	assert.strictEqual(readPinForCwd(dir, cwd), null);
	// a subsequent write repairs the map
	writePinForCwd(dir, cwd, "teamlead");
	assert.strictEqual(readPinForCwd(dir, cwd), "teamlead");
});

ok("write creates the agent dir if missing", () => {
	const dir = path.join(tmpAgentDir(), "nested", "agents");
	const cwd = path.join(os.tmpdir(), "proj-a");
	writePinForCwd(dir, cwd, "teamlead");
	assert.strictEqual(readPinForCwd(dir, cwd), "teamlead");
});

ok("legacy pin: value surfaced, not applied by readPinForCwd", () => {
	const dir = tmpAgentDir();
	assert.strictEqual(readLegacyPin(dir), null);
	fs.writeFileSync(path.join(dir, "primary-agent.txt"), "teamlead", "utf8");
	assert.strictEqual(readLegacyPin(dir), "teamlead");
	assert.strictEqual(readPinForCwd(dir, path.join(os.tmpdir(), "proj-a")), null);
});

// ── active map (Atelier AGENT panel feed) ──

ok("active: missing file -> null", () => {
	const dir = tmpAgentDir();
	assert.strictEqual(readActiveForCwd(dir, path.join(os.tmpdir(), "proj-a")), null);
});

ok("active: write + read roundtrip", () => {
	const dir = tmpAgentDir();
	const cwd = path.join(os.tmpdir(), "proj-a");
	writeActiveForCwd(dir, cwd, "code");
	assert.strictEqual(readActiveForCwd(dir, cwd), "code");
});

ok("active: null write removes the entry", () => {
	const dir = tmpAgentDir();
	const cwd = path.join(os.tmpdir(), "proj-a");
	writeActiveForCwd(dir, cwd, "code");
	writeActiveForCwd(dir, cwd, null);
	assert.strictEqual(readActiveForCwd(dir, cwd), null);
	assert.ok(!fs.existsSync(path.join(dir, ACTIVE_FILE)) === false); // file kept, entry removed
});

ok("active: per-project isolated (no cross-session leak)", () => {
	const dir = tmpAgentDir();
	const a = path.join(os.tmpdir(), "proj-a");
	const b = path.join(os.tmpdir(), "proj-b");
	writeActiveForCwd(dir, a, "harness-optimizer");
	assert.strictEqual(readActiveForCwd(dir, b), null);
	assert.strictEqual(readActiveForCwd(dir, a), "harness-optimizer");
});

ok("active: corrupt json -> null, write repairs", () => {
	const dir = tmpAgentDir();
	fs.writeFileSync(path.join(dir, ACTIVE_FILE), "{ not json", "utf8");
	const cwd = path.join(os.tmpdir(), "proj-a");
	assert.strictEqual(readActiveForCwd(dir, cwd), null);
	writeActiveForCwd(dir, cwd, "code");
	assert.strictEqual(readActiveForCwd(dir, cwd), "code");
});

ok("active: pin map and active map are independent files", () => {
	const dir = tmpAgentDir();
	const cwd = path.join(os.tmpdir(), "proj-a");
	writePinForCwd(dir, cwd, "teamlead");
	writeActiveForCwd(dir, cwd, "code");
	assert.strictEqual(readPinForCwd(dir, cwd), "teamlead");
	assert.strictEqual(readActiveForCwd(dir, cwd), "code");
});

console.log(`state.test.ts: ${passed} passed`);
