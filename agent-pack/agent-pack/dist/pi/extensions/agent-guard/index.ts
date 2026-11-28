/**
 * Agent guard: runtime enforcement of the canon frontmatter restrictions that
 * Kilo applies through its permission maps but pi historically carried only in
 * the system prompt (prompt-only == no boundary).
 *
 * Canon keys enforced here (read from the same .md files the agents run from):
 *
 *   shell:     bash-command allowlist globs, e.g. ["git status*", "dotnet *"].
 *              Compound commands (&& || ; | newlines, lone &) are split
 *              quote-aware (operators inside quotes are literal text; &>/>&
 *              redirects stay) — every segment must match; command
 *              substitution ($() / ``) is blocked outright. Single glob "*" means allow-all.
 *   editPaths: edit/write path allowlist globs, e.g. ["docs/**", "*.md"].
 *              Paths are matched against the session cwd (relative and
 *              absolute forms). Absent = unrestricted.
 *   subagents: delegation allowlist for main-session personas (the Kilo
 *              task: deny/allow map). Nested child delegation is NOT gated
 *              here — pi-subagents enforces allowed_subagents natively.
 *
 * Active-agent resolution:
 *   - subagent child session (session header parentSession set, or PI_SWARM_DIR):
 *     the agent is the base of the session name "<agent>#<id>" set by pi-subagents.
 *   - main session: the primary-agent extension's active persona — `--agent`
 *     flag, then the per-project pin (~/.pi/agent/primary-agent.json, shared
 *     module ../primary-agent/state.ts; "none" = off), then the
 *     defaultAgent auto-select.
 * Unknown agent, persona off, or an agent without any restriction keys ->
 * no enforcement (fail-open, same as Kilo when no permission map is declared).
 *
 * The guard never exposes tools and never blocks on its own errors: a thrown
 * handler would break the session, so every check is wrapped and fails open.
 */

