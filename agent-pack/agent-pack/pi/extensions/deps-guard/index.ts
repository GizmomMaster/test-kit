/**
 * deps-guard — self-heals bundled dependencies after a local-path install.
 *
 * `pi install <local path>` records the package in settings.json but never
 * runs npm (pi does that only for npm/git sources). On a fresh clone
 * node_modules/ is absent, so the bundled extensions (Atelier sidebar, MCP,
 * LSP, todo, ask_user_question, subagents Agent tool, provider wizard)
 * silently drop out of every session.
 *
 * This extension checks the pinned dependencies once at load. Absent deps
 * AND exact-pin version drift (a bump in package.json that git pull / `pi
 * update` alone never installs — npm is not rebuilt on an existing clone)
 * both trigger a background `npm ci` on session start (one fallback retry
 * with plain `npm install`) and tell the user to restart pi when done.
 * A marker lock (.deps-installing, gitignored) prevents concurrent installs
 * from several sessions and distinguishes "still installing" from "crashed"
 * via recorded pids; orphaned markers are swept on the next session start.
 * /deps-repair re-triggers manually. PI_OFFLINE skips the background network
 * work. In a healthy checkout the extension costs one small-file check per
 * session start.
 *
 * Additionally warns once per session when tool dependencies are absent
 * from PATH: skill scripts (pwsh/jq/curl on Windows, jq/curl elsewhere) and
 * the .NET diagnostics layer (jb = headless Rider inspections for
 * jb-inspect.sh, roslyn-language-server = C# LSP server for pi-lsp) —
 * fs-only scan incl. the ~/.dotnet/tools fallback (dotnet global tools may
 * be missing from PATH), notify-only; the install itself lives in
 * scripts/setup.ps1 (winget + dotnet tool) and scripts/setup-linux.sh
 * (apt/dnf/brew/... + dotnet tool).
 *
 * Also syncs the pack agents on session start. pi packages cannot declare
 * custom agents as resources (pi RESOURCE_TYPES: extensions/skills/prompts/
 * themes), so `pi install` copies none of them — the only delivery channel
 * is the global folder ~/.pi/agent/agents. This extension mirrors
 * <pack>/dist/pi/agents/*.md there: files missing or differing in content
 * are overwritten byte-exact; files the pack does not own are left alone;
 * deletions never happen. Pack-owned agents are source-of-truth — hand-edits
 * to them are intentionally replaced on the next session start.
 *
 * The global instructions file ~/.pi/agent/AGENTS.md has the same delivery
 * gap: setup scripts and npm postinstall refresh it, but neither runs on
 * `pi update --extensions` (npm is not rebuilt on an existing clone) nor on a
 * local-path install (pi skips npm) — facts: a rule accepted in a morning run
 * was absent from an afternoon session's context. The extension mirrors
 * <pack>/pi/instructions/AGENTS.md there at session start with the exact
 * semantics of scripts/setup-instructions.js: managed marker -> refresh,
 * foreign file -> backed up first, never clobbered. The default MCP server
 * entries get the same treatment (ensureMcpServers): scripts/setup-mcp.js writes
 * `microsoft-learn` and `abdt-mcp` (the knowledge-base wiki server) into
 * ~/.pi/agent/mcp.json via npm postinstall, which never runs on `pi
 * update`/local-path installs — the built-in `builtin:mcp`
 * extension (the pack's single MCP channel since the adapter retirement)
 * reads exactly that file. The stale `-builtin:mcp` marker from the adapter
 * era gets the inverse treatment (ensureBuiltinMcpEnabled): the marker keeps
 * the built-in extension disabled, leaving MCP off with neither layer
 * available — the extension removes it at session start (see
 * scripts/setup-mcp.js, the npm postinstall path). All syncs take effect in NEW sessions.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { spawn } from "node:child_process";
import { scanToolDeps } from "./tool-deps.ts";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";

type Level = "info" | "warning" | "error";
type Notify = (message: string, level: Level) => void;

const moduleDir = path.dirname(fileURLToPath(import.meta.url));

// Works from both layouts: dist (<pack>/dist/pi/extensions/deps-guard -> the
// first three ancestors end at dist/) and source (<pack>/pi/extensions/
// deps-guard). Take the first ancestor holding package.json.
function findPackRoot(): string | undefined {
	const candidates = [
		path.resolve(moduleDir, "..", "..", ".."),
		path.resolve(moduleDir, "..", "..", "..", ".."),
	];
	return candidates.find((d) => fs.existsSync(path.join(d, "package.json")));
}

const packRoot = findPackRoot();

const missingDeps: string[] = (() => {
	if (!packRoot) return [];
	try {
		const pkg = JSON.parse(fs.readFileSync(path.join(packRoot, "package.json"), "utf-8")) as {
			dependencies?: Record<string, string>;
		};
		const nm = path.join(packRoot, "node_modules");
		const out: string[] = [];
		for (const [name, wanted] of Object.entries(pkg.dependencies ?? {})) {
			const dir = path.join(nm, name);
			if (!fs.existsSync(dir)) {
				out.push(name);
				continue;
			}
			// Version drift: npm is never rebuilt on `pi update`/git pull, so an
			// exact-pinned dep bumped in package.json (e.g. pi-lsp in a release)
			// stays stale on machines updated by pull alone. Exact pins compare
			// as strings; ranges (^/~) are skipped — no semver parser here.
			if (/^[~^]/.test(wanted)) continue;
			try {
				const installed = JSON.parse(fs.readFileSync(path.join(dir, "package.json"), "utf-8")) as {
					version?: string;
				};
				if (installed.version && installed.version !== wanted) out.push(name);
			} catch {
				/* unreadable — presence check passed, leave it to npm */
			}
		}
		return out;
	} catch {
		return [];
	}
})();

