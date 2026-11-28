#!/usr/bin/env node
// agent-pack: defaults for pi-subagents (nicobailon) (pi).
//
// pi provides the `subagent` delegation tool via the bundled `pi-subagents`
// package (nicobailon). agent-pack does not use its built-in agent types
// (scout, researcher, worker, …) — canon defines the pack's own agents; the
// built-ins only pollute the type list and cost tool-spec context. They are
// disabled via the pi-settings key `subagents.disableBuiltins: true` (see
// deps-guard ensureSubagentsSettings, which owns that key).
//
// This script writes the extension config `~/.pi/agent/extensions/subagent/
// config.json` with pack defaults: `intercomBridge.mode: "always"` — каждый
// ребёнок получает `contact_supervisor` (канал вопросов человеку), что
// заменяет удалённый ask-bridge/ask_user (см. docs/plans/subagents-migration);
// `forceTopLevelAsync: true` — все делегации только в фоне: foreground-дети
// ambient-тулов не получают (mcp/web), механическая гарантия вместо канонской
// просъбы (кейс LP-5530, 2026-10-08).
//
// Runs via package.json "postinstall" (once per `npm install`) as an early
// convenience; the guaranteed path is pi/extensions/deps-guard which creates
// the same file at every session_start on a local-path install where
// postinstall never re-runs.
//
// Per-key set-if-absent: a user who edits config.json keeps their own values
// (явный false тоже уважаем). Any failure is reported and the script still
// exits 0 — install must not break.
"use strict";

const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const TARGET = { intercomBridge: { mode: "always" }, forceTopLevelAsync: true };

