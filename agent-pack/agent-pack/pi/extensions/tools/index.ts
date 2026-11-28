/**
 * Missing tools for pi: webfetch, websearch, github_search, library_docs.
 *
 * Kilo/Claude ship webfetch/websearch as built-in tools; pi does not. This
 * extension re-implements them so agents in agent-pack (which reference them in
 * their `tools:` frontmatter) work unchanged under pi.
 *
 * - webfetch: GET a URL, return readable text (HTML stripped).
 * - websearch: intranet search backend (ABDT_WEBSEARCH_URL/KEY). Public engines
 *   are blocked by the corporate network, so without a backend the tool returns
 *   a warning instructing the agent to have the user search manually.
 * - github_search / library_docs: development research over reachable APIs
 *   (GitHub REST, NuGet) — see dev-search.ts.
 *
 * ask_user (child->human bridge) retired with the nicobailon subagents
 * migration: children ask the supervisor natively via `contact_supervisor`
 * (intercomBridge "always", see scripts/setup-subagents.js); primary sessions
 * keep rpiv ask_user_question. See docs/plans/subagents-migration.
 */

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";
import { loadPackEnv, runGithubSearch, runLibraryDocs } from "./dev-search.ts";

// --- helpers ---------------------------------------------------------------

/** Crude HTML -> text: strip tags, collapse whitespace, keep link text. */
function htmlToText(html: string): string {
	return html
		.replace(/<script[\s\S]*?<\/script>/gi, " ")
		.replace(/<style[\s\S]*?<\/style>/gi, " ")
		.replace(/<br\s*\/?>/gi, "\n")
		.replace(/<\/p>/gi, "\n\n")
		.replace(/<\/h[1-6]>/gi, "\n\n")
		.replace(/<\/li>/gi, "\n")
		.replace(/<[^>]+>/g, " ")
		.replace(/&nbsp;/gi, " ")
		.replace(/&amp;/gi, "&")
		.replace(/&lt;/gi, "<")
		.replace(/&gt;/gi, ">")
		.replace(/&quot;/gi, '"')
		.replace(/&#39;/gi, "'")
		.replace(/[ \t]+/g, " ")
		.replace(/\n{3,}/g, "\n\n")
		.trim();
}

const MAX_OUTPUT = 60 * 1024;

function truncate(text: string): string {
	if (Buffer.byteLength(text, "utf8") <= MAX_OUTPUT) return text;
	let out = text.slice(0, MAX_OUTPUT);
	while (Buffer.byteLength(out, "utf8") > MAX_OUTPUT) out = out.slice(0, -1);
	return `${out}\n\n[Output truncated]`;
}

// --- webfetch --------------------------------------------------------------

export default function (pi: ExtensionAPI) {
	// Import pack keys (ABDT_WEBSEARCH_*, GITHUB_TOKEN) from
	// ~/.pi/agent/.env — pi does not load .env files itself.
	loadPackEnv();
	pi.registerTool({
		name: "webfetch",
		label: "Web Fetch",
		description: "Fetch a URL over HTTP(S) and return its contents as readable text. Use for public web pages, docs, and APIs.",
		parameters: Type.Object({
			url: Type.String({ description: "Absolute URL to fetch (http/https)" }),
		}),

		async execute(_toolCallId, params, _signal, _onUpdate, _ctx) {
			let res: Response;
			try {
				res = await fetch(params.url, {
					headers: { "User-Agent": "agent-pack/pi webfetch" },
					redirect: "follow",
					signal: AbortSignal.timeout(30_000),
				});
			} catch (err) {
				return {
					content: [{ type: "text", text: `webfetch failed: ${err instanceof Error ? err.message : String(err)}` }],
					isError: true,
				};
			}

			if (!res.ok) {
				return {
					content: [
						{ type: "text", text: `webfetch ${params.url} -> HTTP ${res.status} ${res.statusText}` },
					],
					isError: true,
				};
			}

			const raw = await res.text();
			const contentType = res.headers.get("content-type") || "";
			const isHtml = /text\/html|application\/xhtml/i.test(contentType);
			const body = isHtml ? htmlToText(raw) : raw;
			return {
				content: [
					{
						type: "text",
						text: truncate(`URL: ${params.url}\nStatus: ${res.status}\nContent-Type: ${contentType}\n\n${body}`),
					},
				],
			};
		},
	});

	// --- websearch -----------------------------------------------------------

	pi.registerTool({
		name: "websearch",
		label: "Web Search",
		description:
			"Search the web / intranet for the given query and return top results. Requires a configured search backend (ABDT_WEBSEARCH_URL / ABDT_WEBSEARCH_KEY) or a reachable public endpoint; otherwise returns an explanation.",
		parameters: Type.Object({
			query: Type.String({ description: "Search query" }),
			maxResults: Type.Optional(Type.Number({ description: "Max results to return (default 5)" })),
		}),

		async execute(_toolCallId, params, _signal, _onUpdate, _ctx) {
			const base = process.env.ABDT_WEBSEARCH_URL;
			const key = process.env.ABDT_WEBSEARCH_KEY;

			if (!base) {
				return {
					content: [
						{
							type: "text",
							text:
								"WARNING: web search is unavailable in this environment. " +
								"Public search engines (Yandex, Bing, DuckDuckGo, SearXNG, Firecrawl, Tavily, Exa) are blocked by the corporate " +
								"network, and no intranet backend is configured (ABDT_WEBSEARCH_URL). " +
								"Tell the user (in Russian): «Автоматический веб-поиск в этой среде отключён — выполни поиск вручную и пришли результат (ссылки или текст).» " +
								"Do NOT retry public engines or fabricate results. " +
								"For development questions use instead: github_search (repos/code/issues/PRs), library_docs (up-to-date library documentation); " +
								"for internal knowledge use the confluence/jira skills. IMPORTANT: relay this warning to the user in your next visible reply — tool results are not shown to the user verbatim; they must learn that automatic web search is disabled here and that manual search is required.",
						},
					],
					isError: true,
				};
			}

			try {
				const url = new URL(base);
				url.searchParams.set("q", params.query);
				const headers: Record<string, string> = { Accept: "application/json" };
				if (key) headers.Authorization = `Bearer ${key}`;
				const res = await fetch(url.toString(), { headers, signal: AbortSignal.timeout(20_000) });
				if (!res.ok) {
					return {
						content: [
							{ type: "text", text: `websearch intranet backend failed: HTTP ${res.status} (${base}). Ask the user to search manually.` },
						],
						isError: true,
					};
				}
				return {
					content: [{ type: "text", text: `Search results for "${params.query}":

${truncate(await res.text())}` }],
				};
			} catch (err) {
				return {
					content: [
						{ type: "text", text: `websearch intranet backend failed: ${err instanceof Error ? err.message : String(err)}. Ask the user to search manually.` },
					],
					isError: true,
				};
			}
		},
	});

	// --- github_search ---------------------------------------------------------

	pi.registerTool({
		name: "github_search",
		label: "GitHub Search",
		description:
			"Search GitHub for repositories, code, issues, or pull requests (works from the corporate network). " +
			"Use to find libraries, usage examples, bug reports, and discussions. " +
			"type defaults to repo; code search requires GITHUB_TOKEN. " +
			"If GITHUB_TOKEN is absent or the search hits HTTP 403/429: ask the user FIRST, before any fallback — a primary agent asks for a fine-grained GitHub token (public read-only) and saves it as GITHUB_TOKEN in ~/.pi/agent/.env (masked; the next call picks it up); a subagent reports the missing token in its final report instead of asking. " +
			"Fall back to type=repo|issue|pr or exact-URL webfetch only after the user declined; do not silently substitute code search with webfetch/websearch.",
		parameters: Type.Object({
			query: Type.String({ description: "Search query (repo name, symbol, error message, …)" }),
			type: Type.Optional(
				Type.Union(
					[
						Type.Literal("repo"),
						Type.Literal("code"),
						Type.Literal("issue"),
						Type.Literal("pr"),
					],
					{ description: "What to search: repo (default), code, issue, pr" },
				),
			),
			maxResults: Type.Optional(Type.Number({ description: "Max results (default 5, max 20)" })),
		}),

		async execute(_toolCallId, params, _signal, _onUpdate, _ctx) {
			const { text, isError } = await runGithubSearch(params);
			return { content: [{ type: "text", text }], ...(isError ? { isError: true } : {}) };
		},
	});

	// --- library_docs ------------------------------------------------------------

	pi.registerTool({
		name: "library_docs",
		label: "Library Docs",
		description:
			"Get up-to-date documentation for a library/package: latest version and metadata from NuGet plus the project's own docs (llms.txt/README). " +
			"Use before coding against an unfamiliar or recently changed dependency. " +
			"Public NuGet only: for Abdt* corporate libraries do NOT use this tool — packages are not on public NuGet; use the abdt-gitlab skill (source in corporate GitLab) instead.",
		parameters: Type.Object({
			name: Type.String({ description: "Package/library name (e.g. Serilog, Microsoft.EntityFrameworkCore)" }),
			query: Type.Optional(Type.String({ description: "Optional topic to focus the excerpt on (e.g. 'bulk operations')" })),
			version: Type.Optional(Type.String({ description: "Optional version hint (informational)" })),
		}),

		async execute(_toolCallId, params, _signal, _onUpdate, _ctx) {
			const { text, isError } = await runLibraryDocs(params);
			return { content: [{ type: "text", text: truncate(text) }], ...(isError ? { isError: true } : {}) };
		},
	});
}
