/**
 * agent-pack — тонкий лоадер Kilo-плагина (дока — KILO-PLUGIN.md).
 *
 * Плагин — только лоадер: весь контент (агенты, команды) остаётся в JSON-артефактах
 * генератора рядом (agents.json / commands.json), которые эмиссируются из канона
 * вместе с dist/kilo md-артефактами. Dependency-free: git-плагины не получают
 * npm install, поэтому никаких импортов кроме node:builtins.
 *
 * При загрузке каждой сессии (config-хук мутирует уже разрешённый конфиг на месте):
 *
 * 1. Якоря `~/.agent-pack/refs` и `~/.agent-pack/skills` — управляемый линк
 *    (junction на Windows, symlink на POSIX; базовая семантика pi deps-guard,
 *    расширенная автомиграцией): живой линк с верной целью не трогается;
 *    висячий (пак переехал) или указывающий на другой/старый клон —
 *    переприцеливается (repaired/repointed); реальный каталог/файл (legacy-
 *    установка копировальным каналом) — переименовывается в
 *    `<путь>.agentpack-backup-<UTC-ts>` и заменяется линком (adopted): содержимое,
 *    включая собственные скиллы пользователя, сохраняется в бэкапе, путь к нему —
 *    в warn-логе сессии. Миграция без действий человека.
 * 2. Канал скиллов: линк `<config-dir>/skills` -> `<pack>/skills`
 *    (config-dir = KILO_CONFIG_DIR или ~/.config/kilo), те же семантики: удаление
 *    скилла из пака видно сразу, без ручного синка. Нюанс kilo 7.8.8:
 *    скилл-сканер доверяет только путям из config-файлов и каталогу конфига —
 *    инжект config.skills.paths из плагина игнорируется, поэтому доставка
 *    именно линком в каталог конфига (скиллы оттуда дискаверятся автоматически).
 * 3. config.agent[name] / config.command[name] — инжект из JSON verbatim:
 *    permission-карты генератор уже эмитит в порядке Kilo (deny first, allow last),
 *    перемешивать нельзя. AgentConfig.prompt = body из агентов.md-канона.
 * 4. Подавление встроенных агентов kilo general/orchestrator — set-if-absent
 *    ({ hidden: true, disable: true }); их роли в паке закрывают coder/teamlead,
 *    а определение пользователя сильнее инжекта.
 * 5. config.mcp["microsoft-learn"] и config.mcp["abdt-mcp"] (корпоративная
 *    LLM-wiki по MCP, тула `abdt-mcp_wiki_*`) — set-if-absent (любое существующее
 *    значение пользователя, включая `enabled: false`, не затирается).
 * 6. config.instructions — глобальный wiki-мандат пака (~/.agent-pack/refs/
 *    wiki-mandate.md, MCP-first): append-if-absent, когда файл резолвится через
 *    якорь refs (обеспечен выше в этом же хуке; мёртвый указатель в конфиг не
 *    пишем; ~ расширяет сам kilo). Клон llm-wiki мандату не нужен — мандат
 *    приходит и на машины без клона (миграция wiki-mcp-migration).
 * 7. config.lsp["csharp"] (roslyn-language-server) — set-if-absent; сам язык
 *    сервер ставится отдельно (`dotnet tool install`), для тулзы lsp нужна env
 *    KILO_EXPERIMENTAL_LSP_TOOL=true (см. templates/settings/kilo.jsonc).
 * 8. config.permission.external_directory — map-merge недостающих записей:
 *    pak-якоря (`~/.agent-pack/**` и `<pack>/**` для канонизации junction-путей),
 *    каталог конфига (`$KILO_CONFIG_DIR` или `~/.config/kilo/**`) и клон wiki
 *    (`~/.local/share/llm-wiki/**`, только при установленном клоне —
 *    контрибьюторский контур записи; читателям клон не нужен); скалярная
 *    форма пользователя не трогается. В 7.8.8 дефолт external_directory — ask.
 * 9. permission.question / permission.lsp = "allow" — скаляры set-if-absent:
 *    в 7.8.8 базовый шаблон агентов содержит дефолт question=deny (его
 *    переопределяют только встроенные build/plan), lsp без правила падает в
 *    общий ask. bash сознательно НЕ инжектится: primary-агенты пака несут
 *    собственный bash-permission, глобальное разрешение — выбор пользователя.
 *
 * Фейл лоадера — warning в серверный лог (client.app.log), не краш сессии.
 * Источник плагина (file:// клон или git-кэш) пишется в лог.
 */

