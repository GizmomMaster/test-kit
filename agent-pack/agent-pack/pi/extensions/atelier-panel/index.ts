/**
 * atelier-panel — bridge between pi's builtin MCP/LSP support and the
 * pi-atelier-sidebar-only sidebar (third-party tab protocol, channel
 * "pi-atelier:sidebar-panels", {version:1, register/unregister} events).
 *
 * Panels: agent-pack:mcp — MCP server statuses, derived from the registered
 * MCP tools (pi.getAllTools(), namespace "mcp__<server>") and the standard
 * mcp.json configs (connected = tools registered, the MCP support
 * registers them on connect; no push events exist for mcp.json servers);
 * pi ≥0.99.2 normalizes `-` to `_` in tool/namespace names (docs/mcp.md),
 * so config names and namespaces are matched normalized on both sides;
 * agent-pack:lsp — LSP servers from pi-lsp.json (incl. legacy *.pi/lsp.json)
 * with command availability marks; agent-pack:deps — tool dependencies
 * (pwsh/jq/curl + jb/roslyn-language-server) with install hints, shared
 * scan source with deps-guard (pi/extensions/deps-guard/tool-deps.ts).
 *
 * Subagents are shown by the built-in Atelier AGENT block (patch
 * pi-atelier-sidebar-only-subagent-rows.patch: live rows from pi-subagents
 * events) and by ACTIVITY while the Agent tool runs; the redundant
 * agent-pack:subagents panel was removed and its layout entry is pruned on
 * startup. Best-effort: without Atelier installed nobody listens to the
 * events. A panel is registered only while it has content.
 */
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import * as path from "node:path";
import * as os from "node:os";
import { existsSync, accessSync, readFileSync, writeFileSync } from "node:fs";
import { scanToolDeps } from "../deps-guard/tool-deps.ts";

const CHANNEL = "pi-atelier:sidebar-panels";
const PROTOCOL_VERSION = 1;
const SOURCE = "agent-pack";
const LOGO_ID = `${SOURCE}:logo`;
// `${SOURCE}:subagents` panel was removed (built-in Atelier AGENT block covers
// it) — the id is kept only to migrate the user's layout config.
const LEGACY_AGENTS_ID = `${SOURCE}:subagents`;
const MCP_ID = `${SOURCE}:mcp`;
const LSP_ID = `${SOURCE}:lsp`;
// Tool dependencies of the pack: skill scripts + .NET diagnostics layer
// (shared scan with deps-guard — pi/extensions/deps-guard/tool-deps.ts).
const DEPS_ID = `${SOURCE}:deps`;
// Prefix of pi's builtin MCP tool names and namespaces: tools register as
// `mcp__<server>__<tool>` with namespace `mcp__<server>` (see pi docs/mcp.md).
const MCP_NS_PREFIX = "mcp__";

const MAX_MCP_ROWS = 8;
const MAX_LSP_ROWS = 5;

// ── Company logo (figlet small: "ab_dgtl") ──────────────────
// Title prefixed with "!" = frameless mode (frameless-panels patch):
// no crown/border. Color role: accent.
const LOGO_TITLE = "!AB_DGTL";
const LOGO_TEXT_ROWS: string[] = [
	"       _         _      _   _",
	"  __ _| |__   __| |__ _| |_| |",
	" / _` | '_ \\ / _` / _` |  _| |",
	" \\__,_|_.__/_\\__,_\\__, |\\__|_|",
	"          |___|   |___/",
	" ", // vertical gap before the next panel
];
const LOGO_ROWS: Row[] = LOGO_TEXT_ROWS.map((text) => ({ text, role: "accent" }));

// Atelier user config: add our panels to the layout so they are visible
// without manual enabling (new contributed panels default to hidden).
const ATELIER_CONFIG_PATH = path.join(os.homedir(), ".pi", "agent", "pi-atelier.json");
let layoutNotified = false;

interface Row {
	text: string;
	role: string;
}

interface McpServerConfigEntry {
	name: string;
	enabled: boolean;
}

interface LspEntry {
	name: string;
	command: string;
}

// ── State (jiti caches the module across sessions — reset manually) ──

let revision = 0;
let registered = new Set<string>();
let apiRef: ExtensionAPI | null = null;
let cwdRef = "";
// layout auto-enable result for the current run
let layoutResult: "added" | "present" | "skipped" = "skipped";
// subscriptions to the current event bus (a new bus per session)
let unsubs: Array<() => void> = [];

function drain(): void {
	for (const off of unsubs) {
		try {
			off();
		} catch {
			/* already unsubscribed */
		}
	}
	unsubs = [];
	apiRef = null;
	panelFingerprints.clear();
	registered = new Set();
	cwdRef = "";
}

