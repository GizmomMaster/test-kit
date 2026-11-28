#!/usr/bin/env node
// agent-pack: install the pack's default MCP servers (pi, built-in MCP).
//
// Since 2026-10-08 the pack's single MCP channel is pi's built-in `builtin:mcp`
// extension — pi-mcp-adapter is retired (its /mcp, OAuth and mcp.json handling
// all live in the built-in; pi-subagents resolves child `mcp:<server>` tool
// selectors against the parent's built-in tools and serves them through its
// per-session factory extension, so children get MCP in BOTH modes). The
// knowledge-base server `abdt-mcp` (wiki_* tools) joined the defaults with
// the llm-wiki-to-MCP migration (docs/plans/wiki-mcp-migration): it carries
// the .NET-domain standards the agents' «База знаний» mandate reads.
//
// This script:
// 1) merges `microsoft-learn` AND `abdt-mcp` into ~/.pi/agent/mcp.json — the
//    user-level config read by the built-in extension (`pi mcp add/list`
//    manage the same file):
//    - entry missing -> default entry added ({url, exposure: "direct"} —
//      "direct" declares the server's tools to the model instead of the
//      codemode default, which only exposes them to codemode scripts);
//    - entry present (any fields, incl. `enabled: false`) -> left untouched;
//    - other servers preserved; corrupt JSON is never overwritten.
//    Keep SERVERS in sync with the copy in pi/extensions/deps-guard/index.ts
//    (ensureMcpServers re-applies the same entries at every session start).
// 2) warns once when no corporate-TLS env is set: the bundled Mozilla CA set
//    does not trust the MinTsifry chain corporate MCP servers terminate with
//    (node gets SELF_SIGNED_CERT_IN_CHAIN), so `NODE_USE_SYSTEM_CA=1` (node
//    >= 22.15/23.8) or NODE_EXTRA_CA_CERTS must be exported at user level.
//    Writing the env itself stays a conscious human step (registry edit).
// 3) removes the stale `-builtin:mcp` marker from ~/.pi/agent/settings.json
//    `extensions` (written by the retired adapter era: setup-builtin-mcp.js +
//    deps-guard). With the adapter gone the marker would keep the built-in
//    extension disabled — leaving MCP off with neither layer available.
//    Other entries preserved; non-array/corrupt settings untouched.
//
// Runs via package.json "postinstall" (once per npm install); the guaranteed
// path is pi/extensions/deps-guard, which re-applies both steps at every
// session start on a local-path install where postinstall never runs.
// Best-effort: any failure is reported and the script still exits 0 —
// install must not break.
"use strict";

const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const SERVERS = [
	{
		name: "microsoft-learn",
		entry: { url: "https://learn.microsoft.com/api/mcp", exposure: "direct" },
	},
	{
		name: "abdt-mcp", // корпоративная wiki (llm-wiki по MCP): wiki_index/wiki_read/wiki_search/wiki_list/mcp_ping
		entry: { url: "https://llm-mcp-server-back.dev.akbars.ru/mcp", exposure: "direct" },
	},
];
const MCP_CONFIG = () => path.join(os.homedir(), ".pi", "agent", "mcp.json");
const PI_SETTINGS = () => path.join(os.homedir(), ".pi", "agent", "settings.json");
const BUILTIN_MCP_DISABLE_ENTRY = "-builtin:mcp";

function isPlainObject(v) {
	return typeof v === "object" && v !== null && !Array.isArray(v);
}

function writeAtomic(target, config) {
	fs.mkdirSync(path.dirname(target), { recursive: true });
	const tmp = `${target}.${process.pid}.tmp`; // unique per run — no cross-write races
	fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", "utf-8");
	fs.renameSync(tmp, target);
}

