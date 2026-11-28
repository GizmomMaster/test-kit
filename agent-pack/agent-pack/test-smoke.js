#!/usr/bin/env node
/**
 * agent-pack smoke test. Run: node test-smoke.js
 * Verifies pi package integrity: manifest, dist mirrors, the atelier sidebar
 * bridge (pi-atelier-sidebar-only + atelier-panel runner data feed), and the
 * kilo plugin artifacts (loader + agents.json/commands.json vs dist md).
 * Never silent: any skip counts as a failure.
 */
"use strict";

const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const crypto = require("node:crypto");
const { spawnSync } = require("node:child_process");
const { pathToFileURL } = require("node:url");

const ROOT = __dirname;
let failures = 0;
const ok = (msg) => console.log(`  PASS  ${msg}`);
const fail = (msg) => {
	failures += 1;
	console.error(`  FAIL  ${msg}`);
};

function check(name, cond, detail) {
	if (cond) ok(name);
	else fail(detail ? `${name} — ${detail}` : name);
	return Boolean(cond);
}

// TS syntax check. Node 24.x `--check` ignores --experimental-strip-types (any type
// annotation fails as a SyntaxError), so strip types via node:module first and
// `--check` the result as ESM. Older Node without stripTypeScriptTypes: legacy path.
function checkTsSyntax(file) {
	const { stripTypeScriptTypes } = require("node:module");
	if (typeof stripTypeScriptTypes !== "function") {
		return spawnSync(process.execPath, ["--experimental-strip-types", "--check", file], { encoding: "utf8" });
	}
	let js;
	const emitWarning = process.emitWarning;
	process.emitWarning = (w, ...rest) => {
		const type = typeof rest[0] === "string" ? rest[0] : rest[0]?.type;
		if (type !== "ExperimentalWarning") emitWarning.call(process, w, ...rest);
	};
	try {
		js = stripTypeScriptTypes(fs.readFileSync(file, "utf8"));
	} catch (e) {
		return { status: 1, stderr: `${file}: ${e.message}` };
	} finally {
		process.emitWarning = emitWarning;
	}
	const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "agent-pack-smoke-ts-"));
	const out = path.join(tmp, `${path.basename(file, ".ts")}.mjs`);
	try {
		fs.writeFileSync(out, js);
		const r = spawnSync(process.execPath, ["--check", out], { encoding: "utf8" });
		return { status: r.status, stderr: (r.stderr || "").split(out).join(file) };
	} finally {
		fs.rmSync(tmp, { recursive: true, force: true });
	}
}

// bash resolution for `bash -n` syntax checks: on Windows, PATH usually
// resolves `bash` to the WSL launcher (C:\Windows\system32\bash.exe), which
// runs the default WSL distro — commonly docker-desktop, a minimal busybox
// environment without /bin/bash (execvpe /bin/bash failed 2). Prefer Git
// Bash; SMOKE_BASH env var overrides.
function resolveBash() {
	if (process.platform !== "win32") return "bash";
	const candidates = [
		process.env.SMOKE_BASH,
		"C:\\Program Files\\Git\\bin\\bash.exe",
		"C:\\Program Files\\Git\\usr\\bin\\bash.exe",
		"C:\\Program Files (x86)\\Git\\bin\\bash.exe",
	].filter(Boolean);
	for (const c of candidates) {
		if (fs.existsSync(c)) return c;
	}
	return "bash";
}
const BASH = resolveBash();

function read(p) {
	return fs.readFileSync(path.join(ROOT, p), "utf8");
}

function walk(dir, acc = []) {
	for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
		const p = path.join(dir, e.name);
		if (e.isDirectory()) walk(p, acc);
		else acc.push(p);
	}
	return acc;
}

console.log("== package.json: pi manifest ==");
let pkg;
try {
	pkg = JSON.parse(read("package.json"));
} catch (e) {
	fail(`package.json does not parse: ${e.message}`);
	process.exit(1);
}
const exts = pkg.pi?.extensions ?? [];
const EXPECTED_EXTS = [
	"./dist/pi/extensions/install-guard",
	"./dist/pi/extensions/deps-guard",
	"./dist/pi/extensions/atelier-panel",
	"./dist/pi/extensions/startup-header",
	"./dist/pi/extensions/primary-agent",
	"./dist/pi/extensions/agent-guard",
	"./dist/pi/extensions/python-guard",
	"./dist/pi/extensions/file-mutation-guard",
	"./dist/pi/extensions/provider-setup",
	"./dist/pi/extensions/tools",
	"./dist/pi/extensions/todo-drift",
	"node_modules/pi-atelier-sidebar-only/extensions",
	"node_modules/@ian-pascoe/pi-lsp/src/index.ts",
	"node_modules/@juicesharp/rpiv-todo/index.ts",
	"node_modules/@juicesharp/rpiv-ask-user-question/index.ts",
	"node_modules/pi-subagents/index.js",
];
check(
	"pi.extensions: 15 entries — 10 dist extensions + 5 bundled",
	JSON.stringify(exts) === JSON.stringify(EXPECTED_EXTS),
	`actual: ${JSON.stringify(exts)}`,
);
check(
	"bundled dependencies declared and pinned",
	pkg.dependencies?.["pi-atelier-sidebar-only"] === "0.10.0-sidebar.2" &&
		pkg.dependencies?.["@ian-pascoe/pi-lsp"] === "0.15.5" &&
		pkg.dependencies?.["@juicesharp/rpiv-todo"] === "2.15.0" &&
		pkg.dependencies?.["@juicesharp/rpiv-ask-user-question"] === "2.15.0" &&
		pkg.dependencies?.["pi-subagents"] === "0.88.0" &&
		Array.from((pkg.bundledDependencies ?? [])).sort().join(",") ===
			"@ian-pascoe/pi-lsp,@juicesharp/rpiv-ask-user-question,@juicesharp/rpiv-todo,pi-atelier-sidebar-only,pi-subagents",
	`deps=${JSON.stringify(pkg.dependencies)} bundled=${JSON.stringify(pkg.bundledDependencies)}`,
);
check(
	"skills/prompts present in the manifest (adapter skills gone with the adapter)",
	Array.isArray(pkg.pi?.skills) && pkg.pi.skills.includes("./skills") && pkg.pi.skills.includes("node_modules/@ian-pascoe/pi-lsp/skills") && (pkg.pi.prompts ?? []).includes("./dist/pi/prompts"),
);
check(
	"postinstall chains apply-patches + setup-mcp + setup-subagents + setup-instructions (default MCP server into the built-in mcp.json, disable built-in pi agents, pi global AGENTS.md)",
	read("package.json").includes('"postinstall": "node scripts/apply-patches.js && node scripts/setup-mcp.js && node scripts/setup-subagents.js && node scripts/setup-instructions.js"') &&
		read("package.json").includes('"preinstall": "node scripts/check-pi-version.js"') &&
		fs.existsSync(path.join(ROOT, "scripts", "setup-mcp.js")) &&
		fs.existsSync(path.join(ROOT, "scripts", "setup-subagents.js")) &&
		fs.existsSync(path.join(ROOT, "scripts", "setup-instructions.js")) &&
		fs.existsSync(path.join(ROOT, "scripts", "check-pi-version.js")) &&
		fs.existsSync(path.join(ROOT, "scripts", "pi-compat.js")),
	"package.json scripts.postinstall + scripts.preinstall / setup-* / check-pi-version.js / pi-compat.js",
);