function trunc(s: string, max: number): string {
	return s.length > max ? s.slice(0, max - 1) + "…" : s;
}

function emitRegister(id: string, title: string, rows: Row[], requestId?: string): void {
	if (!apiRef || rows.length === 0) return;
	revision += 1;
	apiRef.events.emit(CHANNEL, {
		version: PROTOCOL_VERSION,
		type: "register",
		source: SOURCE,
		revision,
		panel: { id, title, rows },
		...(requestId ? { requestId } : {}),
	});
	registered.add(id);
}

function emitUnregister(id: string): void {
	if (!apiRef || !registered.has(id)) return;
	revision += 1;
	apiRef.events.emit(CHANNEL, {
		version: PROTOCOL_VERSION,
		type: "unregister",
		source: SOURCE,
		revision,
		id,
	});
	registered.delete(id);
}

// ── Panel rows ──

const MCP_MARKS: Record<string, [string, string, string]> = {
	// [маркер, пояснение словами, роль]. Роль — только значения SidebarPanelRole
	// протокола панелей Atelier (primary/accent/muted/dim/ready/working/warning/
	// error/input/output): неизвестные роли молча рендерятся без цвета.
	connected: ["✓", "", "ready"],
	// "*" instead of "⚡": U+26A1 is counted as width 2 by pi-tui but renders
	// as a single cell in many Windows terminals → the right border drifted.
	cached: ["*", "кэш", "ready"],
	failed: ["✗", "ошибка", "error"],
	"needs-auth": ["!", "нужна авторизация", "warning"],
	"not-connected": ["○", "не подключён", "muted"],
	disabled: ["–", "выключен", "dim"],
};

function mcpRows(): Row[] {
	const entries = mcpServersFromConfig();
	if (entries.length === 0) return [];
	// Live state: the builtin MCP support registers a server's tools (namespace
	// `mcp__<server>`) once it connects — tool presence is the connectivity
	// signal. Connected servers show a ✓ with tool count; the rest honestly
	// marked "no data" (connecting/failed/needs-auth are not distinguishable —
	// pi exposes no status events for mcp.json servers).
	const toolsByServer = new Map<string, number>();
	if (apiRef) {
		for (const tool of apiRef.getAllTools()) {
			const ns = tool.namespace?.name ?? "";
			const server = ns.startsWith(MCP_NS_PREFIX)
				? ns.slice(MCP_NS_PREFIX.length)
				: tool.name.startsWith(MCP_NS_PREFIX)
					? tool.name.slice(MCP_NS_PREFIX.length).split("__")[0]
					: "";
			if (server) {
				// pi ≥0.99.2: chars other than letters/digits/_ in server names
				// become `_` in tool/namespace names (docs/mcp.md) — match normalized.
				const key = server.replace(/-/g, "_");
				toolsByServer.set(key, (toolsByServer.get(key) ?? 0) + 1);
			}
		}
	}
	return entries.slice(0, MAX_MCP_ROWS).map((entry) => {
		const toolCount = toolsByServer.get(entry.name.replace(/-/g, "_")) ?? 0;
		const status = entry.enabled ? (toolCount > 0 ? "connected" : "not-connected") : "disabled";
		const [mark, word, role] = MCP_MARKS[status] ?? ["·", "статус неизвестен", "muted"];
		const tools = toolCount > 0 ? ` · ${toolCount}t` : "";
		// С пояснением имя короче — чтобы хвост строки не срезался рендерером.
		const name = trunc(entry.name, word ? 22 : 34);
		return {
			text: word ? `${mark} ${name} — ${word}${tools}` : `${mark} ${name}${tools}`,
			role,
		};
	});
}

// Standard MCP config paths (builtin precedence: project beats global):
// <cwd>/.pi/mcp.json and ~/.pi/agent/mcp.json; legacy adapter paths
// (<cwd>/.mcp.json, ~/.config/mcp/mcp.json) kept for fallback display.
function mcpServersFromConfig(): McpServerConfigEntry[] {
	const files = [
		path.join(cwdRef, ".pi", "mcp.json"),
		path.join(os.homedir(), ".pi", "agent", "mcp.json"),
		path.join(cwdRef, ".mcp.json"),
		path.join(os.homedir(), ".config", "mcp", "mcp.json"),
	];
	const entries: McpServerConfigEntry[] = [];
	for (const f of files) {
		if (!existsSync(f)) continue;
		const cfg = readJsonSafe(f) as { mcpServers?: Record<string, unknown> } | undefined;
		if (!cfg?.mcpServers || typeof cfg.mcpServers !== "object") continue;
		for (const [name, value] of Object.entries(cfg.mcpServers)) {
			if (entries.some((e) => e.name === name)) continue;
			const enabled =
				typeof value === "object" && value !== null && !Array.isArray(value)
					? (value as { enabled?: unknown }).enabled !== false
					: true;
			entries.push({ name, enabled });
		}
	}
	return entries;
}