// Child-only расширения для детей-сабагентов: settings.json -> subagents.defaultSubagentOnlyExtensions
// (см. docs pi-subagents: "preserves ambient extension discovery"): абсолютные пути pi-lsp и
// child-mcp (настройки глобальные, пак живёт в локальном клоне; postinstall чинит собственные
// устаревшие пути после переезда пака). Запись "builtin:mcp" (встроенный MCP детям) НЕ пишется:
// живьём проверено, что SDK-дети не резолвят builtin-имена в additionalExtensionPaths (нет
// реестра builtin-расширений) — её место занял child-mcp: shim-расширение (пактовый экспорт
// pi createMcpExtension) поднимает в ребёнка весь parent-MCP (wiki abdt-mcp + microsoft-learn)
// — и full-access детей (coder/tester), и allowlist-агентов. Селектор mcp:<server> с шимом не
// сочетается (две MCP-фабрики в одном ребёнке = падение запуска) — канонических селекторов
// в паке нет. Чужой список пользователя не трогаем, недостающие pak-записи дописываем,
// собственную инертную запись 2026-10-08 ("builtin:mcp") убираем. Гарантированный путь на
// local-path инсталлах, где postinstall не перезапускается — pi/extensions/deps-guard на каждом
// session_start.
function ensureChildOnlyExtensions() {
	const packRoot = path.resolve(__dirname, "..");
	const settingsPath = path.join(os.homedir(), ".pi", "agent", "settings.json");
	const lspPath = path.join(packRoot, "node_modules", "@ian-pascoe", "pi-lsp", "src", "index.ts");
	// child-mcp: dist-копия — зеркалится генератором из pi/extensions; src-копия — fallback
	// для раскладок без перегенерации dist. В pi.extensions манифеста шим НЕ входит:
	// там он грузился бы и в primary и затенял builtin /mcp (live 2026-10-30) — только
	// child-only канал.
	const childMcpPath = [
		path.join(packRoot, "dist", "pi", "extensions", "child-mcp", "index.ts"),
		path.join(packRoot, "pi", "extensions", "child-mcp", "index.ts"),
	].find((p) => fs.existsSync(p));
	if (!fs.existsSync(lspPath) && !childMcpPath) {
		console.log(`setup-subagents: ${lspPath} и child-mcp не найдены (npm ci не выполнен? dist не сгенерирован?) — defaultSubagentOnlyExtensions не пишу`);
		return;
	}
	// Pak-владельческие записи child-only списка (порядок фиксированный).
	const PACK_ENTRIES = [lspPath, childMcpPath].filter(Boolean);
	let config = {};
	try {
		config = JSON.parse(fs.readFileSync(settingsPath, "utf-8"));
		if (typeof config !== "object" || config === null || Array.isArray(config)) throw new Error("not an object");
	} catch (e) {
		if (e.code !== "ENOENT") {
			console.log(`setup-subagents: settings.json нечитаем (${e.message}) — не трогаю`);
			return;
		}
	}
	if (config.subagents === undefined || typeof config.subagents !== "object" || Array.isArray(config.subagents)) {
		if (config.subagents !== undefined) return; // broken shape — never clobber
		config.subagents = {};
	}
	const current = config.subagents.defaultSubagentOnlyExtensions;
	if (current === undefined) {
		config.subagents.defaultSubagentOnlyExtensions = [...PACK_ENTRIES];
		writeSettings();
		console.log(`setup-subagents: subagents.defaultSubagentOnlyExtensions -> pi-lsp + child-mcp записаны в ${settingsPath}`);
		return;
	}
	if (!Array.isArray(current)) return; // broken shape — never clobber
	// List-merge: дописываем только недостающие pak-записи, чужое не трогаем.
	let changed = false;
	// Собственные устаревшие пути чиним in place (переезд пака / смена layout).
	current.forEach((value, i) => {
		if (typeof value !== "string") return;
		if (fs.existsSync(lspPath) && value.includes("@ian-pascoe/pi-lsp") && value !== lspPath) {
			current[i] = lspPath;
			changed = true;
		} else if (childMcpPath && value.startsWith(packRoot) && value.includes("child-mcp") && value !== childMcpPath) {
			current[i] = childMcpPath;
			changed = true;
		}
	});
	// Убираем собственную инертную запись 2026-10-08 (не резолвится детьми — см. выше).
	const mcpIdx = current.indexOf("builtin:mcp");
	if (mcpIdx !== -1) {
		current.splice(mcpIdx, 1);
		changed = true;
	}
	for (const entry of PACK_ENTRIES) {
		if (!current.includes(entry)) {
			current.push(entry);
			changed = true;
		}
	}
	if (!changed) {
		console.log(`setup-subagents: defaultSubagentOnlyExtensions уже несёт pak-записи — не трогаю`);
		return;
	}
	writeSettings();
	console.log(`setup-subagents: defaultSubagentOnlyExtensions синхронизирован в ${settingsPath}`);

	function writeSettings() {
		const tmp = `${settingsPath}.${process.pid}.tmp`;
		fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", "utf-8");
		fs.renameSync(tmp, settingsPath);
	}
}

function main() {
	const configPath = path.join(os.homedir(), ".pi", "agent", "extensions", "subagent", "config.json");

	// Per-key set-if-absent — пользовательские значения не затираем.
	let config = {};
	let changed = false;
	if (fs.existsSync(configPath)) {
		try {
			const parsed = JSON.parse(fs.readFileSync(configPath, "utf-8"));
			if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) throw new Error("not an object");
			config = parsed;
		} catch (e) {
			console.log(`setup-subagents: config.json нечитаем (${e.message}) — не трогаю`);
			return;
		}
	}
	for (const [key, value] of Object.entries(TARGET)) {
		if (config[key] === undefined) {
			config[key] = value;
			changed = true;
		}
	}
	if (!changed) {
		console.log(`setup-subagents: config.json уже несёт все ключи — не трогаю`);
		return;
	}
	fs.mkdirSync(path.dirname(configPath), { recursive: true });
	const tmp = `${configPath}.${process.pid}.tmp`; // unique per run — no cross-write races
	fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", "utf-8");
	fs.renameSync(tmp, configPath);
	console.log(`setup-subagents: ключи записаны в ${configPath}`);
}

try {
	main();
	ensureChildOnlyExtensions();
} catch (e) {
	console.log(`setup-subagents: failed (${e.message}) — задайте intercomBridge вручную в ~/.pi/agent/extensions/subagent/config.json`);
}
// exit 0 on every path — never fail the install
