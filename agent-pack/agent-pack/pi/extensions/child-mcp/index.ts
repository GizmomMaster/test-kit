/**
 * child-mcp — поднимает в каждого субагента-ребёнка полный builtin MCP родительской
 * сессии (все серверы ~/.pi/agent/mcp.json: abdt-mcp wiki + microsoft-learn).
 *
 * Зачем: база знаний пака — корпоративный MCP-сервер abdt-mcp (wiki_*-тулы), и
 * полнодоступные дети (coder/tester, без tools:-строки) должны получать её без
 * канонических токенов. SDK-сессии детей не резолвят builtin-имена вроде
 * "builtin:mcp" в additionalExtensionPaths (нет реестра builtin-расширений —
 * проверено живьём), а селектор mcp:<server> требует allowlist-строку и урезал бы
 * ребёнка до одних mcp-тулов. pi при этом экспортирует фабрику builtin-MCP как
 * пакетный экспорт createMcpExtension (@earendil-works/pi-coding-agent; docs
 * благословляют её для сессий без builtin MCP) — вызов на api ребёнка регистрирует
 * тула всех серверов как mcp__<сервер>__<тул>. Верифицировано live 2026-10-28:
 * полнодоступный ребёнок получил 32 тула (8 MCP) и вызвал wiki_index/mcp_ping.
 *
 * Доставка — settings.json -> subagents.defaultSubagentOnlyExtensions (абсолютный
 * путь этого файла): тот же child-only канал, что pi-lsp. Пишут дважды:
 * scripts/setup-subagents.js (npm postinstall) и pi/extensions/deps-guard (на
 * каждом session_start, set-if-absent/починка собственного пути). В primary
 * расширение НЕ грузится (у главной сессии свой builtin:mcp) — двойного
 * подключения нет. Не сочетается с селектором mcp:<server> в tools того же
 * агента (две MCP-фабрики в одном ребёнке = жёсткое падение запуска, верифицировано
 * live 2026-10-28) — канонических mcp:-селекторов в паке нет (см. $PiToolMap в
 * scripts/generate.ps1: токен mcp для pi не эмитит ничего).
 */
import { createMcpExtension } from "@earendil-works/pi-coding-agent";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// Защита от повторной загрузки одного и того же ребёнка: файл может попасть в одну
// сессию через два канала (ambient + явный список). Реестр уже подключённых
// api-объектов живёт в globalThis под well-known symbol — его делят все экземпляры
// модуля (src и dist-зеркало) и все сессии процесса. Разные сессии имеют разные
// api-объекты: каждая подключает MCP себе.
const LOADED_KEY = Symbol.for("abdt.agentPack.childMcp.loadedSessions");
type LoadedSessions = WeakSet<object>;

function loadedSessions(): LoadedSessions {
	const g = globalThis as unknown as Record<PropertyKey, unknown>;
	let sessions = g[LOADED_KEY] as LoadedSessions | undefined;
	if (!sessions) {
		sessions = new WeakSet<object>();
		g[LOADED_KEY] = sessions;
	}
	return sessions;
}

export default async function childMcp(pi: ExtensionAPI): Promise<void> {
	const api = pi as unknown as object;
	const seen = loadedSessions();
	if (seen.has(api)) return; // второй заход по той же сессии — не переподключать
	seen.add(api);
	await createMcpExtension()(pi);
}