import * as fs from "node:fs";
import * as path from "node:path";
import { getAgentDir, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { discoverAgents, type AgentConfig } from "../primary-agent/agents.ts";
import { readPinForCwd, SENTINEL_OFF } from "../primary-agent/state.ts";
import { findCommandViolation, matchPathGlobs } from "./match.ts";

/** Minimal structural contract of the extension context used here. */
interface GuardCtx {
	cwd: string;
	sessionManager?: {
		getCwd?: () => string;
		getSessionName?: () => string | undefined;
		getHeader?: () => { parentSession?: string } | null | undefined;
	};
}

interface ToolCallEvent {
	toolName: string;
	toolCallId?: string;
	input?: Record<string, unknown>;
}

/** True when the file set behind the agents directories changed. */
function agentsStamp(): string {
	const dirs = [path.join(getAgentDir(), "agents"), path.join(process.cwd(), ".pi", "agents")];
	return dirs
		.map((d) => {
			try {
				const st = fs.statSync(d);
				return `${d}:${st.mtimeMs}`;
			} catch {
				return `${d}:-`;
			}
		})
		.join("|");
}

/** Bash allow-all: exactly one glob "*" (the generator validates this shape). */
function isAllowAll(globs: string[]): boolean {
	return globs.length === 1 && globs[0] === "*";
}

function hasRestrictions(a: AgentConfig): boolean {
	return (
		(!!a.shell && a.shell.length > 0 && !isAllowAll(a.shell)) ||
		(!!a.editPaths && a.editPaths.length > 0) ||
		(!!a.subagents && a.subagents.length > 0) ||
		a.role === "both" // Kilo parity: both-role personas may not delegate at all
	);
}

function quoteList(items: string[], max = 6): string {
	const shown = items.slice(0, max).map((g) => `\`${g}\``).join(", ");
	return items.length > max ? `${shown} …` : shown;
}

export default function (pi: ExtensionAPI) {
	let cache: { stamp: string; agents: AgentConfig[] } | null = null;

	function discover(cwd: string): AgentConfig[] {
		const stamp = agentsStamp();
		if (!cache || cache.stamp !== stamp) {
			cache = { stamp, agents: discoverAgents(cwd, "both").agents };
		}
		return cache.agents;
	}

	/** Subagent child sessions: "<agent>" or "<agent>#<id8>" session name. */
	function sessionAgentBase(ctx: GuardCtx): string | null {
		try {
			const name = ctx.sessionManager?.getSessionName?.();
			if (!name) return null;
			return name.replace(/#[0-9a-fA-F]{1,12}$/, "").trim() || null;
		} catch {
			return null;
		}
	}

	/** pi scopes getFlag to the registering extension (loader.js: getFlag
	 *  returns undefined unless THIS extension registered the flag), so
	 *  agent-guard never sees primary-agent's --agent via getFlag — parse
	 *  argv directly instead. */
	function cliAgentFlag(): string | null {
		const argv = process.argv;
		for (let i = 0; i < argv.length; i++) {
			const a = argv[i];
			if (a === "--agent") return argv[i + 1]?.trim() || null;
			if (a.startsWith("--agent=")) return a.slice("--agent=".length).trim() || null;
		}
		return null;
	}

	/** Main session: the primary-agent persona (flag > per-project pin > defaultAgent).
	 *  The pin key must match primary-agent's cwdOf: session cwd first. */
	function primaryAgentName(ctx: GuardCtx): string | null {
		const cli = cliAgentFlag();
		if (cli) return cli;
		try {
			const flag = pi.getFlag("agent");
			if (typeof flag === "string" && flag.trim()) return flag.trim();
		} catch {
			/* flag not registered (primary-agent excluded) — fall through */
		}
		const pin = readPinForCwd(getAgentDir(), sessionCwd(ctx));
		if (pin === SENTINEL_OFF) return null;
		if (pin) return pin;
		return discover(ctx.cwd).find((a) => a.defaultAgent)?.name ?? null;
	}

	/** The agent whose restrictions apply to tool calls in this session, if any. */
	function resolveAgent(ctx: GuardCtx): AgentConfig | null {
		try {
			const agents = discover(ctx.cwd);
			let name: string | null;
			if (process.env.PI_SWARM_DIR || ctx.sessionManager?.getHeader?.()?.parentSession) {
				name = sessionAgentBase(ctx);
			} else {
				name = primaryAgentName(ctx);
			}
			if (!name) return null;
			const agent = agents.find((a) => a.name.toLowerCase() === name.toLowerCase());
			return agent && hasRestrictions(agent) ? agent : null;
		} catch {
			return null; // fail open: a broken discovery must not wedge the session
		}
	}

	function sessionCwd(ctx: GuardCtx): string {
		try {
			return ctx.sessionManager?.getCwd?.() ?? ctx.cwd ?? process.cwd();
		} catch {
			return process.cwd();
		}
	}

	/** edit/write path check: paths outside the session cwd are always denied
	 *  when editPaths is declared (Kilo semantics: permission.edit is
	 *  workspace-relative); inside cwd — matched against the glob set. */
	function pathAllowed(raw: string, ctx: GuardCtx, globs: string[]): boolean {
		const cwd = sessionCwd(ctx);
		let abs: string;
		try {
			abs = path.resolve(cwd, raw).replace(/\\/g, "/");
		} catch {
			return false;
		}
		const cwdAbs = path.resolve(cwd).replace(/\\/g, "/");
		const ci = process.platform === "win32";
		const a = ci ? abs.toLowerCase() : abs;
		const c = ci ? cwdAbs.toLowerCase() : cwdAbs;
		if (a !== c && !a.startsWith(`${c}/`)) return false; // вне рабочей директории
		const rel = path.relative(cwdAbs, abs).split(/[\\/]/).join("/");
		return matchPathGlobs([rel, abs], globs);
	}

	pi.on("tool_call", (event: ToolCallEvent, ctx: GuardCtx) => {
		try {
			const agent = resolveAgent(ctx);
			if (!agent) return;
			const label = `agent-guard (агент «${agent.name}»)`;

			if ((event.toolName === "edit" || event.toolName === "write") && agent.editPaths?.length) {
				const raw = typeof event.input?.path === "string" ? event.input.path : "";
				if (raw && !pathAllowed(raw, ctx, agent.editPaths)) {
					return {
						block: true,
						reason: `${label}: запись в «${raw}» запрещена — вне разрешённых путей (editPaths: ${quoteList(agent.editPaths)}).`,
					};
				}
			}

			if (event.toolName === "bash" && agent.shell?.length && !isAllowAll(agent.shell)) {
				const command = typeof event.input?.command === "string" ? event.input.command : "";
				if (command) {
					const violation = findCommandViolation(command, agent.shell);
					if (violation) {
						return {
							block: true,
							reason: `${label}: команда не входит в разрешённый список (shell: ${quoteList(agent.shell)}). Запрещён сегмент: «${violation}».`,
						};
					}
				}
			}

			// Delegation allowlist — main session only (child nesting is enforced
			// natively by pi-subagents via allowed_subagents).
			if (
				(event.toolName === "Agent" || event.toolName === "subagent") &&
				!ctx.sessionManager?.getHeader?.()?.parentSession
			) {
				const spawnType =
					typeof event.input?.subagent_type === "string"
						? event.input.subagent_type
						: typeof event.input?.type === "string"
							? event.input.type
							: "";
				if (spawnType) {
					const denied = agent.role === "both" || (!!agent.subagents?.length && !agent.subagents.includes(spawnType));
					if (denied) {
						return {
							block: true,
							reason:
								agent.role === "both"
									? `${label}: делегация (Agent) для этой роли запрещена — работайте инструментами напрямую.`
									: `${label}: делегация агенту «${spawnType}» вне разрешённого списка (subagents: ${quoteList(agent.subagents ?? [])}).`,
						};
					}
				}
			}
		} catch {
			return; // fail open
		}
	});
}