import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { fileURLToPath } from "node:url";

type JsonRecord = Record<string, unknown>;

const here = path.dirname(fileURLToPath(import.meta.url));
// loader.ts живёт в <packRoot>/dist/kilo/plugin/agent-pack/ — четыре уровня вверх до корня пака
// (и из локального клона, и из git-кэша kilo: структура клона идентична).
const packRoot = path.resolve(here, "..", "..", "..", "..");

const MCP_SERVER_NAME = "microsoft-learn";
const MCP_ENTRY: JsonRecord = { type: "remote", url: "https://learn.microsoft.com/api/mcp" };

// Корпоративная LLM-wiki по MCP (wiki_index/wiki_read/wiki_search/wiki_list/mcp_ping).
// URL вшит в 4 местах — держать синхронно: kilo/plugin/loader.ts, scripts/setup-mcp.js,
// pi/extensions/deps-guard/index.ts, .claude-plugin/plugin.json (гард — test-smoke.js).
// TLS: node-рантаймы kilo не читают хранилище Windows — на машине нужен user-level
// env NODE_USE_SYSTEM_CA=1 или NODE_EXTRA_CA_CERTS (KILO-PLUGIN.md «База знаний и TLS»).
const MCP_WIKI_SERVER_NAME = "abdt-mcp";
const MCP_WIKI_ENTRY: JsonRecord = { type: "remote", url: "https://llm-mcp-server-back.dev.akbars.ru/mcp" };

// Встроенные агенты kilo, подавляемые в пользу агентов пака (set-if-absent:
// явное определение пользователя сильнее). general закрывает coder,
// orchestrator — teamlead/planner.
const SUPPRESSED_BUILTIN_NAMES = ["general", "orchestrator"] as const;
const SUPPRESSED_BUILTIN: JsonRecord = { hidden: true, disable: true };

// Глобальный wiki-мандат пака (MCP-first, правки — в репо пака): инжектится в
// instructions через якорь ~/.agent-pack/refs (set-if-absent, обеспечен выше по
// хуку). fs-гейта клона wiki нет — мандат приходит и на машинах без клона;
// от инжекта мёртвого указателя всё ещё страхуемся (файл должен резолвиться
// через якорь на момент инжекта).
const WIKI_MANDATE_INSTRUCTION = "~/.agent-pack/refs/wiki-mandate.md";

// Клон глобальной wiki — контрибьюторский контур записи (двухконтурный доступ,
// план wiki-mcp-migration правка 17): external_directory даётся только при его
// наличии; чтение стандарта идёт по MCP и клона не требует.
const WIKI_CLONE_AGENTS_PATH = path.join(os.homedir(), ".local", "share", "llm-wiki", "AGENTS.md");

// LSP-сервер C# (dotnet global tool roslyn-language-server). Без установленного
// тула запись безвредна: kilo просто не поднимет сервер. Инструмент lsp требует
// env KILO_EXPERIMENTAL_LSP_TOOL=true (задаётся вне конфига).
const ROSLYN_LSP_COMMAND = ["roslyn-language-server", "--stdio", "--autoLoadProjects"];
const ROSLYN_LSP_EXTENSIONS = [".cs", ".csx"];

// Скалярные permission-ключи, нужные работе пака на чистом kilo (set-if-absent).
// В 7.8.8 базовый шаблон агентов содержит дефолт question=deny (его переопределяют
// только встроенные build/plan), lsp без правила попадает в общий "ask".
// bash сознательно не инжектится: primary-агенты пака несут собственный
// bash-permission, глобальное разрешение — осознанный выбор пользователя.
const PERMISSION_SCALARS: JsonRecord = { question: "allow", lsp: "allow" };

