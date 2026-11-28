/**
 * Standalone self-test for todo-drift/drift.ts. Run: node drift.test.ts
 * Exits non-zero on the first failure.
 */
import assert from "node:assert";
import {
	DRIFT_THRESHOLD,
	INJECT_COOLDOWN,
	MAX_INJECTIONS_PER_RUN,
	buildReminder,
	cleanSubject,
	freshSession,
	onRunStart,
	onTodoResult,
	onToolResult,
	normalizeSnapshot,
	type DriftTask,
} from "./drift.ts";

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

const snap = (tasks: Array<[id: number, status: string, subject?: string]>) => ({
	tasks: tasks.map(([id, status, subject]) => ({ id, status, subject: subject ?? `subject-${id}` })),
	nextId: tasks.length ? Math.max(...tasks.map((t) => t[0])) + 1 : 1,
});

const work = (s: ReturnType<typeof freshSession>, n: number): string[] =>
	Array.from({ length: n }, () => onToolResult(s));

// --- normalizeSnapshot
ok("valid snapshot accepted", () => {
	const r = normalizeSnapshot({ tasks: [{ id: 1, status: "pending", subject: "x" }], nextId: 2 });
	assert.ok(r && r.tasks.length === 1 && r.nextId === 2);
});
ok("malformed details rejected", () => {
	assert.strictEqual(normalizeSnapshot(null), null);
	assert.strictEqual(normalizeSnapshot({}), null);
	assert.strictEqual(normalizeSnapshot({ tasks: [], nextId: "nope" }), null);
	assert.strictEqual(normalizeSnapshot({ tasks: [{ id: 1 }, { id: 2, status: "pending" }], nextId: 3 })?.tasks.length, 1);
});

// --- no todos used -> never nudges
ok("silent when todo unused", () => {
	const s = freshSession();
	work(s, 50);
	assert.strictEqual(onToolResult(s), undefined);
});

// --- threshold + cooldown + per-run cap
ok("first reminder at threshold", () => {
	const s = freshSession();
	onTodoResult(s, snap([[1, "in_progress"]]));
	for (let i = 0; i < DRIFT_THRESHOLD - 1; i++) assert.strictEqual(onToolResult(s), undefined);
	const r = onToolResult(s);
	assert.ok(r && r.includes("#1"));
});
ok("cooldown suppresses, then re-fires", () => {
	const s = freshSession();
	onTodoResult(s, snap([[1, "in_progress"]]));
	work(s, DRIFT_THRESHOLD - 1);
	assert.ok(onToolResult(s)); // #1 at since=8
	for (let i = 0; i < INJECT_COOLDOWN - 1; i++) assert.strictEqual(onToolResult(s), undefined);
	assert.ok(onToolResult(s)); // #2 at since=16
});
ok("per-run cap", () => {
	const s = freshSession();
	onTodoResult(s, snap([[1, "in_progress"]]));
	work(s, DRIFT_THRESHOLD - 1);
	let fired = 0;
	for (let i = 0; i < MAX_INJECTIONS_PER_RUN * (INJECT_COOLDOWN + 1); i++) if (onToolResult(s)) fired++;
	assert.strictEqual(fired, MAX_INJECTIONS_PER_RUN);
});
ok("onRunStart re-arms for a still-drifted list", () => {
	const s = freshSession();
	onTodoResult(s, snap([[1, "in_progress"]]));
	work(s, DRIFT_THRESHOLD - 1 + INJECT_COOLDOWN * (MAX_INJECTIONS_PER_RUN - 1) + INJECT_COOLDOWN); // исчерпан cap
	assert.strictEqual(onToolResult(s), undefined);
	onRunStart(s);
	work(s, INJECT_COOLDOWN);
	assert.ok(onToolResult(s)); // дрейф продолжился — напомнить снова
});

// --- reset & completion
ok("todo result resets the counter", () => {
	const s = freshSession();
	onTodoResult(s, snap([[1, "in_progress"]]));
	work(s, DRIFT_THRESHOLD - 1);
	assert.ok(onTodoResult(s, snap([[1, "completed"]])));
	assert.strictEqual(onToolResult(s), undefined);
});
ok("all completed -> silent forever", () => {
	const s = freshSession();
	onTodoResult(s, snap([[1, "completed"], [2, "deleted"]]));
	work(s, 60);
	assert.strictEqual(onToolResult(s), undefined);
});
ok("invalid todo details keep previous snapshot", () => {
	const s = freshSession();
	onTodoResult(s, snap([[1, "in_progress"]]));
	assert.strictEqual(onTodoResult(s, { nonsense: true }), false);
	assert.ok(s.snap && s.snap.tasks.length === 1);
});

// --- reminder text
ok("lists open tasks with ids and statuses", () => {
	const open: DriftTask[] = [{ id: 3, status: "pending", subject: "a" }, { id: 4, status: "in_progress", subject: "b" }];
	const r = buildReminder(open);
	assert.ok(r.includes("#3") && r.includes("[pending]") && r.includes("#4") && r.includes("[in_progress]"));
	assert.ok(r.includes("2 task(s)"));
});
ok("caps the listed tasks", () => {
	const many = Array.from({ length: 9 }, (_, i) => ({ id: i + 1, status: "pending" as const, subject: `t${i}` }));
	const r = buildReminder(many);
	assert.ok(r.includes("… and 4 more"));
	assert.ok(!r.includes("#9"));
});
ok("cleans control chars and truncates long subjects", () => {
	assert.strictEqual(cleanSubject("abc\x00def\x1b[31m red"), "abc def [31m red");
	assert.ok(!cleanSubject("x\u0007y").includes("\u0007"));
	const long = "с ".repeat(80).trim();
	assert.ok(cleanSubject(long).length <= 60);
	assert.ok(cleanSubject(long).endsWith("…"));
});

console.log(`OK: ${passed} groups passed`);