// setup-mcp.js behavioral smoke: built-in mcp.json merge + stale marker
// cleanup on a throwaway HOME so the real ~/.pi files are never touched.
{
	const osMod = require("node:os");
	const rootTmp = path.join(osMod.tmpdir(), `agent-pack-setupmcp-${process.pid}`);
	const fakeHome = path.join(rootTmp, "home");
	const mcpJson = path.join(fakeHome, ".pi", "agent", "mcp.json");
	const settings = path.join(fakeHome, ".pi", "agent", "settings.json");
	const runSetupMcp = (home = fakeHome) => {
		const env = { ...process.env };
		if (process.platform === "win32") {
			env.USERPROFILE = home;
			delete env.HOMEDRIVE;
			delete env.HOMEPATH;
		} else {
			env.HOME = home;
		}
		return spawnSync(process.execPath, [path.join(ROOT, "scripts", "setup-mcp.js")], { encoding: "utf8", env });
	};
	try {
		let r = runSetupMcp(); // files absent -> mcp.json created with the default servers
		let cfg = JSON.parse(fs.readFileSync(mcpJson, "utf8"));
		check(
			"setup-mcp: creates ~/.pi/agent/mcp.json with microsoft-learn AND abdt-mcp (exposure direct) when absent",
			r.status === 0 &&
				cfg.mcpServers["microsoft-learn"].url === "https://learn.microsoft.com/api/mcp" &&
				cfg.mcpServers["microsoft-learn"].exposure === "direct" &&
				cfg.mcpServers["abdt-mcp"].url === "https://llm-mcp-server-back.dev.akbars.ru/mcp" &&
				cfg.mcpServers["abdt-mcp"].exposure === "direct",
			JSON.stringify(cfg),
		);
		// stale adapter-era marker -> removed on the same run, foreign keys kept
		fs.mkdirSync(path.dirname(settings), { recursive: true });
		fs.writeFileSync(settings, JSON.stringify({ theme: "system", extensions: ["-builtin:mcp", "some-other-pkg"] }, null, 2) + String.fromCharCode(10));
		r = runSetupMcp();
		cfg = JSON.parse(fs.readFileSync(settings, "utf8"));
		check(
			"setup-mcp: removes the stale -builtin:mcp marker, keeps foreign entries/keys",
			r.status === 0 && JSON.stringify(cfg.extensions) === JSON.stringify(["some-other-pkg"]) && cfg.theme === "system",
			JSON.stringify(cfg),
		);
		const beforeMcp = fs.readFileSync(mcpJson, "utf8"); // entry present -> byte-identical rerun
		const beforeSettings = fs.readFileSync(settings, "utf8");
		r = runSetupMcp();
		check(
			"setup-mcp: idempotent when the server entry exists and the marker is gone",
			r.status === 0 && fs.readFileSync(mcpJson, "utf8") === beforeMcp && fs.readFileSync(settings, "utf8") === beforeSettings,
		);
		fs.writeFileSync(mcpJson, JSON.stringify({ mcpServers: { "microsoft-learn": { url: "https://example.com/mcp", enabled: false }, "abdt-mcp": { url: "https://my-wiki.example/mcp" } } }, null, 2) + String.fromCharCode(10));
		r = runSetupMcp();
		cfg = JSON.parse(fs.readFileSync(mcpJson, "utf8"));
		check(
			"setup-mcp: existing entries (any fields, incl. enabled:false / custom url) left untouched for both servers",
			r.status === 0 && cfg.mcpServers["microsoft-learn"].enabled === false && cfg.mcpServers["microsoft-learn"].url === "https://example.com/mcp" && cfg.mcpServers["abdt-mcp"].url === "https://my-wiki.example/mcp",
		);
		const corrupt = "{ definitely not json"; // corrupt -> never clobbered
		fs.writeFileSync(mcpJson, corrupt);
		r = runSetupMcp();
		check("setup-mcp: corrupt mcp.json left untouched, still exit 0", r.status === 0 && fs.readFileSync(mcpJson, "utf8") === corrupt);
	} catch (e) {
		fail(`setup-mcp smoke crashed: ${e.message}`);
	} finally {
		fs.rmSync(rootTmp, { recursive: true, force: true });
	}
}

// check-pi-version.js / pi-compat.js: pure range logic + behavior on a fake
// `pi` shim on PATH (real pi is never spawned; its version is irrelevant here).
console.log("== pi version guard (piCompat) ==");
{
	const compat = require(path.join(ROOT, "scripts", "pi-compat.js"));
	const cases = [
		["0.99.1", ">=0.99.1", true],
		["0.99.0", ">=0.99.1", false],
		["1.0.0", ">=0.99.1", true],
		["1.2.0", ">=0.99.1 <2.0.0", true],
		["2.0.0", ">=0.99.1 <2.0.0", false],
		["0.99.1-canary.3", ">=0.99.1", true],
		["v1.2.3", ">=1.2.3", true],
		["garbage", ">=0.99.1", false], // callers null-check parseVersion before warning
	];
	check(
		"pi-compat: satisfies() truth table",
		cases.every(([v, r, want]) => compat.satisfies(v, r) === want),
		cases.filter(([v, r, want]) => compat.satisfies(v, r) !== want).map(([v, r]) => `${v} vs ${r}`).join(", "),
	);
	check("pi-compat: package.json declares piCompat range", typeof compat.loadRequiredRange(ROOT) === "string" && compat.loadRequiredRange(ROOT).startsWith(">="), String(compat.loadRequiredRange(ROOT)));

	const osMod = require("node:os");
	const shimDir = path.join(osMod.tmpdir(), `agent-pack-piver-${process.pid}`);
	fs.mkdirSync(shimDir, { recursive: true });
	const isWin = process.platform === "win32";
	const shimPath = path.join(shimDir, isWin ? "pi.cmd" : "pi");
	const runCheck = (shimOutput) => {
		if (shimOutput === null) fs.rmSync(shimPath, { force: true });
		else fs.writeFileSync(shimPath, isWin ? `@echo off\r\necho ${shimOutput}\r\n` : `#!/bin/sh\necho "${shimOutput}"\n`, { mode: 0o755 });
		const env = { ...process.env, PATH: shimDir + path.delimiter + (process.env.PATH ?? "") };
		return spawnSync(process.execPath, [path.join(ROOT, "scripts", "check-pi-version.js")], { encoding: "utf8", env, timeout: 60000 });
	};
	try {
		let r = runCheck("0.90.0"); // shim older than the declared range
		check("pi-version guard: warns on incompatible pi", r.status === 0 && /НЕСОВМЕДИМОСТЬ|несовмест/i.test(`${r.stdout ?? ""}${r.stderr ?? ""}`), `exit=${r.status} out=${(r.stdout ?? "").slice(0, 120)}`);
		r = runCheck("99.0.0");
		check("pi-version guard: silent on newer pi", r.status === 0 && !/НЕСОВМЕДИМОСТЬ|несовмест/i.test(`${r.stdout ?? ""}${r.stderr ?? ""}`), r.stdout ?? r.stderr ?? "");
		r = runCheck(null); // no pi shim at all -> skip silently, never fail install
		check("pi-version guard: no pi detected -> silent skip, exit 0", r.status === 0 && !/НЕСОВМЕДИМОСТЬ|несовмест/i.test(`${r.stdout ?? ""}${r.stderr ?? ""}`), `exit=${r.status} out=${(r.stdout ?? "").slice(0, 200)}`);
	} finally {
		fs.rmSync(shimDir, { recursive: true, force: true });
	}
}