function isRecord(v: unknown): v is JsonRecord {
	return typeof v === "object" && v !== null && !Array.isArray(v);
}

function readJsonArray(name: string): JsonRecord[] {
	try {
		const parsed: unknown = JSON.parse(fs.readFileSync(path.join(here, name), "utf8"));
		return Array.isArray(parsed) ? (parsed as JsonRecord[]) : [];
	} catch {
		return []; // артефакт отсутствует/битый — сессия без инжекта, не краш
	}
}

/** Best-effort лог в серверные логи kilo; всегда молчит при любой ошибке. */
function log(input: unknown, level: "info" | "warn" | "error", message: string): void {
	try {
		const client = (input as { client?: { app?: { log(options: unknown): unknown } } }).client;
		const result = client?.app?.log({ body: { service: "agent-pack", level, message } });
		Promise.resolve(result).catch(() => {});
	} catch {
		/* логирование никогда не ломает сессию */
	}
}

/** Компактная UTC-метка времени для имени бэкапа (сортируемая, без пробелов). */
function stamp(): string {
	return new Date().toISOString().slice(0, 19).replace("T", "-").replace(/:/g, "");
}

/** Создаёт junction (win32) / dir-symlink (POSIX) по пути; "ok" или "failed". */
function createLink(link: string, target: string): string {
	try {
		fs.mkdirSync(path.dirname(link), { recursive: true });
		fs.symlinkSync(target, link, process.platform === "win32" ? "junction" : "dir");
		return "ok";
	} catch {
		return "failed";
	}
}

/** Два пути указывают на одно место (realpath; win32 — case-insensitive). */
function sameResolved(a: string, b: string): boolean {
	try {
		const ra = fs.realpathSync.native(a);
		const rb = fs.realpathSync.native(b);
		return process.platform === "win32" ? ra.toLowerCase() === rb.toLowerCase() : ra === rb;
	} catch {
		return false;
	}
}

/**
 * Управляемый линк фиксированного пути: базовая семантика set-if-absent +
 * автомиграция legacy-состояний, чтобы изменения пака (добавление/изменение/
 * удаление скиллов) доходили до машины без ручных действий:
 * - цели нет — ничего не трогаем (target-missing; повторится на следующем старте);
 * - живой линк с верной целью — live;
 * - линк висячий (пак переехал) — repaired; линк на другой/старый клон — repointed;
 * - реальный каталог/файл (legacy-установка копировала файлы вместо линка) —
 *   переименовываем в `<путь>.agentpack-backup-<ts>` и создаём линк: adopted,
 *   содержимое остаётся в бэкапе (backup в результате);
 * - занято (EBUSY) — не трогаем, status *-busy; данные никуда не пропадают.
 */
function ensureLink(link: string, target: string): { status: string; backup?: string } {
	try {
		fs.statSync(target);
	} catch {
		return { status: "target-missing" }; // не оставляем мёртвый линк без причины
	}
	let st: fs.Stats | null = null;
	try {
		st = fs.lstatSync(link);
	} catch {
		/* absent -> create */
	}
	if (st) {
		if (st.isSymbolicLink()) {
			if (sameResolved(link, target)) return { status: "live" };
			let resolves = true;
			try {
				fs.statSync(link);
			} catch {
				resolves = false;
			}
			try {
				fs.unlinkSync(link);
			} catch {
				return { status: "link-busy" };
			}
			if (createLink(link, target) !== "ok") return { status: "failed" };
			return { status: resolves ? "repointed" : "repaired" };
		}
		const backup = `${link}.agentpack-backup-${stamp()}`;
		try {
			fs.renameSync(link, backup);
		} catch {
			return { status: "foreign-busy" };
		}
		if (createLink(link, target) !== "ok") return { status: "adopted-create-failed", backup };
		return { status: "adopted", backup };
	}
	if (createLink(link, target) !== "ok") return { status: "failed" };
	return { status: "created" };
}