// Tool dependency rows: одна строка с разделителем (как блок AGENT):
// «✓ pwsh · ✓ jq · …». Роль строки: ready если всё на месте, warning если
// есть отсутствующие (их видно по ✗; hint установки — в предупреждении
// deps-guard на старте сессии, чтобы строку панели не раздувать).
const TOOL_SHORT_NAMES: Record<string, string> = {
	"roslyn-language-server": "roslyn-ls",
};

function depsRows(): Row[] {
	const scan = scanToolDeps();
	if (scan.length === 0) return [];
	const missing = scan.filter((s) => !s.present);
	const text = scan.map((s) => `${s.present ? "✓" : "✗"} ${TOOL_SHORT_NAMES[s.tool] ?? s.tool}`).join(" · ");
	return [{ text, role: missing.length > 0 ? "warning" : "ready" }];
}

function commandExists(cmd: string): boolean {
	try {
		accessSync(cmd, undefined);
		return true;
	} catch {
		for (const dir of (process.env.PATH || "").split(path.delimiter)) {
			try {
				accessSync(path.join(dir, cmd), undefined);
				return true;
			} catch {
				/* not in this PATH dir */
			}
		}
		return false;
	}
}

function readJsonSafe(file: string): unknown {
	try {
		return JSON.parse(readFileSync(file, "utf8"));
	} catch {
		return undefined;
	}
}

// LSP configs: @ian-pascoe/pi-lsp format — key "lsp".servers in settings.json
// (global ~/.pi/agent/settings.json, trusted <ws>/.pi/settings.json), then
// @narumitw/pi-lsp legacy (<ws>/.pi/pi-lsp.json, ~/.pi/agent/pi-lsp.json), then
// legacy paths (.pi/lsp.json, ~/.pi/agent/lsp.json). Shape: flat map
// name->{command,extensions} or a {servers:{...}} wrapper.
function lspEntries(cwd: string): LspEntry[] {
	const settings = [
		path.join(os.homedir(), ".pi", "agent", "settings.json"),
		path.join(cwd, ".pi", "settings.json"),
	];
	for (const f of settings) {
		if (!existsSync(f)) continue;
		const cfg = readJsonSafe(f) as { lsp?: { servers?: Record<string, unknown> } } | undefined;
		const map = cfg?.lsp?.servers;
		if (!map || typeof map !== "object") continue;
		const out: LspEntry[] = [];
		for (const [name, entry] of Object.entries(map)) {
			if (!entry || typeof entry !== "object") continue;
			const cmd = String((entry as { command?: unknown }).command ?? "");
			if (cmd) out.push({ name, command: cmd });
		}
		if (out.length > 0) return out;
	}
	const files = [
		path.join(cwd, ".pi", "pi-lsp.json"),
		path.join(os.homedir(), ".pi", "agent", "pi-lsp.json"),
		path.join(cwd, ".pi", "lsp.json"),
		path.join(os.homedir(), ".pi", "agent", "lsp.json"),
	];
	for (const f of files) {
		if (!existsSync(f)) continue;
		const cfg = readJsonSafe(f) as { servers?: Record<string, unknown> } & Record<string, unknown> | undefined;
		if (!cfg || typeof cfg !== "object") continue;
		const map = (cfg.servers && typeof cfg.servers === "object" ? cfg.servers : cfg) as Record<string, unknown>;
		const out: LspEntry[] = [];
		for (const [name, entry] of Object.entries(map)) {
			if (!entry || typeof entry !== "object") continue;
			const cmdRaw = (entry as { command?: unknown }).command;
			const cmd = Array.isArray(cmdRaw) ? String(cmdRaw[0] ?? "") : typeof cmdRaw === "string" ? cmdRaw : "";
			out.push({ name, command: cmd });
		}
		if (out.length > 0) return out;
	}
	return [];
}