const LOCK_NAME = ".deps-installing";

const lockFile = () => path.join(packRoot!, LOCK_NAME);

type LockInfo = { pid?: number; npmPid?: number; startedAt?: number };

function readLock(): LockInfo {
	try {
		return JSON.parse(fs.readFileSync(lockFile(), "utf-8")) as LockInfo;
	} catch {
		return {};
	}
}

function pidAlive(pid: number): boolean {
	if (!Number.isInteger(pid) || pid <= 0) return false;
	try {
		process.kill(pid, 0);
		return true;
	} catch (e) {
		return (e as NodeJS.ErrnoException)?.code === "EPERM"; // alive but not ours
	}
}

// --- tool dependencies for bundled skill scripts + diagnostics layer -------
// pwsh/jq/curl — скрипты скиллов; jb + roslyn-language-server — слой
// диагностики .NET. Скан общий со статус-панелью (atelier-panel) — один
// источник в ./tool-deps.ts. Notify-only: installing system packages from a
// session start is too invasive — scripts/setup.ps1 (winget + dotnet tool)
// and scripts/setup-linux.sh (package manager + dotnet tool) do the install.
function missingTools(): { tool: string; hint: string }[] {
	return scanToolDeps()
		.filter((s) => !s.present)
		.map((s) => ({ tool: s.tool, hint: s.hint }));
}

/** True while either recorded process (installer session or its npm tree) is alive. */
function lockHeldByLiveProcess(): boolean {
	const data = readLock();
	return pidAlive(data.pid ?? -1) || pidAlive(data.npmPid ?? -1);
}

function acquireLock(): boolean {
	const claim = () => {
		const fd = fs.openSync(lockFile(), "wx");
		fs.writeSync(fd, JSON.stringify({ pid: process.pid, startedAt: Date.now() }));
		fs.closeSync(fd);
	};
	if (lockHeldByLiveProcess()) return false;
	try {
		claim();
		return true;
	} catch {
		fs.rmSync(lockFile(), { force: true }); // leftover marker — take over
		try {
			claim();
			return true;
		} catch {
			return false; // lost the race to a third process
		}
	}
}

function releaseLock(): void {
	fs.rmSync(lockFile(), { force: true });
}

// pi-subagents (nicobailon) integration. Two touchpoints:
//
// 1. Extension config `~/.pi/agent/extensions/subagent/config.json` — pack
//    defaults: `intercomBridge.mode: "always"` (каждый ребёнок получает
//    contact_supervisor; канал вопросов человеку — вместо удалённого
//    ask-bridge/ask_user). Остальные ключи не пишем: `asyncByDefault`
//    оставляем умолчанию (true — паритет с tintinweb 0.19.0, который тоже
//    был background-by-default).
//
// 2. Pi-settings key `subagents.disableBuiltins: true` — прячет встроенные
//    типы (scout, researcher, worker, …): canon определяет своих агентов,
//    билтины только мусорят в списке типов (аналог tintinweb-настройки
//    disableDefaultAgents). Ключ живёт в settings.json (не в config.json) —
//    так читает nicobailon (docs/configuration.md).
const SUBAGENT_EXT_CONFIG = path.join(os.homedir(), ".pi", "agent", "extensions", "subagent", "config.json");
const SUBAGENT_EXT_KEYS = { intercomBridge: { mode: "always" }, forceTopLevelAsync: true };

