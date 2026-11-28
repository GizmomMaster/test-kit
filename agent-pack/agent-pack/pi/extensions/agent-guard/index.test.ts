/**
 * Integration self-test for agent-guard/index.ts with a stubbed pi/context.
 * Run from the pack root: node pi/extensions/agent-guard/index.test.ts
 *
 * Uses the real discoverAgents over ~/.pi/agent/agents — refresh the installed
 * copies first (cp dist/pi/agents/*.md ~/.pi/agent/agents/ or just start pi once).
 * Requires @earendil-works/pi-coding-agent to resolve from the pack root
 * (node_modules/@earendil-works junction into the local pi installation).
 */
import assert from "node:assert";

type Handler = (event: any, ctx: any) => any;
const handlers = new Map<string, Handler>();
const fakePi = {
	on: (name: string, h: Handler) => handlers.set(name, h),
	getFlag: (_n: string) => undefined,
	registerCommand: () => {},
	registerShortcut: () => {},
	registerFlag: () => {},
};

await import("./index.ts").then((m) => m.default(fakePi as any));

const toolCall = handlers.get("tool_call");
assert.ok(toolCall, "tool_call handler registered");

const childCtx = (cwd = "C:/tmp/repo"): any => ({
	cwd,
	sessionManager: {
		getCwd: () => cwd,
		getSessionName: () => "tech-writer#abc12345",
		getHeader: () => ({ parentSession: "parent.session" }),
	},
});

const mainCtx = (cwd = "C:/tmp/repo"): any => ({
	cwd,
	sessionManager: {
		getCwd: () => cwd,
		getSessionName: () => undefined,
		getHeader: () => null,
	},
});

let passed = 0;
const ok = (name: string, fn: () => void) => {
	try {
		fn();
		passed++;
	} catch (e) {
		console.error(`FAIL: ${name}\n`, e);
		process.exit(1);
	}
};

// --- unknown child agent -> fail-open
ok("unknown agent child session: bash unrestricted", () => {
	const ctx = childCtx();
	(ctx.sessionManager as any).getSessionName = () => "general-purpose#deadbeef";
	assert.strictEqual(toolCall({ toolName: "bash", input: { command: "rm -rf /" } }, ctx), undefined);
});

// --- tech-writer child session
ok("tech-writer: git status allowed", () => {
	const r = toolCall({ toolName: "bash", input: { command: "git status --short" } }, childCtx());
	assert.strictEqual(r, undefined);
});
ok("tech-writer: compound allowed", () => {
	const r = toolCall({ toolName: "bash", input: { command: "git status && dotnet test" } }, childCtx());
	assert.strictEqual(r, undefined);
});
ok("tech-writer: git push blocked", () => {
	const r = toolCall({ toolName: "bash", input: { command: "git push origin main" } }, childCtx());
	assert.ok(r?.block === true);
	assert.ok(String(r.reason).includes("agent-guard"));
});
ok("tech-writer: smuggled rm -rf via && blocked", () => {
	const r = toolCall({ toolName: "bash", input: { command: "git status && rm -rf /" } }, childCtx());
	assert.ok(r?.block === true);
});
ok("tech-writer: substitution blocked", () => {
	const r = toolCall({ toolName: "bash", input: { command: "git status $(evil)" } }, childCtx());
	assert.ok(r?.block === true);
});
ok("tech-writer: edit docs/** allowed", () => {
	const r = toolCall({ toolName: "edit", input: { path: "docs/plans/KEY/plan.md", edits: [] } }, childCtx());
	assert.strictEqual(r, undefined);
});
ok("tech-writer: edit README.md allowed (*.md)", () => {
	const r = toolCall({ toolName: "write", input: { path: "README.md", content: "x" } }, childCtx());
	assert.strictEqual(r, undefined);
});
ok("tech-writer: edit src/Program.cs blocked", () => {
	const r = toolCall({ toolName: "edit", input: { path: "src/Program.cs", edits: [] } }, childCtx());
	assert.ok(r?.block === true);
});
ok("tech-writer: absolute path outside docs blocked", () => {
	const r = toolCall({ toolName: "write", input: { path: "C:/tmp/repo/Program.cs", content: "x" } }, childCtx());
	assert.ok(r?.block === true);
});
ok("tech-writer: ../ escape blocked", () => {
	const r = toolCall({ toolName: "write", input: { path: "../evil.md", content: "x" } }, childCtx());
	assert.ok(r?.block === true);
});

// --- coder child session: dotnet/git allowed, shell-blocked command denied
ok("coder: dotnet build allowed", () => {
	const ctx = childCtx();
	(ctx.sessionManager as any).getSessionName = () => "coder#1a2b3c4d";
	const r = toolCall({ toolName: "bash", input: { command: "dotnet build src/Proj.csproj" } }, ctx);
	assert.strictEqual(r, undefined);
});
ok("coder: pip install blocked", () => {
	const ctx = childCtx();
	(ctx.sessionManager as any).getSessionName = () => "coder#1a2b3c4d";
	const r = toolCall({ toolName: "bash", input: { command: "pip install requests" } }, ctx);
	assert.ok(r?.block === true);
});

// --- code persona (shell: ["*"], no editPaths): everything allowed, delegation gated
ok("code persona: bash allow-all", () => {
	const ctx = mainCtx();
	(ctx.sessionManager as any).getSessionName = () => undefined;
	Object.defineProperty(process, "env", { value: { ...process.env }, writable: true });
	const r = toolCall({ toolName: "bash", input: { command: "anything --whatever" } }, ctx);
	assert.strictEqual(r, undefined);
});

console.log(`OK: ${passed} groups passed`);