function lspRows(cwd: string): Row[] {
	const configured = lspEntries(cwd).slice(0, MAX_LSP_ROWS);
	if (configured.length > 0) {
		return configured.map((e) => ({
			text: e.command ? `${trunc(e.name, 28)} · ${trunc(e.command, 28)} ${commandExists(e.command) ? "✓" : "✗"}` : trunc(e.name, 44),
			role: e.command && !commandExists(e.command) ? "warning" : "muted",
		}));
	}
	// No configs — pi-lsp falls back to its built-in catalog; show only the
	// servers whose commands are actually found on the machine (informational
	// snapshot, not the source of truth).
	return BUILTIN_LSP.filter((e) => commandExists(e.command))
		.slice(0, MAX_LSP_ROWS)
		.map((e) => ({ text: `${trunc(e.name, 28)} · ${trunc(e.command, 28)} ✓`, role: "muted" }));
}

// Subset of the built-in @narumitw/pi-lsp catalog (command = command[0]).
const BUILTIN_LSP: LspEntry[] = [
	{ name: "csharp", command: "roslyn-language-server" },
	{ name: "fsharp", command: "fsautocomplete" },
	{ name: "biome", command: "biome" },
	{ name: "ty", command: "ty" },
	{ name: "ruff", command: "ruff" },
	{ name: "rust-analyzer", command: "rust-analyzer" },
	{ name: "gopls", command: "gopls" },
	{ name: "rubocop", command: "rubocop" },
	{ name: "zls", command: "zls" },
	{ name: "sourcekit-lsp", command: "sourcekit-lsp" },
	{ name: "clangd", command: "clangd" },
	{ name: "jdtls", command: "jdtls" },
	{ name: "kotlin-lsp", command: "kotlin-lsp" },
	{ name: "yaml-ls", command: "yaml-language-server" },
	{ name: "lua-ls", command: "lua-language-server" },
	{ name: "intelephense", command: "intelephense" },
	{ name: "dart", command: "dart" },
	{ name: "ocamllsp", command: "ocamllsp" },
	{ name: "bash-ls", command: "bash-language-server" },
	{ name: "terraform-ls", command: "terraform-ls" },
	{ name: "texlab", command: "texlab" },
	{ name: "clojure-lsp", command: "clojure-lsp" },
	{ name: "tinymist", command: "tinymist" },
	{ name: "haskell-ls", command: "haskell-language-server" },
];

/** Register/unregister all panels to match the current state. */
function syncPanels(requestId?: string): void {
	const logo = LOGO_ROWS;
	const mcp = mcpRows();
	const lsp = lspRows(cwdRef);
	const deps = depsRows();
	// Without a requestId (discover) — re-emit only when rows changed: refresh
	// triggers fire often, and every register event re-renders the sidebar.
	// Per-panel fingerprints: one static panel must not pin the others.
	const fingerprint = (rows: Row[]) => JSON.stringify(rows);
	emitPanel(LOGO_ID, LOGO_TITLE, logo, requestId, "logo", fingerprint(logo));
	emitPanel(MCP_ID, "MCP", mcp, requestId, "mcp", fingerprint(mcp));
	emitPanel(LSP_ID, "LSP", lsp, requestId, "lsp", fingerprint(lsp));
	emitPanel(DEPS_ID, "DEPS", deps, requestId, "deps", fingerprint(deps));
}

const panelFingerprints = new Map<string, string>();

function emitPanel(id: string, title: string, rows: Row[], requestId: string | undefined, key: string, fp: string): void {
	if (requestId === undefined && panelFingerprints.get(key) === fp) return; // no change
	panelFingerprints.set(key, fp);
	emitOrDrop(id, title, rows, requestId);
}

function emitOrDrop(id: string, title: string, rows: Row[], requestId?: string): void {
	if (rows.length > 0) emitRegister(id, title, rows, requestId);
	else if (registered.has(id)) emitUnregister(id);
}

// ── Auto-enable our panels in the Atelier layout ──

// Atelier built-in sidebar blocks (BUILTIN_SIDEBAR_PANEL_IDS of
// pi-atelier-sidebar-only/src/sidebar-panels.js, product order). Listed here
// explicitly so MCP can be pinned below all of them; keep in sync if the
// upstream set ever changes.
const ATELIER_BUILTIN_IDS = ["agent", "activity", "alerts", "todos", "context", "workspace", "usage", "tools"];

/** Ensure {id, visible:true} entries for our panels in the user's Atelier
 *  config, with MCP pinned to the bottom of the sidebar (below all builtins),
 *  and prune the removed Sub-agents panel entry. Idempotent and respects
 *  manual choices: once every expected id has an entry (even visible:false)
 *  the stored order is authoritative and the file is left untouched.
 *  Returns "added" | "present" | "skipped". */