// Per-key set-if-absent merge (atomic tmp+rename): гарантирует intercomBridge
// (contact_supervisor у каждого ребёнка) и forceTopLevelAsync (все делегации в
// фоне — foreground-дети ambient-тулов не получают, кейс LP-5530). Явные значения
// пользователя не затираем.
function ensureSubagentExtensionConfig(): boolean {
	try {
		let config: Record<string, unknown> = {};
		let exists = false;
		try {
			const parsed: unknown = JSON.parse(fs.readFileSync(SUBAGENT_EXT_CONFIG, "utf8"));
			if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) return false; // broken shape — never clobber
			config = parsed as Record<string, unknown>;
			exists = true;
		} catch (e) {
			if ((e as NodeJS.ErrnoException)?.code !== "ENOENT") return false; // unreadable — never clobber
		}
		let changed = false;
		for (const [key, value] of Object.entries(SUBAGENT_EXT_KEYS)) {
			if (config[key] === undefined) {
				config[key] = value;
				changed = true;
			}
		}
		if (!changed && exists) return false;
		fs.mkdirSync(path.dirname(SUBAGENT_EXT_CONFIG), { recursive: true });
		const tmp = `${SUBAGENT_EXT_CONFIG}.${process.pid}.tmp`;
		fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", "utf-8");
		fs.renameSync(tmp, SUBAGENT_EXT_CONFIG);
		return true;
	} catch {
		return false;
	}
}

// Per-key set-if-absent in settings.json (merge, atomic tmp+rename): ensures
// `subagents.disableBuiltins: true` and `subagents.defaultSubagentOnlyExtensions`
// (child-only pack extensions: pi-lsp + child-mcp shim) unless the user already
// set the key (any value — их явный выбор тоже уважаем). An existing `subagents`
// object with other keys (defaultModel, agentOverrides…) is preserved and merged.

// Child-only расширения детей-сабагентов (грузятся ребёнку и в foreground, и в фоне,
// независимо от ambient-дискавери): pi-lsp — lsp_*-тулы всем детям конвейера; child-mcp —
// полный builtin MCP родителя (mcp.json: abdt-mcp wiki + microsoft-learn) через пакетный
// экспорт createMcpExtension — канал доставки wiki-стандартов полнодоступным и
// allowlist-детям (allowlist-агенты несут bare-имена mcp__abdt_mcp__wiki_* — проходят
// в effectiveToolAllowlist ребёнка и активируют зарегистрированные шимом тула; см.
// $PiToolMap в generate.ps1; план wiki-mcp-migration, верифицировано live 2026-10-28/30).
// Записи "builtin:mcp" нет: живьём проверено, что SDK-дети не резолвят
// builtin-имена в additionalExtensionPaths (нет реестра builtin-расширений), инертная
// запись 2026-10-08 убирается ниже. Селектор mcp:<server> с шимом не сочетается
// (две MCP-фабрики в одном ребёнке = жёсткое падение запуска, live 2026-10-28) —
// канон эмитит только bare-имена. Пути абсолютные, т.к.
// настройки глобальные, а пак живёт в локальном клоне; см. docs pi-subagents:
// defaultSubagentOnlyExtensions "preserves ambient extension discovery". Список
// мержится: недостающие pak-записи дописываем, собственные устаревшие пути чиним,
// чужие записи пользователя не трогаем.
function lspChildExtensionPath(): string | undefined {
	if (!packRoot) return undefined;
	const p = path.join(packRoot, "node_modules", "@ian-pascoe", "pi-lsp", "src", "index.ts");
	return fs.existsSync(p) ? p : undefined;
}
// child-mcp шим: dist-копия — зеркалится генератором из pi/extensions; src-копия как
// fallback для раскладок без генерации dist. В package.json pi.extensions шим НЕ входит:
// манифестные расширения грузятся и в primary, где шим затенил бы builtin /mcp
// («registers command /mcp, so built-in extension mcp was not loaded», live 2026-10-30);
// единственный канал — defaultSubagentOnlyExtensions (child-only).
function childMcpExtensionPath(): string | undefined {
	if (!packRoot) return undefined;
	const candidates = [
		path.join(packRoot, "dist", "pi", "extensions", "child-mcp", "index.ts"),
		path.join(packRoot, "pi", "extensions", "child-mcp", "index.ts"),
	];
	return candidates.find((p) => fs.existsSync(p));
}
function ensureSubagentsSettings(): boolean {
	const isRecord = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);
	try {
		let config: Record<string, unknown>;
		try {
			const parsed: unknown = JSON.parse(fs.readFileSync(PI_SETTINGS, "utf8"));
			if (!isRecord(parsed)) return false; // corrupt or non-object — never clobber
			config = parsed;
		} catch (e) {
			if ((e as NodeJS.ErrnoException)?.code !== "ENOENT") return false; // unreadable — never clobber
			config = {}; // file absent — create it below
		}
		const lspPath = lspChildExtensionPath();
		const childMcpPath = childMcpExtensionPath();
		const packChildEntries = [lspPath, childMcpPath].filter((p): p is string => !!p);
		if (packChildEntries.length === 0) return false; // pack root unresolved — не пишем нечекаемое
		let changed = false;
		if (config.subagents === undefined) {
			config.subagents = { disableBuiltins: true, defaultSubagentOnlyExtensions: [...packChildEntries] };
			changed = true;
		} else if (isRecord(config.subagents)) {
			// disableBuiltins: set-if-absent (явный false пользователя уважаем)
			if (config.subagents.disableBuiltins === undefined) {
				config.subagents.disableBuiltins = true;
				changed = true;
			}
			// defaultSubagentOnlyExtensions: list-merge — дописываем недостающие pak-записи,
			// чужой список пользователя не трогаем; собственный устаревший pi-lsp путь чиним in place.
			const current = config.subagents.defaultSubagentOnlyExtensions;
			if (current === undefined) {
				config.subagents.defaultSubagentOnlyExtensions = [...packChildEntries];
				changed = true;
			} else if (Array.isArray(current)) {
				for (let i = 0; i < current.length; i++) {
					const value = current[i];
					if (typeof value !== "string") continue;
					if (lspPath && value.includes("@ian-pascoe/pi-lsp") && value !== lspPath) {
						current[i] = lspPath; // собственный устаревший pi-lsp путь — чиним
						changed = true;
					}
					else if (childMcpPath && value.startsWith(packRoot!) && value.includes("child-mcp") && value !== childMcpPath) {
						current[i] = childMcpPath; // собственный устаревший путь шима — чиним
						changed = true;
					}
				}
				// Убираем собственную инертную запись 2026-10-08 (не резолвится детьми).
				const mcpIdx = current.indexOf("builtin:mcp");
				if (mcpIdx !== -1) {
					current.splice(mcpIdx, 1);
					changed = true;
				}
				for (const entry of packChildEntries) {
					if (!current.includes(entry)) {
						current.push(entry);
						changed = true;
					}
				}
			} // не-массив — broken shape, never clobber
		} else {
			return false; // broken shape — never clobber
		}
		if (!changed) return false;
		fs.mkdirSync(path.dirname(PI_SETTINGS), { recursive: true });
		const tmp = `${PI_SETTINGS}.${process.pid}.tmp`;
		fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", "utf8");
		fs.renameSync(tmp, PI_SETTINGS);
		return true;
	} catch {
		return false; // best-effort — never break the session
	}
}

