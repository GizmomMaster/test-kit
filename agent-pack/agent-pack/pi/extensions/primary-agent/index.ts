/**
 * Primary agent: pi starts directly in the selected agent's persona and
 * switches agents like Kilo Code modes / OpenCode --agent.
 *
 * Agents are .md files (frontmatter name/description[/role][/model][/tools]
 * [/defaultAgent]) in ~/.pi/agent/agents. Startup precedence: --agent CLI flag
 * (one-shot) -> per-project pin (~/.pi/agent/primary-agent.json, see state.ts)
 * -> first agent with defaultAgent. Pin value: absent = auto mode, "none" =
 * off, name = pinned. Per-project scoping: switching an agent in one session
 * never leaks into sessions of other projects (incident 2026-09-21).
 *
 * Applying an agent means: persona injected as a named system prompt section
 * ("primary-agent") each turn, model and active tools switched. pi 0.86+ diffs
 * prompt sections against what the model already has: on models with
 * mid-conversation system messages it sends a one-section patch instead of
 * replaying the whole prompt, and the section is recorded in the session
 * transcript so it survives resume/fork/tree navigation and compaction.
 * The subagent tool is always kept so orchestrator agents can delegate.
 * Sessions with history keep their current model/tools until the next
 * explicit switch.
 *
 * The footer keeps a permanent hint: which agent is active and how to switch
 * it (PICKER_SHORTCUT) — the hotkey stays discoverable without docs.
 */