// -> { statuses: name -> "present" | "added" | "skipped(<reason>)", createdFile }
function ensurePackServers() {
	const configPath = MCP_CONFIG();
	let fileExisted = false;
	let parsed;
	try {
		fileExisted = true;
		parsed = JSON.parse(fs.readFileSync(configPath, "utf-8"));
	} catch (e) {
		if (e?.code !== "ENOENT") {
			// unreadable (permissions) or broken JSON: never clobber, just report
			console.log(`setup-mcp: skip ${SERVERS.map((s) => s.name).join(", ")} — cannot read ${configPath} (${e.message})`);
			return { statuses: {}, createdFile: false };
		}
		parsed = {};
	}
	if (!isPlainObject(parsed)) {
		console.log(`setup-mcp: skip ${SERVERS.map((s) => s.name).join(", ")} — ${configPath} is not an object`);
		return { statuses: {}, createdFile: false };
	}
	if (!isPlainObject(parsed.mcpServers)) parsed.mcpServers = {};

	const statuses = {};
	let changed = false;
	for (const { name, entry } of SERVERS) {
		if (isPlainObject(parsed.mcpServers[name])) {
			statuses[name] = "present"; // any fields — user's choice, untouched
			continue;
		}
		if (parsed.mcpServers[name] !== undefined) {
			statuses[name] = "skipped(broken entry)"; // broken shape — never clobber
			continue;
		}
		parsed.mcpServers[name] = { ...entry };
		statuses[name] = "added";
		changed = true;
	}
	if (!fileExisted || changed) writeAtomic(configPath, parsed);
	return { statuses, createdFile: !fileExisted };
}

// Corporate MCP servers (abdt-mcp) terminate with the MinTsifry chain that
// node's bundled Mozilla CA set does not trust (Windows schannel clients do).
// Warn — never write the registry — when neither known env is exported.
function warnTlsEnvIfMissing() {
	if (process.env.NODE_USE_SYSTEM_CA || process.env.NODE_EXTRA_CA_CERTS) return;
	const ver = parseFloat(process.version.slice(1)); // "v24.18.0" -> 24.18
	const hint =
		ver >= 22.15
			? "NODE_USE_SYSTEM_CA=1 (поддерживается вашим node)"
			: "NODE_EXTRA_CA_CERTS=<PEM Russian Trusted Root CA> (NODE_USE_SYSTEM_CA доступен с node 22.15/23.8)";
	console.log(
		`setup-mcp: предупреждение: ни NODE_USE_SYSTEM_CA, ни NODE_EXTRA_CA_CERTS не заданы — корпоративные MCP-серверы ` +
			`(Минцифры-цепочка, abdt-mcp) из node недоступны: SELF_SIGNED_CERT_IN_CHAIN. Выставьте user-level env: ${hint}.`,
	);
}

// -> true if the stale marker was removed
function ensureBuiltinMcpEnabled() {
	const settingsPath = PI_SETTINGS();
	let config;
	try {
		config = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
	} catch (e) {
		if (e?.code !== "ENOENT") console.log(`setup-mcp: skip marker cleanup — cannot read ${settingsPath} (${e.message})`);
		return false; // absent/corrupt/non-object -> nothing to clean, never clobber
	}
	if (!isPlainObject(config)) return false;
	if (config.extensions !== undefined && !Array.isArray(config.extensions)) return false; // broken shape — never clobber
	if (!Array.isArray(config.extensions) || !config.extensions.includes(BUILTIN_MCP_DISABLE_ENTRY)) return false;
	config.extensions = config.extensions.filter((e) => e !== BUILTIN_MCP_DISABLE_ENTRY);
	writeAtomic(settingsPath, config);
	return true;
}

function main() {
	const { statuses, createdFile } = ensurePackServers();
	for (const { name } of SERVERS) {
		const s = statuses[name];
		if (createdFile && s === "added") console.log(`setup-mcp: ${name} configured in ${MCP_CONFIG()}`);
		else if (s === "added") console.log(`setup-mcp: ${name} added to ${MCP_CONFIG()}`);
		else if (s === "present") console.log(`setup-mcp: ${name} already configured in ${MCP_CONFIG()}`);
		else if (s) console.log(`setup-mcp: ${name}: ${s}`);
	}
	warnTlsEnvIfMissing();
	const markerRemoved = ensureBuiltinMcpEnabled();
	if (markerRemoved) console.log(`setup-mcp: устаревший маркер ${BUILTIN_MCP_DISABLE_ENTRY} убран из ${PI_SETTINGS()}`);
}

try {
	main();
} catch (e) {
	console.log(`setup-mcp: failed (${e.message}) — configure ~/.pi/agent/mcp.json manually if needed`);
}
// exit 0 on every path — never fail the install