// --- global agents sync --------------------------------------------------------
// Pack-owned delivery for agent files (see header comment). Runs on every
// session start; healthy state costs one readdir + N small reads.
function syncGlobalAgents(): string[] {
	const sourceDir = path.join(packRoot!, "dist", "pi", "agents");
	const targetDir = path.join(os.homedir(), ".pi", "agent", "agents");
	let sources: string[];
	try {
		sources = fs.readdirSync(sourceDir).filter((f) => f.endsWith(".md"));
	} catch {
		return []; // broken checkout — nothing to sync from
	}
	const updated: string[] = [];
	for (const name of sources) {
		try {
			const src = fs.readFileSync(path.join(sourceDir, name));
			const dst = path.join(targetDir, name);
			let current: Buffer | null = null;
			try {
				current = fs.readFileSync(dst);
			} catch {
				/* absent or unreadable -> rewrite */
			}
			if (!current || !current.equals(src)) {
				fs.mkdirSync(targetDir, { recursive: true });
				fs.writeFileSync(dst, src);
				updated.push(name);
			}
		} catch {
			/* unreadable source file — skip it, never break the session */
		}
	}
	return updated;
}

// --- lazy pack anchors (~/.agent-pack/refs, ~/.agent-pack/skills) -------------
// Canon bodies reference pack resources through these neutral anchors. The
// junction/symlink installers create them (Kilo/Claude flow), but pi-install
// flows (local path / `pi update --extensions`) never run npm postinstall —
// so anchors would dangle on a pure-pi machine. Set-if-absent here: an
// existing live link is never touched, a dangling one (pack moved) is
// repointed, a real directory in place of an anchor is left alone.
function ensurePackAnchors(): string[] {
	if (!packRoot) return [];
	const agentPack = path.join(os.homedir(), ".agent-pack");
	const created: string[] = [];
	for (const name of ["refs", "skills"]) {
		const link = path.join(agentPack, name);
		const target = path.join(packRoot, name);
		let st: fs.Stats | null = null;
		try {
			st = fs.lstatSync(link);
		} catch {
			/* absent -> create */
		}
		if (st) {
			if (!st.isSymbolicLink()) continue; // foreign directory/file — never clobber
			try {
				fs.statSync(link); // resolves — live link
				continue;
			} catch {
				try {
					fs.unlinkSync(link); // dangling (pack moved) — repoint
				} catch {
					continue;
				}
			}
		}
		try {
			fs.mkdirSync(agentPack, { recursive: true });
			fs.symlinkSync(target, link, process.platform === "win32" ? "junction" : "dir");
			created.push(`~/.agent-pack/${name}`);
		} catch {
			/* best-effort — never break the session */
		}
	}
	return created;
}