/** Map-merge недостающих записей в permission.external_directory; скаляр не трогаем. */
function ensureExternalDirectory(config: JsonRecord, want: Record<string, string>): number {
	config.permission = isRecord(config.permission) ? config.permission : {};
	const permission = config.permission as JsonRecord;
	const ed = permission.external_directory;
	if (ed === undefined) {
		permission.external_directory = { ...want };
		return Object.keys(want).length;
	}
	if (!isRecord(ed)) return 0; // скалярная форма пользователя — не трогаем
	let added = 0;
	for (const [k, v] of Object.entries(want)) {
		if ((ed as JsonRecord)[k] === undefined) {
			(ed as JsonRecord)[k] = v;
			added += 1;
		}
	}
	return added;
}

/** Set-if-absent скалярных permission-ключей; любое существующее значение не трогаем. */
function ensurePermissionScalars(config: JsonRecord, want: JsonRecord): number {
	config.permission = isRecord(config.permission) ? config.permission : {};
	const permission = config.permission as JsonRecord;
	let added = 0;
	for (const [k, v] of Object.entries(want)) {
		if (permission[k] === undefined) {
			permission[k] = v;
			added += 1;
		}
	}
	return added;
}

export default {
	id: "agent-pack",
	async server(input: unknown) {
		const agents = readJsonArray("agents.json");
		const commands = readJsonArray("commands.json");
		return {
			config: async (config: unknown): Promise<void> => {
				try {
					if (!isRecord(config)) return;

					// --- якоря и канал скиллов (fs-операции до инжекта конфига) ---
					const agentPackDir = path.join(os.homedir(), ".agent-pack");
					const refs = ensureLink(path.join(agentPackDir, "refs"), path.join(packRoot, "refs"));
					const skills = ensureLink(path.join(agentPackDir, "skills"), path.join(packRoot, "skills"));
					const configDir = process.env.KILO_CONFIG_DIR ?? path.join(os.homedir(), ".config", "kilo");
					const kiloSkills = ensureLink(path.join(configDir, "skills"), path.join(packRoot, "skills"));
					const backups = [refs, skills, kiloSkills].flatMap((r) => (r.backup ? [r.backup] : []));
					const quiet = new Set(["live", "created"]);
					const settled = [refs, skills, kiloSkills].every((r) => quiet.has(r.status));
					if (settled) {
						log(
							input,
							"info",
							`agent-pack: anchors refs=${refs.status} skills=${skills.status} kilo-skills=${kiloSkills.status} (pack: ${packRoot})`,
						);
					} else {
						// миграция/проблема: warn — путь к бэкапу legacy-директорий видно в логе
						log(
							input,
							"warn",
							`agent-pack: anchors refs=${refs.status} skills=${skills.status} kilo-skills=${kiloSkills.status} (pack: ${packRoot})` +
								(backups.length ? `; legacy copies saved to: ${backups.join(", ")}` : ""),
						);
					}

					// --- агенты: инжект verbatim из agents.json ---
					config.agent = isRecord(config.agent) ? config.agent : {};
					const agentMap = config.agent as JsonRecord;
					for (const a of agents) {
						if (typeof a["name"] !== "string") continue;
						const entry: JsonRecord = {
							description: a["description"],
							mode: a["mode"],
							permission: a["permission"],
							prompt: a["body"],
						};
						if (a["steps"] !== undefined && a["steps"] !== null) entry["steps"] = a["steps"];
						if (typeof a["model"] === "string" && a["model"] !== "") entry["model"] = a["model"];
						agentMap[a["name"] as string] = entry;
					}

					// --- подавление встроенных агентов kilo: set-if-absent ---
					let suppressed = 0;
					for (const name of SUPPRESSED_BUILTIN_NAMES) {
						if (agentMap[name] === undefined) {
							agentMap[name] = { ...SUPPRESSED_BUILTIN };
							suppressed += 1;
						}
					}

					// --- команды: инжект verbatim из commands.json ---
					config.command = isRecord(config.command) ? config.command : {};
					const commandMap = config.command as JsonRecord;
					for (const c of commands) {
						if (typeof c["name"] !== "string") continue;
						commandMap[c["name"] as string] = {
							template: c["template"],
							description: c["description"],
						};
					}

					// --- MCP: microsoft-learn + abdt-mcp (set-if-absent) ---
					config.mcp = isRecord(config.mcp) ? config.mcp : {};
					const mcpMap = config.mcp as JsonRecord;
					if (mcpMap[MCP_SERVER_NAME] === undefined) {
						mcpMap[MCP_SERVER_NAME] = { ...MCP_ENTRY };
					}
					if (mcpMap[MCP_WIKI_SERVER_NAME] === undefined) {
						mcpMap[MCP_WIKI_SERVER_NAME] = { ...MCP_WIKI_ENTRY };
					}

					// --- instructions: глобальный wiki-мандат пака (append-if-absent) ---
					// Якорь refs обеспечен выше в этом же хуке; указатель пишем только когда
					// mandate-файл через него резолвится (мёртвый указатель в конфиг не пишем).
					// Не-массивную форму пользователя не трогаем.
					const wikiMandateFile = path.join(agentPackDir, "refs", "wiki-mandate.md");
					let wiki: string = "missing";
					if (fs.existsSync(wikiMandateFile)) {
						if (config.instructions === undefined) {
							config.instructions = [WIKI_MANDATE_INSTRUCTION];
							wiki = "added";
						} else if (Array.isArray(config.instructions)) {
							const list = config.instructions as string[];
							if (list.includes(WIKI_MANDATE_INSTRUCTION)) {
								wiki = "present";
							} else {
								list.push(WIKI_MANDATE_INSTRUCTION);
								wiki = "added";
							}
						} else {
							wiki = "foreign-shape";
						}
					}

					// --- lsp: roslyn-language-server (set-if-absent) ---
					config.lsp = isRecord(config.lsp) ? config.lsp : {};
					const lspMap = config.lsp as JsonRecord;
					let csharpLsp = "present";
					if (lspMap["csharp"] === undefined) {
						lspMap["csharp"] = {
							command: [...ROSLYN_LSP_COMMAND],
							extensions: [...ROSLYN_LSP_EXTENSIONS],
						};
						csharpLsp = "added";
					}

					// --- permission: скалярные question/lsp (set-if-absent) ---
					const permScalars = ensurePermissionScalars(config, PERMISSION_SCALARS);

					// --- external_directory: недостающие записи (~ расширяет сам kilo) ---
					const wantExternal: Record<string, string> = {
						"~/.agent-pack/**": "allow",
						// канонизация junction-путей: реальный путь пака разрешает доступ и к
						// skills/, и к refs/ напрямую; для git-кэша packRoot = каталог кэша
						[path.join(packRoot, "**")]: "allow",
						// каталог конфига (kilo.jsonc, .env-канал скилл-скриптов, skills-линк)
						[process.env.KILO_CONFIG_DIR
							? path.join(process.env.KILO_CONFIG_DIR, "**")
							: "~/.config/kilo/**"]: "allow",
					};
					// wiki-клон нужен только контрибьюторам (правки страниц глобальной wiki,
					// локальные коммиты) — доступ при его наличии; чтение стандарта идёт
					// по MCP `abdt-mcp` и клона не требует
					if (fs.existsSync(WIKI_CLONE_AGENTS_PATH)) wantExternal["~/.local/share/llm-wiki/**"] = "allow";
					const extAdded = ensureExternalDirectory(config, wantExternal);

					log(
						input,
						"info",
						`agent-pack: injected ${agents.length} agents, ${commands.length} commands; ` +
							`suppressed ${suppressed}/${SUPPRESSED_BUILTIN_NAMES.length} built-ins; ` +
							`wiki-mandate=${wiki}; lsp.csharp=${csharpLsp}; ` +
							`permission q/lsp+${permScalars}; ext-dir+${extAdded}`,
					);
				} catch (e) {
					// фейл лоадера — warning, не краш сессии
					log(input, "warn", `agent-pack: loader failed: ${(e as Error)?.message ?? String(e)}`);
				}
			},
		};
	},
};