function ensureLayoutEntries(): "added" | "present" | "skipped" {
	try {
		let cfg: Record<string, unknown> = {};
		if (existsSync(ATELIER_CONFIG_PATH)) {
			const parsed = JSON.parse(readFileSync(ATELIER_CONFIG_PATH, "utf8"));
			if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return "skipped";
			cfg = parsed;
		}
		const raw = Array.isArray(cfg.sidebarPanelLayout) ? (cfg.sidebarPanelLayout as Array<Record<string, unknown>>) : [];
		// The Sub-agents panel was removed; its layout entry points to nothing —
		// drop the dead slot.
		const layout = raw.filter((e) => !(e && typeof e.id === "string" && e.id === LEGACY_AGENTS_ID));
		const pruned = layout.length !== raw.length;
		const idsOf = (list: Array<Record<string, unknown>>) =>
			new Set(list.filter((e) => e && typeof e.id === "string").map((e) => e.id as string));
		const existing = idsOf(layout);
		// Stable state: logo/LSP/DEPS/MCP and every builtin are listed — whatever
		// order the user picked now is kept as-is.
		if (!pruned && [LOGO_ID, LSP_ID, DEPS_ID, MCP_ID, ...ATELIER_BUILTIN_IDS].every((id) => existing.has(id))) return "present";
		// Rebuild: keep existing entries in place, then append the missing
		// pieces — LSP and DEPS next to their neighbors, builtins in product order
		// — and move MCP to the very end (bottom of the sidebar).
		if (!existing.has(LOGO_ID)) layout.unshift({ id: LOGO_ID, visible: true });
		const mcpIdx = layout.findIndex((e) => e && typeof e.id === "string" && e.id === MCP_ID);
		const mcpEntry = mcpIdx >= 0 ? layout[mcpIdx] : undefined; // keeps its visibility flag
		if (mcpIdx >= 0) layout.splice(mcpIdx, 1);
		const remaining = idsOf(layout);
		if (!remaining.has(LSP_ID)) layout.push({ id: LSP_ID, visible: true });
		if (!remaining.has(DEPS_ID)) layout.push({ id: DEPS_ID, visible: true });
		for (const id of ATELIER_BUILTIN_IDS) {
			if (!remaining.has(id)) layout.push({ id, visible: true });
		}
		layout.push(mcpEntry ?? { id: MCP_ID, visible: true });
		cfg.sidebarPanelLayout = layout;
		writeFileSync(ATELIER_CONFIG_PATH, `${JSON.stringify(cfg, null, 2)}\n`, "utf8");
		return "added";
	} catch {
		return "skipped";
	}
}

// ── Расширение ──

export default function (pi: ExtensionAPI): void {
	// A new EventBus is created per session (/new, resume, fork, reload) while
	// jiti keeps this module cached — release old-bus subscriptions first.
	drain();
	apiRef = pi;
	// Write the config BEFORE Atelier loads its settings (factories run in
	// pack-manifest order) — panels are visible right after the first /reload.
	layoutResult = ensureLayoutEntries();

	// Recompute MCP rows from getAllTools(). pi exposes no status events for
	// mcp.json servers, so the panel polls on cheap session signals instead:
	// turn boundaries (startup connects land before the first turn ends) and
	// MCP tool calls (drops/reconnects manifest around calls). syncPanels
	// dedupes — a re-emit happens only when rows actually changed.
	const refreshMcp = () => syncPanels();

	unsubs.push(
		pi.events.on(CHANNEL, (data: unknown) => {
			const ev = data as { version?: number; type?: string; requestId?: string };
			if (ev?.version === PROTOCOL_VERSION && ev.type === "discover" && typeof ev.requestId === "string") {
				syncPanels(ev.requestId);
			}
		}),
		pi.on("turn_end", refreshMcp),
		pi.on("tool_execution_end", (event: { toolName?: string }) => {
			if (event.toolName?.startsWith(MCP_NS_PREFIX)) refreshMcp();
		}),
		pi.on("session_shutdown", () => {
			// Unregister all panels on session teardown (free UI slots). Best-effort:
			// after ctx.reload()/session replacement the old bus is stale and emit
			// throws "extension ctx is stale" — panels die with the session anyway.
			try {
				for (const id of [...registered]) emitUnregister(id);
			} catch {
				/* stale bus after session replacement/reload — nothing to clean up */
			}
			drain();
		}),
	);

	pi.on("session_start", async (_event: unknown, ctx: ExtensionContext) => {
		cwdRef = ctx.cwd;
		syncPanels();
		// Notify once per process when the config was created or updated.
		if (!layoutNotified && layoutResult === "added") {
			layoutNotified = true;
			ctx.ui?.notify?.("Atelier: панели MCP, LSP и DEPS включены в сайдбар (конфиг pi-atelier.json обновлён)", "info");
		}
	});
}