// --- global instructions sync --------------------------------------------------
// Same delivery gap as agents (see header comment): ~/.pi/agent/AGENTS.md is
// refreshed by setup scripts and npm postinstall, but neither runs on
// `pi update --extensions` (npm is not rebuilt on an existing clone) nor on a
// local-path install (pi skips npm). Mirror the one pack-owned file with the
// exact semantics of scripts/setup-instructions.js: absent/identical/managed
// -> install/skip/refresh; foreign (unmarked, non-empty) -> backed up first,
// never clobbered.
function syncGlobalInstructions(): string[] {
	const source = path.join(packRoot!, "pi", "instructions", "AGENTS.md");
	const target = path.join(os.homedir(), ".pi", "agent", "AGENTS.md");
	const MARKER = "<!-- agent-pack-managed";
	try {
		const src = fs.readFileSync(source, "utf8");
		// a source without the marker would create an orphan uninstall cannot
		// recognize — setup-instructions.js refuses it, so do we
		if (!src.startsWith(MARKER)) return [];
		let current: string | null = null;
		try {
			current = fs.readFileSync(target, "utf8");
		} catch {
			/* absent or unreadable -> install */
		}
		if (current === src) return [];
		if (current !== null && !current.startsWith(MARKER) && current.trim() !== "") {
			// foreign file — same backup as the setup scripts, never clobbered
			const stamp = new Date().toISOString().replace(/[-:T]/g, "").replace(/^(\d{8})(\d{6}).*$/, "$1-$2");
			fs.copyFileSync(target, `${target}.backup-${stamp}`);
		}
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, src);
		return ["AGENTS.md"];
	} catch {
		/* unreadable source/backup failure — skip it, never break the session */
	}
	return [];
}

// --- pack MCP servers ensure (microsoft-learn + abdt-mcp) ---------------------
// Same delivery gap as agents and AGENTS.md: scripts/setup-mcp.js writes the
// default `microsoft-learn` AND `abdt-mcp` (knowledge-base wiki, wiki_* tools;
// docs/plans/wiki-mcp-migration) entries into ~/.pi/agent/mcp.json only via
// npm postinstall, and postinstall never runs on `pi update` (npm is not rebuilt
// on an existing clone) nor on a local-path install (pi skips npm) — while
// the built-in `builtin:mcp` extension (the pack's single MCP channel since
// the pi-mcp-adapter retirement, 2026-10-08) reads exactly that file. Without
// the entries the servers never connect: agents' wiki mandate (abdt-mcp) and
// .NET-docs lookup (microsoft-learn) fall back to nothing. Ensure the entries
// on every session start with the EXACT setup-mcp.js semantics: same file and
// same entry shapes (keep both copies of SERVERS in sync); entry present (any
// fields, incl. `enabled: false`) or broken-shaped -> untouched; missing ->
// added with `exposure: "direct"` (declares the tools to the model instead of
// the codemode default); corrupt JSON -> never clobbered. Project-layer
// `.pi/mcp.json` overrides and per- server opt-out (`/mcp disable`) live in
// another file this guard never sees or reverses.
// Pi-version compatibility rides the same guaranteed channel: npm preinstall
// warns via scripts/check-pi-version.js, but local-path installs and pack
// updates (`pi update --extensions`) never re-run npm — so the extension probes
// the running pi against package.json `piCompat` at every session start
// (warning-only; shared logic in scripts/pi-compat.js).
function ensureMcpServers(): string[] {
	const target = path.join(os.homedir(), ".pi", "agent", "mcp.json");
	// Keep in sync with SERVERS of scripts/setup-mcp.js.
	const SERVERS: { name: string; entry: Record<string, unknown> }[] = [
		{ name: "microsoft-learn", entry: { url: "https://learn.microsoft.com/api/mcp", exposure: "direct" } },
		{ name: "abdt-mcp", entry: { url: "https://llm-mcp-server-back.dev.akbars.ru/mcp", exposure: "direct" } }, // корпоративная wiki (wiki_*-тулы); TLS — см. setup-mcp.js warnTlsEnvIfMissing
	];
	const isRecord = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);
	try {
		let config: Record<string, unknown> = {};
		try {
			const parsed: unknown = JSON.parse(fs.readFileSync(target, "utf8"));
			if (!isRecord(parsed)) return []; // corrupt or non-object — never clobber
			config = parsed;
			if (config.mcpServers !== undefined && !isRecord(config.mcpServers)) return []; // broken shape — never clobber
		} catch (e) {
			if ((e as NodeJS.ErrnoException)?.code !== "ENOENT") return []; // unreadable — never clobber
		}
		if (!isRecord(config.mcpServers)) config.mcpServers = {};
		const servers = config.mcpServers as Record<string, unknown>;
		let added = 0;
		for (const { name, entry } of SERVERS) {
			if (servers[name] !== undefined) continue; // present (any fields, incl. enabled:false — user's choice) or broken entry — never clobber
			servers[name] = { ...entry };
			added += 1;
		}
		if (added === 0) return [];
		fs.mkdirSync(path.dirname(target), { recursive: true });
		const tmp = `${target}.${process.pid}.tmp`; // unique per run — no cross-write races
		fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", "utf8");
		fs.renameSync(tmp, target);
		return ["agent/mcp.json"];
	} catch {
		/* best-effort — never break the session */
	}
	return [];
}