console.log("== dependencies installed ==");
const sidebarFile = path.join(ROOT, "node_modules", "pi-atelier-sidebar-only", "extensions", "index.ts");
check("node_modules/pi-atelier-sidebar-only/extensions/index.ts exists", fs.existsSync(sidebarFile), "run npm install");
const lspEntry = path.join(ROOT, "node_modules", "@ian-pascoe", "pi-lsp", "src", "index.ts");
check("node_modules/@ian-pascoe/pi-lsp/src/index.ts exists", fs.existsSync(lspEntry), "run npm install");
const todoEntry = path.join(ROOT, "node_modules", "@juicesharp", "rpiv-todo", "index.ts");
check("node_modules/@juicesharp/rpiv-todo/index.ts exists", fs.existsSync(todoEntry), "run npm install");
const askEntry = path.join(ROOT, "node_modules", "@juicesharp", "rpiv-ask-user-question", "index.ts");
check("node_modules/@juicesharp/rpiv-ask-user-question/index.ts exists", fs.existsSync(askEntry), "run npm install");
const subagentsEntry = path.join(ROOT, "node_modules", "pi-subagents", "index.js");
check("node_modules/pi-subagents/index.js exists", fs.existsSync(subagentsEntry), "run npm install");
for (const [entry, depName] of [[todoEntry, "@juicesharp/rpiv-todo"], [askEntry, "@juicesharp/rpiv-ask-user-question"], [subagentsEntry, "pi-subagents"]]) {
	if (fs.existsSync(entry)) {
		const dep = path.join(ROOT, "node_modules", ...depName.split("/"), "package.json");
		const installed = JSON.parse(fs.readFileSync(dep, "utf8")).version;
		check(
			`installed ${depName} matches the pinned version`,
			installed === pkg.dependencies?.[depName],
			`installed ${installed} vs pinned ${pkg.dependencies?.[depName]}`,
		);
	}
}
check(
	".npmrc does not pull pi peer dependencies (legacy-peer-deps)",
	fs.existsSync(path.join(ROOT, ".npmrc")) && read(".npmrc").includes("legacy-peer-deps=true"),
);
if (fs.existsSync(sidebarFile)) {
	const sidebar = fs.readFileSync(sidebarFile, "utf8");
	check("Atelier registers the /atelier control center", sidebar.includes("/atelier"));
}
// our data bridge into Atelier panels (pack extension).
const bridgeFile = path.join(ROOT, "pi", "extensions", "atelier-panel", "index.ts");
if (check("bridge pi/extensions/atelier-panel/index.ts exists", fs.existsSync(bridgeFile))) {
	const bridge = fs.readFileSync(bridgeFile, "utf8");
	check(
		"bridge does not register a Sub-agents panel (Atelier ACTIVITY shows subagents)",
		!bridge.includes('events.on("subagents:') && !bridge.includes('"Sub-agents"') &&
			bridge.includes("LEGACY_AGENTS_ID"),
	);
	check(
		"bridge speaks the Atelier panel protocol",
		bridge.includes('"pi-atelier:sidebar-panels"') &&
			bridge.includes('type: "register"') &&
			bridge.includes('type: "unregister"') &&
			bridge.includes('ev.type === "discover"'),
	);
	check(
		"bridge auto-enables panels in the Atelier config",
		bridge.includes("sidebarPanelLayout") &&
			bridge.includes("pi-atelier.json") &&
			bridge.includes("ensureLayoutEntries"),
	);
	check(
		"bridge derives MCP status from builtin tools with config fallbacks",
		bridge.includes('mcp__') && bridge.includes("getAllTools") && bridge.includes("mcpServers") && bridge.includes("mcp.json"),
	);
	check(
		"bridge shows LSP from settings.json lsp key (@ian-pascoe) + pi-lsp.json legacy",
		bridge.includes("pi-lsp.json") && bridge.includes("settings.json") && bridge.includes("lsp.json") && bridge.includes("commandExists"),
	);
	check(
		"bridge creates logo/mcp/lsp panels",
		bridge.includes('`${SOURCE}:logo`') && bridge.includes('`${SOURCE}:mcp`') && bridge.includes('`${SOURCE}:lsp`'),
	);
}

console.log("== dist: mirrors and checksum manifest ==");
check("dist/ generated", fs.existsSync(path.join(ROOT, "dist")), "run pwsh -File scripts/generate.ps1");
check("dist-manifest.sha256 exists", fs.existsSync(path.join(ROOT, "dist-manifest.sha256")));
if (fs.existsSync(path.join(ROOT, "dist"))) {
	// every pi/extensions dir must be mirrored in dist/pi/extensions
	const srcRoot = path.join(ROOT, "pi", "extensions");
	for (const entry of fs.readdirSync(srcRoot)) {
		check(
			`dist/pi/extensions/${entry} — mirror exists`,
			fs.existsSync(path.join(ROOT, "dist", "pi", "extensions", entry)),
			"run pwsh -File scripts/generate.ps1",
		);
	}
	// verify sums from dist-manifest.sha256 (sha256sum format: "<hex>  <path>")
	const manifest = read("dist-manifest.sha256")
		.split("\n")
		.map((l) => l.trim())
		.filter(Boolean);
	const wanted = manifest.filter((l) => l.includes("package.json") || l.includes("pi/extensions/"));
	check("manifest covers package.json and pi/extensions", wanted.length > 5, `entries: ${wanted.length}`);
	let mismatch = 0;
	for (const line of wanted) {
		const m = line.match(/^([0-9a-f]{64})\s+(.+)$/);
		if (!m) continue;
		const p = path.join(ROOT, ...m[2].split("/"));
		if (!fs.existsSync(p)) {
			mismatch += 1;
			continue;
		}
		const actual = crypto.createHash("sha256").update(fs.readFileSync(p)).digest("hex");
		if (actual !== m[1]) mismatch += 1;
	}
	check("manifest sums match actual files", mismatch === 0, `mismatches: ${mismatch}`);
}