import * as fs from "node:fs";
import * as path from "node:path";
import { fileURLToPath } from "node:url";
import { getAgentDir, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { discoverAgents, formatAgentList, isSelectableAsPrimary, type AgentConfig } from "./agents.ts";
import { PICKER_FALLBACK, resolvePickerShortcut, type UserBindings } from "./shortcut.ts";
import {
	readLegacyPin,
	readPinForCwd,
	SENTINEL_OFF,
	writeActiveForCwd,
	writePinForCwd,
} from "./state.ts";

const STATUS_KEY = "primary-agent";

/** Session cwd — the pin key. Mirrors agent-guard's sessionCwd exactly
 *  (sessionManager first): both extensions must resolve the same project
 *  directory or the guard enforces the wrong persona's restrictions. */
function cwdOf(ctx: { cwd?: string; sessionManager?: { getCwd?: () => string } }): string {
	try {
		return ctx.sessionManager?.getCwd?.() ?? ctx.cwd ?? process.cwd();
	} catch {
		return ctx.cwd ?? process.cwd();
	}
}

/** Read the user's keybindings.json (same file pi loads at startup);
 *  missing/broken file means "no overrides". */
function readUserKeybindings(): UserBindings | undefined {
	try {
		const raw = JSON.parse(fs.readFileSync(path.join(getAgentDir(), "keybindings.json"), "utf8")) as unknown;
		return typeof raw === "object" && raw !== null ? (raw as UserBindings) : undefined;
	} catch {
		return undefined;
	}
}

/** One source for the registered binding AND the footer hint — they never
 *  drift. Preferred: shift+tab (legacy Windows terminals mangle
 *  ctrl+shift+letter, ESC[Z survives everywhere). But since pi 0.8x the
 *  built-in app.thinking.cycle ("Cycle thinking level") owns shift+tab by
 *  default and is on pi's reserved-for-conflicts list — while it does, an
 *  extension shortcut on that key is skipped with a startup warning. If the
 *  user moved the built-in away in keybindings.json and nothing else holds
 *  shift+tab, the key comes back; otherwise the picker sits on the alt+n
 *  fallback (see shortcut.ts).
 *  Resolved once per process, at extension load. */
const PICKER_SHORTCUT = resolvePickerShortcut(readUserKeybindings());

/** Minimal structural contract of the extension context used here. */
interface UICtx {
	hasUI: boolean;
	model?: { provider?: string } | null;
	modelRegistry?: {
		find(provider: string, modelId: string): any;
		getAvailable?(): Array<{ provider?: string; id: string }>;
	} | null;
	ui: {
		select(title: string, options: string[]): Promise<string | undefined>;
		notify(message: string, type?: "info" | "warning" | "error"): void;
		setStatus(key: string, text: string | undefined): void;
	};
}

export default function (pi: ExtensionAPI) {
	// ------------------------------------------------------------------ state
	let agentsCache: AgentConfig[] = [];
	let activeName: string | null = null;
	// Applied definition identity `${name}@${mtimeMs}:${size}`; null = not applied yet.
	let appliedIdentity: string | null = null;
	const warned = new Set<string>();

	// Pin state lives in ./state.ts (per-project JSON map, shared with agent-guard).

	// Case-insensitive: canon enforces kebab-case, but hand-written user agents
	// may use mixed-case names (findAgent serves --agent flag and state file too).
	function findAgent(name: string): AgentConfig | undefined {
		const needle = name.trim().toLowerCase();
		return agentsCache.find((a) => a.name.toLowerCase() === needle);
	}

	function resolveActive(flagValue?: string, cwd: string = process.cwd()): AgentConfig | null {
		if (flagValue && flagValue.trim()) return findAgent(flagValue.trim()) ?? null;
		const pin = readPinForCwd(getAgentDir(), cwd);
		if (pin !== null && pin !== SENTINEL_OFF) return findAgent(pin) ?? null;
		if (pin === SENTINEL_OFF) return null;
		// Auto mode: first agent with defaultAgent: true
		return agentsCache.find((a) => a.defaultAgent) ?? null;
	}

	function warnOnce(ctx: UICtx, key: string, msg: string) {
		if (warned.has(key)) return;
		warned.add(key);
		if (ctx.hasUI) ctx.ui.notify(msg, "warning");
		else console.warn(`[primary-agent] ${msg}`);
	}

	function identityOf(agent: AgentConfig): string {
		try {
			const st = fs.statSync(agent.filePath);
			return `${agent.name}@${st.mtimeMs}:${st.size}`;
		} catch {
			return `${agent.name}@unknown`;
		}
	}

	/** Idempotent by definition identity: cheap re-calls, agent file edits
	 *  between turns are picked up automatically. */
	async function applyRuntime(agent: AgentConfig, ctx: UICtx): Promise<void> {
		const id = identityOf(agent);
		if (appliedIdentity === id) return;

		// Agent model (frontmatter `model: aibars/qwen400b` or bare `model: qwen400b`).
		if (agent.model) {
			const idx = agent.model.indexOf("/");
			const modelId = idx > 0 ? agent.model.slice(idx + 1) : agent.model;
			let model: any;
			let ambiguous = false;
			if (idx > 0) {
				// Explicit provider/model — resolve only there.
				model = ctx.modelRegistry?.find(agent.model.slice(0, idx), modelId);
			} else {
				// Bare id: prefer the current provider, then a unique match across
				// all providers (ambiguous match -> warn, never guess).
				const candidates = (ctx.modelRegistry?.getAvailable?.() ?? []).filter(
					(m) => m.id === modelId,
				);
				model =
					candidates.find((m) => m.provider === ctx.model?.provider) ??
					(candidates.length === 1 ? candidates[0] : undefined);
				ambiguous = !model && candidates.length > 1;
				if (ambiguous) {
					warnOnce(
						ctx,
						`model:${agent.model}`,
						`Агент «${agent.name}»: модель "${agent.model}" есть у нескольких провайдеров (${candidates.map((m) => m.provider).join(", ")}) — уточните "провайдер/модель". Оставлен текущий.`,
					);
				}
			}
			if (!model && !ambiguous) {
				warnOnce(
					ctx,
					`model:${agent.model}`,
					`Агент «${agent.name}»: модель "${agent.model}" не найдена в реестре — оставлен текущий.`,
				);
			} else if (model && !(await pi.setModel(model))) {
				warnOnce(
					ctx,
					`model-auth:${agent.model}`,
					`Агент «${agent.name}»: нет доступного API-ключа для модели "${agent.model}" — оставлен текущий.`,
				);
			}
		}

		// Tools: declared tools: intersected with actually registered names.
		// `subagent` is always kept — orchestrators cannot delegate without it.
		if (agent.tools && agent.tools.length > 0) {
			const known = new Set(pi.getAllTools().map((t) => t.name));
			// ext:<ext>/<tool> selectors (pi-subagents syntax, see the generator's
			// $PiToolMap) resolve to the registered tool name or are dropped; without
			// this, LSP tools fell out of the main session under an active persona.
			const resolveToolRef = (t: string): string | null => {
				if (!t.startsWith("ext:")) return t;
				const body = t.slice(4);
				const slash = body.indexOf("/");
				const tool = slash === -1 ? "" : body.slice(slash + 1).trim();
				return tool && known.has(tool) ? tool : null;
			};
			// Orchestrator tools stay enabled no matter which agent is active:
			// subagent (our runner) and the pi-subagents delegation tools.
			const orchestratorTools = [
				"subagent",
				"Agent",
				"get_subagent_result",
				"steer_subagent",
				"SubagentWorkflow",
			];
			// ask_user_question only in interactive main sessions; in headless the
			// reconcile logic removes it and we must not re-add it.
			if (ctx.hasUI) orchestratorTools.push("ask_user_question");
			// `ask_user` is a bridge tool for child sessions only; main sessions use
			// ask_user_question — exclude it so the model never sees two question channels.
			const target = Array.from(
				new Set([
					...agent.tools
						.map(resolveToolRef)
						.filter((t): t is string => t !== null && t !== "ask_user"),
					...orchestratorTools.filter((t) => known.has(t)),
				]),
			);
			if (target.length > 0) {
				const current = [...pi.getActiveTools()].sort().join(",");
				const want = [...target].sort().join(",");
				if (current !== want) pi.setActiveTools(target);
			} else {
				warnOnce(
					ctx,
					`tools:${agent.name}`,
					`Агент «${agent.name}»: ни один инструмент из tools: не найден — набор не изменён.`,
				);
			}
		}

		appliedIdentity = id;
	}

	/** Section content: pi wraps it in <primary-agent>...</primary-agent> tags,
	 *  so no leading blank lines / markdown heading needed here. */
	function buildPersonaBlock(agent: AgentConfig): string {
		return (
			`Активный primary-агент: ${agent.name} (${agent.description}).\n` +
			`Вы сейчас работаете как primary-агент «${agent.name}».\n` +
			`Инструкция агента ниже имеет приоритет над общим поведением выше, где они противоречат роли агента;\n` +
			`правила harness (инструменты, безопасность) остаются в силе.\n\n` +
			agent.systemPrompt.trim()
		);
	}

	// ------------------------------------------------------------------ events
	// In pi-subagents child sessions the persona and model/tool overrides are
	// NOT applied: the runner owns the child's tool set — applying persona
	// tools would wipe the child's delegation tools.
	function isSubagentChildSession(ctx: {
		sessionManager?: { getHeader?: () => { parentSession?: string } | null | undefined };
	}): boolean {
		try {
			return !!ctx.sessionManager?.getHeader?.()?.parentSession;
		} catch {
			return false;
		}
	}

	// pi-subagents (0.76) does NOT write parentSession into the child session
	// header, so the header-based check above never fires for its children.
	// Reliable marker: the runner names child sessions `subagent-<agent>-<runId>`
	// (session_info, same string it uses as intercom target).
	function isSubagentSessionByName(ctx: {
		sessionManager?: { getSessionName?: () => string | undefined };
	}): boolean {
		try {
			return (ctx.sessionManager?.getSessionName?.() ?? "").startsWith("subagent-");
		} catch {
			return false;
		}
	}

	/** Both guards: swarm children (PI_SWARM_DIR) and pi-subagent children must
	 *  never receive the primary persona or its tool overrides. Child sessions
	 *  are hosted in this very process — module state (activeName) resolved for
	 *  the parent leaks into them unless every guard checks this. */
	function isManagedChildSession(ctx: {
		sessionManager?: {
			getHeader?: () => { parentSession?: string } | null | undefined;
			getSessionName?: () => string | undefined;
		};
	}): boolean {
		return !!process.env.PI_SWARM_DIR || isSubagentChildSession(ctx) || isSubagentSessionByName(ctx);
	}

	// ---------------------------------------------------------------- pack sync
	/** Deliver pack agents: <packRoot>/dist/pi/agents/*.md -> ~/.pi/agent/agents/.
	 *  The canon is the source of truth: differing copies are overwritten (same
	 *  model as junctions for Claude/Kilo); user agents not in the pack are left
	 *  alone. Non-fatal on errors. Without this, canon updates never reach pi:
	 *  pi-subagents reads only the global directory. */
	function syncPackAgents(): string[] {
		const changed: string[] = [];
		try {
			const here = path.dirname(fileURLToPath(import.meta.url));
			const srcDir = path.resolve(here, "..", "..", "..", "..", "dist", "pi", "agents");
			if (!fs.existsSync(srcDir)) return changed; // not a pack installation
			const dstDir = path.join(getAgentDir(), "agents");
			fs.mkdirSync(dstDir, { recursive: true });
			for (const entry of fs.readdirSync(srcDir).sort()) {
				if (!entry.endsWith(".md")) continue;
				const src = path.join(srcDir, entry);
				const dst = path.join(dstDir, entry);
				if (fs.existsSync(dst) && fs.readFileSync(dst, "utf-8") === fs.readFileSync(src, "utf-8")) continue;
				fs.copyFileSync(src, dst);
				changed.push(entry);
			}
		} catch {
			// no access / no pack root — not fatal, keep current files
		}
		return changed;
	}

	pi.on("session_start", async (_event, ctx) => {
		// Deliver pack agents before discoverAgents so the picker/auto-select sees
		// fresh files in this session. Idempotent: only differing files are copied.
		const delivered = syncPackAgents();
		if (delivered.length > 0 && ctx.hasUI) {
			ctx.ui.notify(`agent-pack: обновлены файлы агентов (${delivered.length}): ${delivered.join(", ")}`, "info");
		}
		if (PICKER_SHORTCUT === PICKER_FALLBACK && ctx.hasUI) {
			ctx.ui.notify(
				`agent-pack: Shift+Tab занят встроенной командой pi «цикл уровня think» — пикер агента работает на Alt+N (см. футер). Чтобы вернуть Shift+Tab: в ~/.pi/agent/keybindings.json задайте "app.thinking.cycle" на другую клавишу (например, alt+t) и перезапустите pi.`,
				"info",
			);
		}

		// Swarm children (subagent processes, PI_SWARM_DIR set by the runner) and
		// pi-subagent children get neither the persona nor tool/model overrides:
		// the runner owns their tool set and model — a persona would wipe the
		// child tools and break ask_user.
		if (isManagedChildSession(ctx)) return;

		// Only primary/both agents: pure subagents are not selectable in /agent.
		agentsCache = discoverAgents(ctx.cwd, "user").agents.filter(isSelectableAsPrimary);

		const flagVal = pi.getFlag("agent");
		const flagStr = typeof flagVal === "string" && flagVal.trim() ? flagVal.trim() : undefined;
		if (flagStr && !findAgent(flagStr)) {
			warnOnce(
				ctx,
				`flag:${flagStr}`,
				`--agent ${flagStr}: агент не найден. Доступны: ${formatAgentList(agentsCache, 30).text}`,
			);
		}
		const pin = readPinForCwd(getAgentDir(), cwdOf(ctx));
		if (pin && pin !== SENTINEL_OFF && !findAgent(pin)) {
			warnOnce(
				ctx,
				`file:${pin}`,
				`Пин для этого проекта (primary-agent.json) указывает неизвестного агента «${pin}» — сброшено на авто-режим.`,
			);
		}

		// Legacy global pin: no longer applied (per-project scoping since
		// 2026-09-21) — surface it once so the user can delete the file.
		const legacy = readLegacyPin(getAgentDir());
		if (legacy && legacy !== SENTINEL_OFF && ctx.hasUI) {
			ctx.ui.notify(
				`agent-pack: глобальный пин «${legacy}» (primary-agent.txt) больше не применяется — пин теперь хранится по проектам (primary-agent.json). Файл можно удалить.`,
				"info",
			);
		}

		activeName = resolveActive(flagStr, cwdOf(ctx))?.name ?? null;

		// Transparency: a pin taken from the state file is otherwise invisible —
		// the user may not expect this session to run a persona pinned in a
		// parallel session of the same project (incident 2026-09-21).
		if (!flagStr && activeName && pin && pin !== SENTINEL_OFF && ctx.hasUI) {
			ctx.ui.notify(
				`agent-pack: активен пин «${activeName}» для этого проекта (~/.pi/agent/primary-agent.json). /agent auto — сброс.`,
				"info",
			);
		}

		// Session with history: do not force model/tools on the first turn — keep
		// the choice made before the restart or manually.
		const hasHistory = ctx.sessionManager.getBranch().some((e: { type: string }) => e.type === "message");
		if (hasHistory) {
			appliedIdentity = activeName ? identityOf(findAgent(activeName)!) : null;
		} else {
			appliedIdentity = null; // fresh session — apply on the first message
		}

		ctx.ui.setStatus(STATUS_KEY, footerStatusText(activeName));
		// Publish the resolved persona for the Atelier AGENT panel (per-project
		// map — no cross-session leak, unlike the pre-2026-09-21 global .txt).
		writeActiveForCwd(getAgentDir(), cwdOf(ctx), activeName);
	});

	// Persona goes into a named section instead of replacing the whole prompt:
	// pi diffs sections per turn and patches only the changed one (cached prefix
	// survives agent switches and persona file edits), and the section is
	// transcript-backed (replayed on resume/fork/tree). Setting it every turn
	// and deleting when no agent is active keeps the desired state explicit —
	// the section diff emits a removal patch after /agent off mid-session.
	const SECTION_NAME = "primary-agent";
	pi.on("before_agent_start", async (event, ctx) => {
		// Guard the persona/tool application too: pi-subagents hosts child sessions
		// in this very process, so activeName resolved for the parent leaks into
		// every child turn here. Incident 2026-10-06 (aibars LP-5502): all four
		// children (coder/tester/reviewer/tech-writer) received the full teamlead
		// persona «Вы сейчас работаете как primary-агент "teamlead"» because only
		// session_start had the child guard.
		if (isManagedChildSession(ctx)) {
			if (event.systemPromptOptions?.sections && SECTION_NAME in event.systemPromptOptions.sections) {
				delete event.systemPromptOptions.sections[SECTION_NAME];
			}
			return;
		}
		const agent = activeName ? findAgent(activeName) : undefined;
		if (agent && agent.systemPrompt.trim()) {
			await applyRuntime(agent, ctx);
			// Structured path (pi >= 0.86). Runtime guard keeps older pi working.
			if (event.systemPromptOptions?.sections) {
				event.systemPromptOptions.sections[SECTION_NAME] = buildPersonaBlock(agent);
				return;
			}
			return { systemPrompt: event.systemPrompt + "\n\n" + buildPersonaBlock(agent) };
		}
		// No active persona: drop the section so pi diffs a removal patch.
		if (event.systemPromptOptions?.sections && SECTION_NAME in event.systemPromptOptions.sections) {
			delete event.systemPromptOptions.sections[SECTION_NAME];
		}
	});

	// ---------------------------------------------------------------- commands
	/** Permanent footer status (always visible): active agent + picker hotkey. */
	function footerStatusText(name: string | null): string {
		return name
			? `agent: ${name} · ${PICKER_SHORTCUT}`
			: `${PICKER_SHORTCUT} — выбрать агента (/agent)`;
	}

	async function afterSwitch(agent: AgentConfig | null, ctx: UICtx, note: string): Promise<void> {
		if (agent) await applyRuntime(agent, ctx);
		ctx.ui.setStatus(STATUS_KEY, footerStatusText(agent?.name ?? null));
		ctx.ui.notify(note, "info");
	}

	async function selectMode(mode: "auto" | "off", ctx: UICtx): Promise<void> {
		writePinForCwd(getAgentDir(), cwdOf(ctx), mode === "off" ? SENTINEL_OFF : null);
		activeName = resolveActive(undefined, cwdOf(ctx))?.name ?? null;
		writeActiveForCwd(getAgentDir(), cwdOf(ctx), activeName);
		const agent = activeName ? findAgent(activeName)! : null;
		await afterSwitch(
			agent,
			ctx,
			agent
				? `Авто-режим: активен агент «${agent.name}». Переключится со следующего сообщения.`
				: mode === "off"
					? "Primary-агент выключен — обычный pi."
					: "Авто-режим: агентов с меткой defaultAgent нет — обычный pi.",
		);
	}

	async function selectByName(rawName: string, ctx: UICtx): Promise<void> {
		const name = rawName.toLowerCase();
		const exact = agentsCache.find((a) => a.name.toLowerCase() === name);
		const prefix = agentsCache.filter((a) => a.name.toLowerCase().startsWith(name));
		const match = exact ?? (prefix.length === 1 ? prefix[0] : undefined);
		if (!match) {
			ctx.ui.notify(
				`Неизвестный агент «${rawName}». Доступны: ${formatAgentList(agentsCache, 30).text}`,
				"error",
			);
			return;
		}
		writePinForCwd(getAgentDir(), cwdOf(ctx), match.name);
		activeName = match.name;
		writeActiveForCwd(getAgentDir(), cwdOf(ctx), activeName);
		await afterSwitch(
			match,
			ctx,
			`Переключение на «${match.name}»${match.model ? ` (${match.model})` : ""} — применится со следующего сообщения.`,
		);
	}

	// Re-entry guard: the picker itself still receives keystrokes, and hitting
	// the shortcut again would cancel + reopen an identical list.
	let pickerOpen = false;

	async function openPicker(ctx: UICtx): Promise<void> {
		if (pickerOpen) return;
		pickerOpen = true;
		try {
			await runPicker(ctx);
		} finally {
			pickerOpen = false;
		}
	}

	async function runPicker(ctx: UICtx): Promise<void> {
		const OPT_AUTO = "(авто — по метке defaultAgent)";
		const OPT_OFF = "(выключить)";
		const displayFor = (a: AgentConfig) =>
			`${a.name === activeName ? "▸ " : "  "}${a.defaultAgent ? "★ " : ""}${a.name}${a.description ? " — " + a.description : ""}`;
		const actions = new Map<string, () => Promise<void>>([
			[OPT_AUTO, () => selectMode("auto", ctx)],
			[OPT_OFF, () => selectMode("off", ctx)],
		]);
		const options: string[] = [OPT_AUTO, OPT_OFF];
		for (const a of agentsCache) {
			options.push(displayFor(a));
			actions.set(displayFor(a), () => selectByName(a.name, ctx));
		}
		const chosen = await ctx.ui.select("Primary-агент (Esc/Ctrl+C — отмена)", options);
		if (chosen) await actions.get(chosen)?.();
	}

	pi.registerFlag("agent", {
		description: "Стартовать с primary-агентом: pi --agent <name>. Разовый режим, не пишет пин primary-agent.json.",
		type: "string",
	});

	pi.registerCommand("agent", {
		description:
			"Primary-агент: /agent — пикер; /agent <имя> — переключить (закрепить); /agent auto — режим по метке defaultAgent; /agent off — выключить",
		getArgumentCompletions: (prefix: string) => {
			const p = prefix.toLowerCase();
			const items = agentsCache
				.filter((a) => a.name.toLowerCase().startsWith(p))
				.map((a) => ({
					value: a.name,
					label: `${a.name}${a.defaultAgent ? " ★" : ""}${a.name === activeName ? " (активен)" : ""} — ${a.description}`,
				}));
			if (p === "") {
				items.push({ value: "auto", label: "авто (метка defaultAgent)" });
				items.push({ value: "off", label: "выключить primary-агента" });
			}
			return items.length > 0 ? items : null;
		},
		handler: async (args: string, ctx) => {
			const arg = (args ?? "").trim().toLowerCase();
			if (!arg) {
				if (!ctx.hasUI) {
					ctx.ui.notify(
						`Активен: ${activeName ?? "выключен"}. Доступны: ${formatAgentList(agentsCache, 30).text}`,
						"info",
					);
					return;
				}
				await openPicker(ctx);
				return;
			}
			if (arg === "off" || arg === "none") await selectMode("off", ctx);
			else if (arg === "auto" || arg === "default") await selectMode("auto", ctx);
			else await selectByName(arg, ctx);
		},
	});

	pi.registerShortcut(PICKER_SHORTCUT, {
		description: "Выбрать primary-агента (то же, что /agent)",
		handler: async (ctx) => {
			if (!ctx.hasUI) {
				ctx.ui.notify(
					`Активен: ${activeName ?? "выключен"}. Доступны: ${formatAgentList(agentsCache, 30).text}`,
					"info",
				);
				return;
			}
			await openPicker(ctx);
		},
	});
}