// --- pi settings: stale -builtin:mcp marker cleanup -------------------------
// Inverse of the retired adapter-era ensureBuiltinMcpDisabled: the pack no
// longer ships pi-mcp-adapter, so the built-in `builtin:mcp` extension is the
// single MCP channel — but a marker written earlier (setup-builtin-mcp.js or
// this guard's old branch) keeps it disabled, leaving MCP off with neither
// layer available. Remove-if-present; other entries preserved; corrupt
// settings and non-array `extensions` untouched. Idempotent: absent marker ->
// no write. See scripts/setup-mcp.js (the npm postinstall path).
const PI_SETTINGS = path.join(os.homedir(), ".pi", "agent", "settings.json");
const BUILTIN_MCP_DISABLE_ENTRY = "-builtin:mcp";

function ensureBuiltinMcpEnabled(): boolean {
	const isRecord = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);
	try {
		let config: Record<string, unknown>;
		try {
			const parsed: unknown = JSON.parse(fs.readFileSync(PI_SETTINGS, "utf8"));
			if (!isRecord(parsed)) return false; // corrupt or non-object — never clobber
			config = parsed;
		} catch (e) {
			if ((e as NodeJS.ErrnoException)?.code !== "ENOENT") return false; // unreadable — never clobber
			return false; // file absent — nothing to clean
		}
		if (config.extensions !== undefined && !Array.isArray(config.extensions)) return false; // broken shape — never clobber
		if (!Array.isArray(config.extensions)) return false;
		if (!config.extensions.includes(BUILTIN_MCP_DISABLE_ENTRY)) return false;
		config.extensions = (config.extensions as string[]).filter((e) => e !== BUILTIN_MCP_DISABLE_ENTRY);
		fs.mkdirSync(path.dirname(PI_SETTINGS), { recursive: true });
		const tmp = `${PI_SETTINGS}.${process.pid}.tmp`; // unique per run — no cross-write races
		fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", "utf8");
		fs.renameSync(tmp, PI_SETTINGS);
		return true;
	} catch {
		return false; // best-effort — never break the session
	}
}

// --- pi version compatibility guard -------------------------------------
// Warning-only mirror of the npm preinstall check (scripts/check-pi-version.js):
// on local-path installs and `pi update`, npm never re-runs, so this is the
// only channel that would ever tell the human about an incompatible pi.
// Shared pure logic lives in scripts/pi-compat.js (loaded through Node's own
// require so one implementation serves both consumers); if the module cannot
// be loaded the guard stays silent rather than break the session.
type PiCompat = {
	loadRequiredRange(packRoot: string): string | null;
	satisfies(version: string, range: string): boolean;
	probePiVersion(): string | null;
};

const piCompatModule: PiCompat | null = (() => {
	if (!packRoot) return null;
	try {
		const nodeRequire = createRequire(import.meta.url);
		const mod = nodeRequire(path.join(packRoot, "scripts", "pi-compat.js")) as Record<string, unknown>;
		return typeof mod.loadRequiredRange === "function" && typeof mod.satisfies === "function" && typeof mod.probePiVersion === "function"
			? mod as unknown as PiCompat
			: null;
	} catch {
		return null; // best-effort — never break the session
	}
})();

let piVersionChecked = false;

/** Probe once per process; notify when the running pi is out of the declared range. */
function checkPiVersion(notify: Notify | null): void {
	if (!piCompatModule || !notify || piVersionChecked) return;
	piVersionChecked = true;
	try {
		const range = piCompatModule.loadRequiredRange(packRoot!);
		if (!range) return;
		const version = piCompatModule.probePiVersion();
		if (!version) return; // undetectable pi — stay silent, never a false alarm
		if (!piCompatModule.satisfies(version, range)) {
			notify(
				`agent-pack: несовместимая версия pi: пак рассчитан на ${range}, установлена ${version}. Обновите pi: «pi update» (или npm i -g @earendil-works/pi-coding-agent@latest) — функции пака могут работать некорректно.`,
				"warning",
			);
		}
	} catch {
		/* best-effort — never break the session */
	}
}