console.log("== claude-plugin: manifest ==");
{
	// plugin.json + marketplace.json must parse, agents/commands lists must
	// enumerate existing non-empty dist/claude files (the plugin validator does
	// not resolve globs — explicit .md paths are the contract), mcp server must
	// be present, and plugin version must follow package.json.
	check(".claude-plugin/plugin.json exists", fs.existsSync(path.join(ROOT, ".claude-plugin", "plugin.json")));
	check(".claude-plugin/marketplace.json exists", fs.existsSync(path.join(ROOT, ".claude-plugin", "marketplace.json")));
	let plugin;
	try {
		plugin = JSON.parse(read(".claude-plugin/plugin.json"));
		ok("plugin.json parses");
	} catch (e) {
		fail(`plugin.json does not parse: ${e.message}`);
		plugin = {};
	}
	try {
		JSON.parse(read(".claude-plugin/marketplace.json"));
		ok("marketplace.json parses");
	} catch (e) {
		fail(`marketplace.json does not parse: ${e.message}`);
	}
	const resolved = (relPath) => {
		const exists = fs.existsSync(path.join(ROOT, ...relPath.replace(/^\.\//, "").split("/")));
		const nonEmpty = exists && fs.statSync(path.join(ROOT, ...relPath.replace(/^\.\//, "").split("/"))).size > 0;
		return exists && nonEmpty;
	};
	const badAgents = (plugin.agents ?? []).filter((a) => !resolved(a));
	check(
		`plugin.json agents: all ${(plugin.agents ?? []).length} paths resolve to non-empty .md files`,
		(plugin.agents ?? []).length > 0 && badAgents.length === 0,
		`missing: ${badAgents.join(", ") || "(none)"}`,
	);
	const badCommands = (plugin.commands ?? []).filter((c) => !resolved(c));
	check(
		`plugin.json commands: all ${(plugin.commands ?? []).length} paths resolve to non-empty .md files`,
		(plugin.commands ?? []).length > 0 && badCommands.length === 0,
		`missing: ${badCommands.join(", ") || "(none)"}`,
	);
	// lists must match dist/claude contents 1:1 (drift = hand-edited manifest or stale lists)
	const distAgents = fs.existsSync(path.join(ROOT, "dist", "claude", "agents"))
		? fs.readdirSync(path.join(ROOT, "dist", "claude", "agents")).filter((f) => f.endsWith(".md")).map((f) => `./dist/claude/agents/${f}`).sort()
		: [];
	const distCommands = fs.existsSync(path.join(ROOT, "dist", "claude", "commands"))
		? fs.readdirSync(path.join(ROOT, "dist", "claude", "commands")).filter((f) => f.endsWith(".md")).map((f) => `./dist/claude/commands/${f}`).sort()
		: [];
	check(
		"plugin.json agents list == dist/claude/agents contents",
		JSON.stringify([...(plugin.agents ?? [])].sort()) === JSON.stringify(distAgents),
		"regenerate via pwsh scripts/generate.ps1",
	);
	check(
		"plugin.json commands list == dist/claude/commands contents",
		JSON.stringify([...(plugin.commands ?? [])].sort()) === JSON.stringify(distCommands),
		"regenerate via pwsh scripts/generate.ps1",
	);
	check(
		"plugin.json skills: ['./skills'] present",
		JSON.stringify(plugin.skills) === JSON.stringify(["./skills"]),
		`actual: ${JSON.stringify(plugin.skills)}`,
	);
	check(
		"plugin.json mcpServers.microsoft-learn present (http, learn.microsoft.com)",
		plugin.mcpServers?.["microsoft-learn"]?.url === "https://learn.microsoft.com/api/mcp",
		`actual: ${JSON.stringify(plugin.mcpServers)}`,
	);
	let pkgV = null;
	try {
		pkgV = JSON.parse(read("package.json")).version;
	} catch {
		/* already parsed above; unreachable in practice */
	}
	check(
		"plugin.json version == package.json version",
		pkgV !== null && plugin.version === pkgV,
		`plugin=${plugin.version} package=${pkgV}`,
	);
}

console.log("== skills: name conflicts ==");
{
	// pi searches skills/ recursively for SKILL.md: two dirs with the same
	// name trigger a "[Skill conflicts]" warning at TUI startup.
	const skillNames = [];
	for (const f of walk(path.join(ROOT, "skills"))) {
		if (path.basename(f) !== "SKILL.md") continue;
		skillNames.push(path.basename(path.dirname(f)));
	}
	const dupes = [...new Set(skillNames.filter((n) => skillNames.filter((x) => x === n).length > 1))];
	check(`skills found: ${skillNames.length}, no name conflicts`, dupes.length === 0, `duplicates: ${dupes.join(", ")}`);
}

console.log("== skills: smoke ==");
{
	// skill roots = every directory owning a SKILL.md (supports container dirs
	// like skills/dotnet-template-engine/ that hold only nested skills)
	const skillRoots = walk(path.join(ROOT, "skills"))
		.filter((f) => path.basename(f) === "SKILL.md")
		.map((f) => path.dirname(f))
		.sort();
	check(`skills found: ${skillRoots.length}`, skillRoots.length >= 20, `found ${skillRoots.length}`);

	// SKILL.md: frontmatter present, name == dir, description non-empty,
	// every scripts/*.sh|*.ps1 path mentioned in the body resolves.
	// Bare "scripts/..." resolves inside this skill; "<placeholder>/scripts/..."
	// is a deliberate cross-skill reference (e.g. <jira-skill>) — it must exist
	// in at least one bundled skill. CONVENTION: a bare scripts/... reference to
	// another skill's script is a smoke failure — always use a placeholder.
	const allSkillDirNames = skillRoots.map((r) => path.basename(r));
	for (const skillRoot of skillRoots) {
		const rel = path.relative(ROOT, skillRoot).replace(/\\/g, "/");
		const dir = path.basename(skillRoot);
		const md = fs.readFileSync(path.join(skillRoot, "SKILL.md"), "utf8");
		const fm = md.match(/^---\r?\n([\s\S]*?)\r?\n---/);
		if (!check(`${rel}: frontmatter block present`, Boolean(fm))) continue;
		const nameMatch = fm[1].match(/^name:\s*(\S+)\s*$/m);
		check(`${rel}: name matches directory`, Boolean(nameMatch) && nameMatch[1] === dir, `name=${nameMatch ? nameMatch[1] : "(none)"}`);
		check(`${rel}: description non-empty`, /^description:\s*\S/m.test(fm[1]));
		const refs = [...md.matchAll(/(?:<[^>\s]*>\/)?scripts\/[A-Za-z0-9_.-]+\.(?:sh|ps1)/g)].map((m) => m[0]);
		for (const ref of new Set(refs)) {
			const file = ref.replace(/^[^\s]*>\//, "").split("/");
			const here = fs.existsSync(path.join(skillRoot, ...file));
			const cross = ref.includes(">") && allSkillDirNames.some((d) => fs.existsSync(path.join(ROOT, "skills", d, ...file)));
			check(`${rel}: referenced ${ref} resolves`, here || cross, `${ref} missing in this skill and in all bundled skills`);
		}
	}

	// collect every bundled script (container dirs own no scripts)
	const shFiles = [];
	const ps1Files = [];
	for (const skillRoot of skillRoots) {
		const scriptsDir = path.join(skillRoot, "scripts");
		if (fs.existsSync(scriptsDir)) {
			for (const f of walk(scriptsDir)) {
				if (f.endsWith(".sh")) shFiles.push(f);
				if (f.endsWith(".ps1")) ps1Files.push(f);
			}
		}
	}

	// bash: shebang on line 1 + syntax check (bash -n)
	for (const f of shFiles) {
		const rel = path.relative(ROOT, f).replace(/\\/g, "/");
		const first = fs.readFileSync(f, "utf8").split("\n", 1)[0];
		check(`${rel} — shebang`, first.startsWith("#!"), `first line: ${first}`);
		const r = spawnSync(BASH, ["-n", f], { encoding: "utf8" });
		check(`${rel} — bash -n`, r.status === 0, (r.stderr || "bash not found").split("\n")[0]);
	}

	// pwsh: AST parse only (never executes the scripts). The file list travels
	// via env: pwsh -Command joins trailing arguments into the command text,
	// so paths must not be passed as arguments.
	if (ps1Files.length) {
		const script = `
$bad = 0
$files = @($env:PS1_SMOKE_FILES -split "\r?\n" | Where-Object { $_ })
foreach ($f in $files) {
  $tok = $null; $err = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$tok, [ref]$err)
  if ($err.Count) { $bad++; Write-Output ("PARSEFAIL " + $f + " :: " + $err[0].Message) }
}
if ($bad -eq 0) { Write-Output "ALL_PS1_OK" }`;
		const r = spawnSync("pwsh", ["-NoProfile", "-NonInteractive", "-Command", script], {
			encoding: "utf8",
			env: { ...process.env, PS1_SMOKE_FILES: ps1Files.map((p) => path.resolve(p)).join("\n") },
		});
		const out = (r.stdout || "") + (r.stderr || "");
		const detail = r.error
			? `pwsh not found (${r.error.code}) — pack requires PowerShell 7`
			: (out.split("\n").find((l) => l.includes("PARSEFAIL")) || out.trim().split("\n").slice(-1)[0] || "unknown pwsh failure").trim();
		check(
			`${ps1Files.length} skill .ps1 files — pwsh AST parse`,
			r.status === 0 && !r.error && out.includes("ALL_PS1_OK"),
			detail,
		);
	}

	// runtime policy: bundled .sh scripts must not shell out to python
	// (parsers are jq/node/sed only). Comment lines don't count — executable
	// lines and heredoc bodies are checked, so embedded python is caught too.
	const pyFiles = shFiles.filter((f) => fs.readFileSync(f, "utf8")
		.split("\n")
		.some((l) => !/^\s*#/.test(l) && /\bpython3?\b/.test(l)));
	check(
		"skill .sh scripts: no python runtime dependency (jq/node/sed only)",
		pyFiles.length === 0,
		pyFiles.map((f) => path.relative(ROOT, f).replace(/\\/g, "/")).join(", "),
	);

	// canon agents: every skills: [...] entry resolves to skills/<name>/SKILL.md
	const canonFiles = fs.existsSync(path.join(ROOT, "canon"))
		? walk(path.join(ROOT, "canon")).filter((f) => f.endsWith(".md"))
		: [];
	const canonRefs = [];
	for (const f of canonFiles) {
		const fm2 = fs.readFileSync(f, "utf8").match(/^---\r?\n([\s\S]*?)\r?\n---/);
		if (!fm2) continue;
		const s = fm2[1].match(/^skills:\s*\[([^\]]*)\]\s*$/m);
		if (!s) continue;
		for (const name of s[1].split(",").map((x) => x.trim().replace(/['"]/g, "")).filter(Boolean)) {
			canonRefs.push({ file: path.relative(ROOT, f).replace(/\\/g, "/"), name });
		}
	}
	for (const ref of canonRefs) {
		check(`canon: ${ref.file} skills: [${ref.name}] resolves`, fs.existsSync(path.join(ROOT, "skills", ref.name, "SKILL.md")), `missing skills/${ref.name}/SKILL.md`);
	}
}

console.log("== setup scripts: syntax ==");
{
	const rSh = spawnSync(BASH, ["-n", path.join(ROOT, "scripts", "setup-linux.sh")], { encoding: "utf8" });
	check("scripts/setup-linux.sh — bash -n", rSh.status === 0, (rSh.stderr || "bash not found").split("\n")[0]);
	const script = `
$tok = $null; $err = $null
$f = $env:PS1_SMOKE_FILES
[void][System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$tok, [ref]$err)
if ($err.Count) { Write-Output ("PARSEFAIL " + $err[0].Message) } else { Write-Output "ALL_PS1_OK" }`;
	const rPs = spawnSync("pwsh", ["-NoProfile", "-NonInteractive", "-Command", script], {
		encoding: "utf8",
		env: { ...process.env, PS1_SMOKE_FILES: path.resolve(ROOT, "scripts", "setup.ps1") },
	});
	const outPs = (rPs.stdout || "") + (rPs.stderr || "");
	check(
		"scripts/setup.ps1 — pwsh AST parse",
		rPs.status === 0 && !rPs.error && outPs.includes("ALL_PS1_OK"),
		rPs.error ? `pwsh not found (${rPs.error.code})` : (outPs.split("\n").find((l) => l.includes("PARSEFAIL")) || outPs.trim().split("\n").slice(-1)[0] || "unknown pwsh failure").trim(),
	);
	// both installers must carry the tool-dependency preflight
	check(
		"installers ship the tool-deps preflight (pwsh/jq/curl)",
		read("scripts/setup.ps1").includes("Test-ToolDeps") &&
			read("scripts/setup-linux.sh").includes("ensure_tool_deps"),
	);
}

console.log("== pi/extensions: no junk ==");
const srcFiles = walk(path.join(ROOT, "pi", "extensions")).map((p) => path.relative(ROOT, p).replace(/\\/g, "/"));
check("no *.backup or index-navigator.ts files", !srcFiles.some((f) => f.endsWith(".backup") || f.includes("index-navigator")));
check("setup-integrations.ps1 removed", !fs.existsSync(path.join(ROOT, "scripts", "setup-integrations.ps1")));

console.log("== TS syntax (strip types + node --check) ==");
for (const f of ["pi/extensions/install-guard/index.ts", "pi/extensions/install-guard/detect.ts", "pi/extensions/deps-guard/index.ts", "pi/extensions/atelier-panel/index.ts", "pi/extensions/startup-header/index.ts", "pi/extensions/provider-setup/index.ts", "pi/extensions/primary-agent/index.ts", "pi/extensions/agent-guard/index.ts", "pi/extensions/agent-guard/match.ts", "pi/extensions/python-guard/index.ts", "pi/extensions/python-guard/match.ts", "pi/extensions/file-mutation-guard/index.ts", "pi/extensions/file-mutation-guard/match.ts", "pi/extensions/tools/index.ts", "pi/extensions/primary-agent/agents.ts", "pi/extensions/primary-agent/shortcut.ts", "pi/extensions/todo-drift/index.ts", "pi/extensions/todo-drift/drift.ts"]) {
	const r = checkTsSyntax(path.join(ROOT, f));
	check(`${f} — parses`, r.status === 0, (r.stderr || "unknown error").split("\n")[0]);
}

console.log("== install-guard: unit tests (duplicate-install detector) ==");
{
	const r = spawnSync(process.execPath, [path.join(ROOT, "pi", "extensions", "install-guard", "detect.test.ts")], { encoding: "utf8" });
	check("detect.test.ts passes", r.status === 0, (r.stderr || r.stdout || "unknown error").split("\n").slice(-3).join(" | "));
}

console.log("== agent-guard: unit tests (pure matcher, no env deps) ==");
{
	const r = spawnSync(process.execPath, [path.join(ROOT, "pi", "extensions", "agent-guard", "match.test.ts")], { encoding: "utf8" });
	check("match.test.ts passes", r.status === 0, (r.stderr || r.stdout || "unknown error").split("\n").slice(-3).join(" | "));
}

console.log("== primary-agent: unit tests (picker shortcut resolution) ==");
{
	const r = spawnSync(process.execPath, [path.join(ROOT, "pi", "extensions", "primary-agent", "shortcut.test.ts")], { encoding: "utf8" });
	check("shortcut.test.ts passes", r.status === 0, (r.stderr || r.stdout || "unknown error").split("\n").slice(-3).join(" | "));
}

console.log("== todo-drift: unit tests (pure drift state-machine) ==");
{
	const r = spawnSync(process.execPath, [path.join(ROOT, "pi", "extensions", "todo-drift", "drift.test.ts")], { encoding: "utf8" });
	check("drift.test.ts passes", r.status === 0, (r.stderr || r.stdout || "unknown error").split("\n").slice(-3).join(" | "));
}

console.log("== python-guard: unit tests (pure python-invocation matcher) ==");
{
	const r = spawnSync(process.execPath, [path.join(ROOT, "pi", "extensions", "python-guard", "match.test.ts")], { encoding: "utf8" });
	check("match.test.ts passes", r.status === 0, (r.stderr || r.stdout || "unknown error").split("\n").slice(-3).join(" | "));
}

console.log("== file-mutation-guard: unit tests (pure file-mutation matcher) ==");
{
	const r = spawnSync(process.execPath, [path.join(ROOT, "pi", "extensions", "file-mutation-guard", "match.test.ts")], { encoding: "utf8" });
	check("match.test.ts passes", r.status === 0, (r.stderr || r.stdout || "unknown error").split("\n").slice(-3).join(" | "));
}

console.log("== codemode wiring (pi-subagents 0.78+ / piCompat floor) ==");
{
	const pkg = JSON.parse(read("package.json"));
	const floor = typeof pkg.piCompat === "string" ? pkg.piCompat.match(/>=\s*(\d+)\.(\d+)\.\d+/) : null;
	check("piCompat floor is 1.x (codemode-factory hosts)", Boolean(floor) && Number(floor[1]) >= 1, `piCompat=${pkg.piCompat}`);
	const gen = read("scripts/generate.ps1");
	check("generate.ps1 maps codemode for pi", /"codemode"\s+=\s+"codemode"/.test(gen), "add codemode to $PiToolMap");
	check("generate.ps1 marks codemode null for claude", /"codemode"\s+=\s+\$null/.test(gen), "add codemode to $ToolMap");
	const sub = path.join(ROOT, "node_modules", "pi-subagents", "package.json");
	if (fs.existsSync(sub)) {
		const v = String(JSON.parse(fs.readFileSync(sub, "utf8")).version);
		const m = v.match(/(\d+)\.(\d+)\.\d+/);
		const ok78 = m && (Number(m[1]) > 0 || Number(m[2]) >= 78);
		check("pi-subagents >= 0.78.0 (codemode in children)", Boolean(ok78), `installed: ${v}`);
	}
	for (const a of ["explore", "evidence-fact-auditor", "spec-auditor", "solution-architect"]) {
		const pi = read(path.join("dist", "pi", "agents", `${a}.md`));
		check(`dist/pi/agents/${a}.md declares codemode`, /^tools:.*codemode/m.test(pi), "regenerate dist");
		const claude = read(path.join("dist", "claude", "agents", `${a}.md`));
		check(`dist/claude/agents/${a}.md has no codemode (pi-only)`, !/codemode/.test(claude));
	}
}

console.log("== skills: scripting-file-mutations (new) ==");
{
	const sk = path.join(ROOT, "skills", "scripting-file-mutations", "SKILL.md");
	if (check("skills/scripting-file-mutations/SKILL.md exists", fs.existsSync(sk))) {
		const body = read(path.join("skills", "scripting-file-mutations", "SKILL.md"));
		const fm = body.match(/^---\r?\n([\s\S]*?)\r?\n---/);
		check("frontmatter present", Boolean(fm));
		check("name matches directory", Boolean(fm) && /^name:\s*scripting-file-mutations\s*$/m.test(fm[1]));
		check("description non-empty", Boolean(fm) && /^description:\s*\S/m.test(fm[1]));
		check("covers pwsh 7 vs powershell 5.1", /pwsh\s*7/i.test(body) && /powershell\s*5\.1/i.test(body));
		check("covers universal/windows/linux sections", body.includes("## Universal rules") && body.includes("## Windows specifics") && body.includes("## Linux/macOS specifics"));
	}
}

console.log("== kilo-plugin: loader artifacts ==");
{
	// Minimal parser for the known dist/kilo/agent md frontmatter shape:
	// top-level keys at 0 indent, permission children at 2, map entries at 4.
	// Values may be double-quoted (YamlQuote) or raw (legacy task map).
	function unquote(v) {
		if (typeof v !== "string") return v;
		const m = v.match(/^"(.*)"$/);
		return m ? m[1] : v;
	}
	function parseKiloFrontmatter(text) {
		const m = text.match(/^---\n([\s\S]*?)\n---\n?([\s\S]*)$/);
		if (!m) return null;
		const fm = {};
		let perm = null;
		let permKey = null;
		for (const line of m[1].split("\n")) {
			if (line.trim() === "" || /^\s*#/.test(line)) continue;
			if (!line.startsWith(" ")) {
				const km = line.match(/^([A-Za-z_][A-Za-z0-9_]*):\s*(.*)$/);
				if (!km) return null;
				if (km[1] === "permission") {
					perm = {};
					fm.permission = perm;
					permKey = null;
				} else {
					fm[km[1]] = km[2];
					permKey = null;
				}
				continue;
			}
			if (perm === null) continue;
			if (/^ {2}\S/.test(line)) {
				const sm = line.match(/^ {2}(.+?):\s*(.*)$/);
				if (!sm) return null;
				if (sm[2] === "") {
					perm[unquote(sm[1])] = {};
					permKey = unquote(sm[1]);
				} else {
					perm[unquote(sm[1])] = unquote(sm[2]);
					permKey = null;
				}
				continue;
			}
			if (/^ {4}\S/.test(line) && permKey !== null) {
				const em = line.match(/^ {4}(.+?):\s*(.*)$/);
				if (!em) return null;
				perm[permKey][unquote(em[1])] = unquote(em[2]);
			}
		}
		return { fm, body: m[2] };
	}

	const pluginDir = path.join(ROOT, "dist", "kilo", "plugin", "agent-pack");
	check("dist/kilo/plugin/agent-pack/loader.ts exists", fs.existsSync(path.join(pluginDir, "loader.ts")), "run pwsh -File scripts/generate.ps1");
	check("kilo/plugin/loader.ts source exists", fs.existsSync(path.join(ROOT, "kilo", "plugin", "loader.ts")));
	if (fs.existsSync(path.join(pluginDir, "package.json"))) {
		let kpkg = {};
		try {
			kpkg = JSON.parse(read(path.join("dist", "kilo", "plugin", "agent-pack", "package.json")));
			ok("kilo plugin package.json parses");
		} catch (e) {
			fail(`kilo plugin package.json does not parse: ${e.message}`);
		}
		check("kilo plugin package.json version == package.json", kpkg.version === pkg.version, `${kpkg.version} vs ${pkg.version}`);
		check("kilo plugin exports['./server'] == ./loader.ts", kpkg.exports?.["./server"] === "./loader.ts", JSON.stringify(kpkg.exports));
		check("kilo plugin type=module + engines.opencode", kpkg.type === "module" && typeof kpkg.engines?.opencode === "string", JSON.stringify({ type: kpkg.type, engines: kpkg.engines }));
	}
	const loaderSrc = path.join(ROOT, "kilo", "plugin", "loader.ts");
	const loaderDist = path.join(pluginDir, "loader.ts");
	if (fs.existsSync(loaderSrc) && fs.existsSync(loaderDist)) {
		check("dist loader.ts is a byte-identical source copy", fs.readFileSync(loaderSrc).equals(fs.readFileSync(loaderDist)), "regenerate via pwsh scripts/generate.ps1");
		const r = checkTsSyntax(loaderDist);
		check("dist loader.ts — parses", r.status === 0, (r.stderr || "unknown error").split("\n")[0]);
	}

	const agentsJsonPath = path.join(pluginDir, "agents.json");
	const commandsJsonPath = path.join(pluginDir, "commands.json");
	check("agents.json exists", fs.existsSync(agentsJsonPath), "run pwsh -File scripts/generate.ps1");
	check("commands.json exists", fs.existsSync(commandsJsonPath), "run pwsh -File scripts/generate.ps1");
	if (fs.existsSync(agentsJsonPath) && fs.existsSync(commandsJsonPath)) {
		let agentsArr = null;
		let cmdsArr = null;
		try {
			agentsArr = JSON.parse(fs.readFileSync(agentsJsonPath, "utf8"));
			ok("agents.json parses");
		} catch (e) {
			fail(`agents.json does not parse: ${e.message}`);
		}
		try {
			cmdsArr = JSON.parse(fs.readFileSync(commandsJsonPath, "utf8"));
			ok("commands.json parses");
		} catch (e) {
			fail(`commands.json does not parse: ${e.message}`);
		}
		const kiloAgentDir = path.join(ROOT, "dist", "kilo", "agent");
		const kiloCmdDir = path.join(ROOT, "dist", "kilo", "command");
		const mdAgents = fs.existsSync(kiloAgentDir) ? fs.readdirSync(kiloAgentDir).filter((f) => f.endsWith(".md")).sort() : [];
		const mdCmds = fs.existsSync(kiloCmdDir) ? fs.readdirSync(kiloCmdDir).filter((f) => f.endsWith(".md")).sort() : [];
		check(
			`agents.json count == dist/kilo/agent md count (${mdAgents.length})`,
			Array.isArray(agentsArr) && agentsArr.length === mdAgents.length,
			`${Array.isArray(agentsArr) ? agentsArr.length : "n/a"} vs ${mdAgents.length}`,
		);
		check(
			`commands.json count == dist/kilo/command md count (${mdCmds.length})`,
			Array.isArray(cmdsArr) && cmdsArr.length === mdCmds.length,
			`${Array.isArray(cmdsArr) ? cmdsArr.length : "n/a"} vs ${mdCmds.length}`,
		);
		if (Array.isArray(agentsArr)) {
			for (const entry of agentsArr) {
				const rel = `dist/kilo/agent/${entry.name}.md`;
				if (!check(`${rel}: file exists for agents.json entry`, fs.existsSync(path.join(kiloAgentDir, `${entry.name}.md`)))) continue;
				const parsed = parseKiloFrontmatter(fs.readFileSync(path.join(kiloAgentDir, `${entry.name}.md`), "utf8"));
				if (!check(`${rel}: frontmatter parses`, Boolean(parsed))) continue;
				check(`${rel}: description matches agents.json`, parsed.fm.description === entry.description, "regenerate via pwsh scripts/generate.ps1");
				check(`${rel}: mode matches agents.json`, parsed.fm.mode === entry.mode);
				check(
					`${rel}: steps matches agents.json`,
					(parsed.fm.steps === undefined) === (entry.steps === undefined) && (entry.steps === undefined || Number(parsed.fm.steps) === entry.steps),
				);
				check(
					`${rel}: model matches agents.json`,
					(parsed.fm.model === undefined) === (entry.model === undefined) && (entry.model === undefined || parsed.fm.model === entry.model),
				);
				check(
					`${rel}: permission matches agents.json (order-sensitive)`,
					JSON.stringify(parsed.fm.permission) === JSON.stringify(entry.permission),
					`md: ${JSON.stringify(parsed.fm.permission)} | json: ${JSON.stringify(entry.permission)}`,
				);
				check(
					`${rel}: blanket MCP permission keys emitted allow-last (all-deny subagents keep session MCP)`,
					parsed.fm.permission["microsoft-learn_*"] === "allow" && parsed.fm.permission["abdt-mcp_*"] === "allow",
					JSON.stringify(parsed.fm.permission),
				);
				check(`${rel}: body matches agents.json`, parsed.body === entry.body, "regenerate via pwsh scripts/generate.ps1");
			}
		}
		if (Array.isArray(cmdsArr)) {
			for (const entry of cmdsArr) {
				const rel = `dist/kilo/command/${entry.name}.md`;
				if (!check(`${rel}: file exists for commands.json entry`, fs.existsSync(path.join(kiloCmdDir, `${entry.name}.md`)))) continue;
				const parsed = parseKiloFrontmatter(fs.readFileSync(path.join(kiloCmdDir, `${entry.name}.md`), "utf8"));
				if (!check(`${rel}: frontmatter parses`, Boolean(parsed))) continue;
				check(`${rel}: description matches commands.json`, parsed.fm.description === entry.description);
				check(`${rel}: template matches commands.json`, parsed.body === entry.template, "regenerate via pwsh scripts/generate.ps1");
			}
		}
	}
}

console.log("== kilo-plugin: loader behavior ==");
{
	// Executes the actual dist loader (node type-stripping) against two fixture
	// configs: a clean one (everything must be injected) and a user-shaped one
	// (existing values must win; set-if-absent/append-if-absent semantics;
	// second pass proves idempotency). Anchors/links are ensured as a side
	// effect — same set-if-absent semantics as a real session startup.
	const loaderDist = path.join(ROOT, "dist", "kilo", "plugin", "agent-pack", "loader.ts");
	let agentsCount = 0;
	let cmdsCount = 0;
	try {
		agentsCount = JSON.parse(fs.readFileSync(path.join(ROOT, "dist", "kilo", "plugin", "agent-pack", "agents.json"), "utf8")).length;
		cmdsCount = JSON.parse(fs.readFileSync(path.join(ROOT, "dist", "kilo", "plugin", "agent-pack", "commands.json"), "utf8")).length;
	} catch {
		/* counts stay 0: artifacts section already reports the missing files */
	}
	const WIKI = "~/.agent-pack/refs/wiki-mandate.md";
	// contributor contour only: the wiki clone drives external_directory, not the mandate
	const wikiCloneInstalled = fs.existsSync(path.join(os.homedir(), ".local", "share", "llm-wiki", "AGENTS.md"));
	// Same derivation as the loader: env dir is a real path, default keeps the
	// literal ~ form (kilo expands ~ itself).
	const cfgKey = process.env.KILO_CONFIG_DIR ? path.join(process.env.KILO_CONFIG_DIR, "**") : "~/.config/kilo/**";
	const runner = [
		"import loader from " + JSON.stringify(pathToFileURL(loaderDist).href) + ";",
		"const { config } = await loader.server({});",
		"const clean = {};",
		"await config(clean);",
		"const user = {",
		" agent: { general: { disable: false }, \"my-custom\": { mode: \"primary\" } },",
		" instructions: [\"docs/guide.md\"],",
		" lsp: { csharp: { command: [\"my-server\"], extensions: [\".cs\"] } },",
		" mcp: { \"microsoft-learn\": { enabled: false } },",
		" permission: { external_directory: \"ask\", question: \"deny\" },",
		"};",
		"await config(user);",
		"await config(user);",
		"console.log(JSON.stringify({",
		" clean: { general: clean.agent.general, orchestrator: clean.agent.orchestrator, exploreMode: clean.agent.explore && clean.agent.explore.mode, agentCount: Object.keys(clean.agent).length, commandCount: Object.keys(clean.command).length, mcp: clean.mcp[\"microsoft-learn\"], mcpWiki: clean.mcp[\"abdt-mcp\"], ed: clean.permission.external_directory, permQ: clean.permission.question, permL: clean.permission.lsp, instructions: clean.instructions, lsp: clean.lsp.csharp },",
		" user: { general: user.agent.general, custom: user.agent[\"my-custom\"], mcp: user.mcp[\"microsoft-learn\"], mcpWiki: user.mcp[\"abdt-mcp\"], ed: user.permission.external_directory, permQ: user.permission.question, permL: user.permission.lsp, instructions: user.instructions, lsp: user.lsp.csharp },",
		"}));",
	].join("\n");
	const r = spawnSync(process.execPath, ["--input-type=module", "-e", runner], { encoding: "utf8" });
	// The loader run itself ensures the ~/.agent-pack/refs anchor, so mandate
	// availability is evaluated after it (a fresh machine gains the anchor here).
	const mandateLive = fs.existsSync(path.join(os.homedir(), ".agent-pack", "refs", "wiki-mandate.md"));
	const outLine = (r.stdout || "").trim().split("\n").findLast((l) => l.startsWith("{"));
	let res = null;
	if (!check("loader runs via node type-stripping", r.status === 0 && Boolean(outLine), ((r.stderr || "no output").split("\n")[0] || "unknown error"))) {
		/* nothing else to assert */
	} else {
		try {
			res = JSON.parse(outLine);
			ok("loader behavior output parses");
		} catch (e) {
			fail(`loader behavior output does not parse: ${e.message}`);
		}
	}
	if (res) {
		const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
		check("clean: general suppressed", eq(res.clean.general, { hidden: true, disable: true }), JSON.stringify(res.clean.general));
		check("clean: orchestrator suppressed", eq(res.clean.orchestrator, { hidden: true, disable: true }), JSON.stringify(res.clean.orchestrator));
		check(`clean: agents injected (${agentsCount} pack + 2 suppressed)`, res.clean.agentCount === agentsCount + 2, `${res.clean.agentCount} vs ${agentsCount + 2}`);
		check(`clean: commands injected (${cmdsCount})`, res.clean.commandCount === cmdsCount, `${res.clean.commandCount} vs ${cmdsCount}`);
		check("clean: pack explore injected (mode subagent)", res.clean.exploreMode === "subagent", String(res.clean.exploreMode));
		check("clean: microsoft-learn MCP injected", eq(res.clean.mcp, { type: "remote", url: "https://learn.microsoft.com/api/mcp" }), JSON.stringify(res.clean.mcp));
		check("clean: abdt-mcp MCP injected (corporate wiki over MCP)", eq(res.clean.mcpWiki, { type: "remote", url: "https://llm-mcp-server-back.dev.akbars.ru/mcp" }), JSON.stringify(res.clean.mcpWiki));
		check("clean: external_directory pack entry injected", res.clean.ed && res.clean.ed["~/.agent-pack/**"] === "allow", JSON.stringify(res.clean.ed));
		check("clean: config-dir external_directory injected", Boolean(res.clean.ed) && res.clean.ed[cfgKey] === "allow", JSON.stringify(res.clean.ed));
		check(
			wikiCloneInstalled ? "clean: wiki clone external_directory injected (contributor contour)" : "clean: wiki clone external_directory absent (no clone on the machine)",
			wikiCloneInstalled ? Boolean(res.clean.ed) && res.clean.ed["~/.local/share/llm-wiki/**"] === "allow" : (res.clean.ed?.["~/.local/share/llm-wiki/**"] === undefined),
			JSON.stringify(res.clean.ed),
		);
		check("clean: permission.question allow injected (base agent template defaults to deny in 7.8.8)", res.clean.permQ === "allow", JSON.stringify(res.clean.permQ));
		check("clean: permission.lsp allow injected", res.clean.permL === "allow", JSON.stringify(res.clean.permL));
		check(
			mandateLive ? "clean: pack wiki-mandate instructions injected" : "clean: instructions absent (refs mandate not resolvable)",
			mandateLive ? eq(res.clean.instructions, [WIKI]) : res.clean.instructions === undefined,
			JSON.stringify(res.clean.instructions),
		);
		check("clean: lsp.csharp roslyn injected", eq(res.clean.lsp?.command, ["roslyn-language-server", "--stdio", "--autoLoadProjects"]) && eq(res.clean.lsp?.extensions, [".cs", ".csx"]), JSON.stringify(res.clean.lsp));
		check("user: built-in override wins over suppression", eq(res.user.general, { disable: false }), JSON.stringify(res.user.general));
		check("user: custom agent untouched", eq(res.user.custom, { mode: "primary" }), JSON.stringify(res.user.custom));
		check("user: existing MCP entry untouched", eq(res.user.mcp, { enabled: false }), JSON.stringify(res.user.mcp));
		check("user: abdt-mcp injected alongside the user's microsoft-learn override (set-if-absent per server)", eq(res.user.mcpWiki, { type: "remote", url: "https://llm-mcp-server-back.dev.akbars.ru/mcp" }), JSON.stringify(res.user.mcpWiki));
		check("user: scalar external_directory untouched", res.user.ed === "ask", JSON.stringify(res.user.ed));
		check("user: question value stronger than injection (set-if-absent)", res.user.permQ === "deny", JSON.stringify(res.user.permQ));
		check("user: lsp allow added (set-if-absent)", res.user.permL === "allow", JSON.stringify(res.user.permL));
		check(
			mandateLive ? "user: pack wiki-mandate instructions appended exactly once (idempotent)" : "user: instructions untouched (refs mandate not resolvable)",
			mandateLive ? eq(res.user.instructions, ["docs/guide.md", WIKI]) : eq(res.user.instructions, ["docs/guide.md"]),
			JSON.stringify(res.user.instructions),
		);
		check("user: existing lsp.csharp untouched", eq(res.user.lsp, { command: ["my-server"], extensions: [".cs"] }), JSON.stringify(res.user.lsp));
	}
}

console.log("== kilo-plugin: link management (sandboxed auto-migration) ==");
{
	// Executes the dist loader against a fully sandboxed filesystem: temp HOME
	// (os.homedir override) + a fake pack laid out four dirs above a copy of
	// the loader, so packRoot resolves inside the sandbox. Verifies ensureLink
	// transitions that guarantee pack changes (incl. skill removals) reach the
	// machine with zero human action: absent->created, legacy copied dir ->
	// adopted (contents preserved in a .agentpack-backup-* dir), dangling link
	// -> repaired, link pointing at a stale clone -> repointed; second pass is
	// idempotent (live, no second backup).
	const isWinS = process.platform === "win32";
	const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ap-link-"));
	const linkType = isWinS ? "junction" : "dir";
	const real = (p) => {
		try {
			const v = fs.realpathSync(p);
			return isWinS ? v.toLowerCase() : v;
		} catch {
			return null;
		}
	};
	try {
		const runScenario = (scenario, prepare) => {
			const pack = path.join(tmp, `pack-${scenario}`);
			const home = path.join(tmp, `home-${scenario}`);
			const cfgDir = path.join(home, "cfg", "kilo");
			fs.mkdirSync(path.join(pack, "skills"), { recursive: true });
			fs.mkdirSync(path.join(pack, "refs"), { recursive: true });
			fs.writeFileSync(path.join(pack, "skills", "marker.txt"), "pack content");
			fs.mkdirSync(cfgDir, { recursive: true });
			fs.mkdirSync(path.join(home, ".agent-pack"), { recursive: true });
			const pluginDir = path.join(pack, "dist", "kilo", "plugin", "agent-pack");
			fs.mkdirSync(pluginDir, { recursive: true });
			fs.copyFileSync(path.join(ROOT, "dist", "kilo", "plugin", "agent-pack", "loader.ts"), path.join(pluginDir, "loader.ts"));
			if (prepare) prepare({ pack, home, cfgDir });
			const runner = [
				"import loader from " + JSON.stringify(pathToFileURL(path.join(pluginDir, "loader.ts")).href) + ";",
				"const logs = [];",
				"const { config } = await loader.server({ client: { app: { log: (o) => logs.push(o.body) } } });",
				"await config({});",
				"await config({});", // второй прогон: идемпотентность миграции
				'process.stdout.write(logs.map((b) => "LOG|" + b.level + "|" + b.message).join("\\n"));',
			].join("\n");
			const env = { ...process.env };
			if (isWinS) env.USERPROFILE = home;
			else env.HOME = home;
			env.KILO_CONFIG_DIR = cfgDir;
			const r = spawnSync(process.execPath, ["--input-type=module", "-e", runner], { encoding: "utf8", env, timeout: 60000 });
			const entries = (r.stdout || "")
				.split("\n")
				.filter((l) => l.startsWith("LOG|"))
				.map((l) => {
					const i = l.indexOf("|", 4);
					return { level: l.slice(4, i), message: l.slice(i + 1) };
				})
				.filter((e) => e.message.includes("anchors refs="));
			const statusOf = (line, key) => {
				const m = line.match(new RegExp(key + "=" + String.raw`([a-z-]+)`));
				return m ? m[1] : null;
			};
			return {
				pack,
				home,
				cfgDir,
				rc: r.status,
				stderr: r.stderr || "",
				first: entries[0] || null,
				last: entries[entries.length - 1] || null,
			};
		};
		const cfgSkills = (s) => path.join(s.cfgDir, "skills");
		const cleanScenario = (s) => {
			// линки сначала снимаем явно (reparse point), потом рекурсивный rm по песочнице
			const links = [cfgSkills(s), path.join(s.home, ".agent-pack", "refs"), path.join(s.home, ".agent-pack", "skills")];
			for (const p of links) {
				try {
					if (fs.lstatSync(p).isSymbolicLink()) fs.unlinkSync(p);
				} catch {
					/* не линк или отсутствует — дальше rm */
				}
			}
			try {
				fs.rmSync(path.dirname(path.dirname(s.cfgDir)), { recursive: true, force: true });
			} catch {
				/* общий finally зачищает tmp */
			}
		};
		// статус канала из строки лога "anchors refs=… skills=… kilo-skills=…"
		const statusOf = (line, key) => {
			const m = (line || "").match(new RegExp(key + "=" + String.raw`([a-z-]+)`));
			return m ? m[1] : null;
		};
		const expectStatus = (name, s, passKey, want, key) =>
			check(`${name}: ${key}=${want} (pass ${passKey === "first" ? 1 : 2})`, s[passKey] && statusOf(s[passKey].message, key) === want, s[passKey] ? s[passKey].message : "no anchors line");
		const expectResolves = (name, s) => check(`${name}: link resolves to pack skills`, real(cfgSkills(s)) !== null && real(cfgSkills(s)) === real(path.join(s.pack, "skills")), String(real(cfgSkills(s))));

		// 1. Чистая машина: линки создаются, второй прогон — live.
		{
			const s = runScenario("absent");
			expectStatus("absent", s, "first", "created", "kilo-skills");
			expectStatus("absent", s, "last", "live", "kilo-skills");
			expectResolves("absent", s);
			cleanScenario(s);
		}
		// 2. Legacy-установка копировала скиллы реальным каталогом — адопция с бэкапом.
		{
			const s = runScenario("foreign-adopt", ({ cfgDir }) => {
				fs.mkdirSync(cfgSkills({ cfgDir }), { recursive: true });
				fs.writeFileSync(path.join(cfgSkills({ cfgDir }), "my-skill.md"), "---\nuser content\n---\n");
			});
			expectStatus("adopt", s, "first", "adopted", "kilo-skills");
			expectStatus("adopt", s, "last", "live", "kilo-skills");
			expectResolves("adopt", s);
			const backups = fs.readdirSync(s.cfgDir).filter((n) => n.startsWith("skills.agentpack-backup-"));
			check("adopt: exactly one backup dir", backups.length === 1, JSON.stringify(backups));
			if (backups.length === 1) {
				const kept = path.join(s.cfgDir, backups[0], "my-skill.md");
				check("adopt: user content preserved in backup", fs.existsSync(kept) && fs.readFileSync(kept, "utf8").includes("user content"));
				check(
					"adopt: warn log carries the backup path",
					Boolean(s.first) && s.first.level === "warn" && s.first.message.includes("legacy copies saved to:") && s.first.message.includes(backups[0]),
					s.first ? s.first.message : "no first line",
				);
			}
			cleanScenario(s);
		}
		// 3. Висячий линк (пак переехал) — пересоздание.
		{
			const s = runScenario("dangling", ({ pack, cfgDir }) => {
				fs.symlinkSync(path.join(pack, "gone"), cfgSkills({ cfgDir }), linkType);
			});
			expectStatus("dangling", s, "first", "repaired", "kilo-skills");
			expectStatus("dangling", s, "last", "live", "kilo-skills");
			expectResolves("dangling", s);
			cleanScenario(s);
		}
		// 4. Линк указывает на другой (старый) клон — репоинт без потери данных.
		{
			const s = runScenario("mispointed", ({ pack, cfgDir }) => {
				const decoy = path.join(pack, "decoy");
				fs.mkdirSync(decoy, { recursive: true });
				fs.symlinkSync(decoy, cfgSkills({ cfgDir }), linkType);
			});
			expectStatus("mispointed", s, "first", "repointed", "kilo-skills");
			expectStatus("mispointed", s, "last", "live", "kilo-skills");
			expectResolves("mispointed", s);
			check("mispointed: decoy untouched (data safety)", fs.existsSync(path.join(s.pack, "decoy")));
			cleanScenario(s);
		}
	} finally {
		fs.rmSync(tmp, { recursive: true, force: true });
	}
}

console.log(`\nResult: ${failures === 0 ? "all checks passed" : `${failures} failed`}`);
process.exit(failures === 0 ? 0 : 1);