export default function (pi: ExtensionAPI): void {
	// Not loaded from the pack itself (copied elsewhere in dev): nothing to guard.
	if (!packRoot) return;

	function say(notify: Notify | null, message: string, level: Level): void {
		if (!notify) return;
		try {
			notify(message, level);
		} catch {
			/* ui/session may be gone by the time the child exits */
		}
	}

	function runNpm(args: string[], notify: Notify | null, allowFallback: boolean): void {
		// Route through the platform shell: npm is a .cmd batch file on Windows
		// and CreateProcess cannot launch .bat/.cmd directly (EINVAL since the
		// CVE-2024-27980 hardening); args are fixed tokens, no user input.
		// stdio is fully ignored so the child outlives print-mode pi exits;
		// diagnostics on failure live in npm's own logs (~/.npm/_logs).
		const isWin = process.platform === "win32";
		const inner = `npm ${args.join(" ")}`;
		const bin = isWin ? "cmd.exe" : "sh";
		const argv = isWin ? ["/d", "/s", "/c", inner] : ["-c", inner];
		let child;
		try {
			child = spawn(bin, argv, {
				cwd: packRoot,
				stdio: "ignore",
				detached: true,
				windowsHide: true,
			});
		} catch (e) {
			releaseLock();
			say(notify, `agent-pack: не удалось запустить npm (${(e as Error).message}). Выполните вручную в каталоге пака: npm install.`, "error");
			return;
		}
		child.unref(); // survives non-interactive exit; we only observe the result
		if (child.pid) {
			// remember the shell root so a later session can tell "still
			// installing" apart from "crashed" (the installer itself, being
			// a short-lived `pi -p`, is usually gone by then)
			try {
				const data = readLock();
				data.npmPid = child.pid;
				fs.writeFileSync(lockFile(), JSON.stringify(data));
			} catch {
				/* best effort — liveness degrades to missing-deps recheck */
			}
		}
		let settled = false;
		const done = (): boolean => {
			if (settled) return true;
			settled = true;
			return false;
		};
		child.on("error", (err) => {
			if (done()) return;
			releaseLock();
			say(notify, `agent-pack: не удалось запустить npm (${err.message}). Выполните вручную в каталоге пака: npm install.`, "error");
		});
		child.on("close", (code) => {
			if (done()) return;
			if (code === 0) {
				releaseLock();
				say(notify, "agent-pack: зависимости установлены. Перезапустите pi (или /reload), чтобы загрузить расширения.", "info");
				return;
			}
			if (allowFallback && args[0] === "ci") {
				// lockfile drift or partial state: one retry, lock stays held
				say(notify, `agent-pack: npm ci завершился с кодом ${code}, пробую npm install...`, "warning");
				runNpm(["install", "--no-audit", "--no-fund"], notify, false);
				return;
			}
			releaseLock();
			say(
				notify,
				`agent-pack: установка зависимостей не удалась (npm ${args[0]} exit ${code}). Логи npm: ~/.npm/_logs (Windows: %USERPROFILE%\\.npm\\_logs). Ручной вариант: npm install в каталоге пака.`,
				"error",
			);
		});
	}

	pi.registerCommand("deps-repair", {
		description: "Повторно установить бандл-зависимости пака (npm ci/install в фоне)",
		handler: async (_args, ctx) => {
			if (!acquireLock()) {
				ctx.ui.notify("Установка уже идёт — дождитесь её завершения или перезапустите pi.", "info");
				return;
			}
			ctx.ui.notify("Запускаю установку зависимостей для пака (в фоне).", "info");
			runNpm(["ci", "--no-audit", "--no-fund"], (m, l) => ctx.ui.notify(m, l), true);
		},
	});

	// --- nicobailon required child guards --------------------------------
	// Foreground children never load ambient extensions (tintinweb loaded them
	// in every child), so the safety guards are registered as REQUIRED child
	// extensions for every launch: agent-guard (canon shell/editPaths enforcement),
	// python-guard (python interpreter ban) and file-mutation-guard (in-place/
	// append mutations of repo files — rule «файлы правь тулами edit/write»). Background children (the
	// default) load ambient extensions in the detached runner anyway — the
	// required snapshot adds the foreground/runner-mismatch guarantee on top:
	// requireForAllRunners refuses a launch that cannot carry them (fail-closed,
	// same philosophy as fallbackSubagent: none in the tintinweb setup).
	let childGuardsDispose: (() => void) | undefined;

	async function ensureRequiredChildGuards(ctx: unknown): Promise<void> {
		try {
			const sessionManager = (ctx as { sessionManager?: { getSessionId?(): string | undefined; getHeader?(): { parentSession?: string | undefined } | undefined } }).sessionManager;
			if (!sessionManager || sessionManager.getHeader?.()?.parentSession) return; // parent sessions only
			const sessionId = sessionManager.getSessionId?.();
			if (!sessionId) return;
			const mod = (await import("pi-subagents/required-child-extensions")) as typeof import("pi-subagents/required-child-extensions");
			const guards = (["agent-guard", "python-guard", "file-mutation-guard"] as const)
				.map((id) => ({ id, path: path.join(packRoot!, "dist", "pi", "extensions", id, "index.ts") }))
				.filter((g) => fs.existsSync(g.path));
			if (guards.length < 3) return; // broken checkout — ambient loading still covers default background children
			const registration = mod.registerRequiredChildExtensions({ sessionId, extensions: guards, requireForAllRunners: true });
			childGuardsDispose = () => registration.dispose();
		} catch {
			/* best-effort — ambient loading still covers default background children */
		}
	}

	pi.on("session_start", async (_event, ctx) => {
		// Keep the global agents folder and AGENTS.md in sync with the pack
		// (see syncGlobalAgents / syncGlobalInstructions).
		try {
			const updated = [...syncGlobalAgents(), ...syncGlobalInstructions(), ...ensureMcpServers(), ...ensurePackAnchors()];
			// Stale -builtin:mcp marker from the retired adapter era would keep the
			// now-default built-in MCP disabled (see ensureBuiltinMcpEnabled):
			// remove-if-present, idempotent.
			if (ensureBuiltinMcpEnabled()) updated.push("agent/settings.json (убран -builtin:mcp)");
			if (updated.length > 0) {
				try {
					ctx.ui.notify(
						`agent-pack: синхронизировано с паком: ${updated.join(", ")} — обновление активно в новых сессиях.`,
						"info",
					);
				} catch {
					/* ui may be absent in print-mode */
				}
			}
			checkPiVersion(ctx.hasUI ? (m, l) => ctx.ui.notify(m, l) : null);
		} catch {
			/* sync is best-effort; never block session start */
		}

		// nicobailon pi-subagents defaults even on a local-path install where
		// postinstall never re-runs (deps-guard only fires `npm ci` when a
		// dependency is missing). Create-if-absent / per-key set-if-absent so a
		// user's own values are never clobbered.
		const subagentConfigWritten = ensureSubagentExtensionConfig();
		const subagentSettingsWritten = ensureSubagentsSettings();
		if (subagentConfigWritten || subagentSettingsWritten) {
			try {
				ctx.ui.notify("agent-pack: настройки pi-subagents применены (intercomBridge always, встроенные типы скрыты).", "info");
			} catch {
				/* ui may be absent in print-mode */
			}
		}

		// Sweep orphaned markers: both recorded processes dead means the
		// previous install finished (or crashed) without cleaning up — e.g.
		// the installer was a short-lived `pi -p`. Healthy checkouts get
		// their stray marker removed here too.
		try {
			if (fs.existsSync(lockFile()) && !lockHeldByLiveProcess()) releaseLock();
		} catch {
			/* unreadable marker — leave it, acquireLock handles takeover */
		}

		// Required child guards (see ensureRequiredChildGuards) — after sync so a
		// first-run install finishes before children can launch.
		await ensureRequiredChildGuards(ctx);

		// Tool deps for bundled skills: warn once per session with a concrete
		// install hint; the install itself is a human decision (setup scripts).
		const tools = missingTools();
		if (tools.length > 0) {
			const list = tools.map((t) => `${t.tool} (${t.hint})`).join("; ");
			try {
				ctx.ui.notify(
					`agent-pack: отсутствуют инструменты пака (скиллы и диагностика .NET): ${list}. Установит скрипт установки: scripts/setup.ps1 (Windows) или scripts/setup-linux.sh --with-deps.`,
					"warning",
				);
			} catch {
				/* ui may be absent in print-mode */
			}
		}

		if (missingDeps.length === 0) return; // healthy checkout: done
		if (process.env.PI_OFFLINE) return; // offline flag: no background network work

		const notify: Notify | null = ctx.hasUI ? (m, l) => ctx.ui.notify(m, l) : null;
		if (!acquireLock()) {
			say(notify, "agent-pack: установка зависимостей уже идёт в фоне — после её завершения перезапустите pi.", "warning");
			return;
		}
		say(
			notify,
			`agent-pack: не найдены бандл-зависимости (${missingDeps.length} пакетов) — запускаю npm ci в фоне. После завершения — перезапустите pi или /reload.`,
			"warning",
		);
		runNpm(["ci", "--no-audit", "--no-fund"], notify, true);
	});

	pi.on("session_shutdown", () => {
		// Release the required-child snapshot for this parent session (idempotent,
		// see docs/agents.md — one registration per session until dispose).
		try {
			childGuardsDispose?.();
		} catch {
			/* best-effort */
		}
		childGuardsDispose = undefined;
	});
}
