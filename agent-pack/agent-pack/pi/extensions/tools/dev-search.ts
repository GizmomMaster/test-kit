/**
 * Development-oriented research tools: github_search and library_docs.
 *
 * Corporate egress blocks most public search engines (verified: Yandex, Bing,
 * DuckDuckGo, SearXNG instances, Firecrawl/Tavily/Exa), but the GitHub REST API
 * and NuGet API are reachable. These modules implement working substitutes for
 * "web search" in a development context:
 *
 * - github_search: GitHub repository / code / issue / PR search.
 *   Repos, issues and PRs work without a token (10 req/min); code search
 *   requires GITHUB_TOKEN.
 * - library_docs: current documentation for a library, assembled from
 *   NuGet metadata + the project's own docs (llms.txt / README via
 *   raw.githubusercontent.com). Public NuGet only — Abdt* corporate
 *   libraries are redirected to the abdt-gitlab skill.
 *
 * Both share a small LRU cache (protects anonymous quota from repeated
 * identical calls) and a minimal .env loader for pack keys.
 */

import { readFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { gunzipSync } from "node:zlib";

// --- pack .env loader --------------------------------------------------------
// pi does not load .env on its own; the settings template instructs users to put
// these keys into ~/.pi/agent/.env. Only whitelisted keys are imported, never
// overriding values already present in the environment.
const PACK_ENV_KEYS = [
	"ABDT_WEBSEARCH_URL",
	"ABDT_WEBSEARCH_KEY",
	"GITHUB_TOKEN",
];

let packEnvLoaded = false;

/** Import whitelisted keys from ~/.pi/agent/.env. Idempotent; force re-reads (mid-session token saves). */
export function loadPackEnv(force = false): void {
	if (packEnvLoaded && !force) return;
	packEnvLoaded = true;
	try {
		const file = path.join(os.homedir(), ".pi", "agent", ".env");
		const text = readFileSync(file, "utf8");
		for (const line of text.split(/\r?\n/)) {
			const m = line.match(/^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s*$/);
			if (!m) continue;
			const key = m[1];
			if (!PACK_ENV_KEYS.includes(key)) continue;
			if (process.env[key]) continue; // real environment wins
			let value = m[2];
			if (
				(value.startsWith('"') && value.endsWith('"')) ||
				(value.startsWith("'") && value.endsWith("'"))
			) {
				value = value.slice(1, -1);
			}
			process.env[key] = value;
		}
	} catch {
		/* no .env file — nothing to import */
	}
}

// --- tiny LRU cache (anonymous-quota protection) ------------------------------

interface CacheEntry {
	at: number;
	value: unknown;
}

const CACHE_TTL_MS = 5 * 60 * 1000;
const CACHE_MAX_ENTRIES = 50;
const cache = new Map<string, CacheEntry>();

async function cached<T>(key: string, produce: () => Promise<T>): Promise<T> {
	const hit = cache.get(key);
	if (hit && Date.now() - hit.at < CACHE_TTL_MS) {
		cache.delete(key);
		cache.set(key, hit); // refresh recency
		return hit.value as T;
	}
	const value = await produce();
	if (cache.size >= CACHE_MAX_ENTRIES) {
		const oldest = cache.keys().next().value;
		if (oldest !== undefined) cache.delete(oldest);
	}
	cache.set(key, { at: Date.now(), value });
	return value;
}

// --- shared fetch helpers ------------------------------------------------------

const FETCH_TIMEOUT_MS = 20_000;
const UA = "agent-pack/pi dev-research";

async function fetchWithTimeout(url: string, init: RequestInit = {}): Promise<Response> {
	return fetch(url, {
		redirect: "follow",
		signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
		...init,
		headers: { "User-Agent": UA, ...(init.headers ?? {}) },
	});
}

async function fetchJson<T>(url: string, init: RequestInit = {}): Promise<{ json: T; res: Response }> {
	const res = await fetchWithTimeout(url, init);
	const text = await res.text();
	let parsed: T | null = null;
	try {
		parsed = JSON.parse(text) as T;
	} catch {
		throw new Error(`HTTP ${res.status}, non-JSON body (${text.slice(0, 120).replace(/\s+/g, " ")})`);
	}
	return { json: parsed as T, res };
}

function short(s: unknown, n: number): string {
	const t = String(s ?? "").replace(/\s+/g, " ").trim();
	return t.length > n ? `${t.slice(0, n - 1)}…` : t;
}

function dateOf(s: unknown): string {
	return typeof s === "string" ? s.slice(0, 10) : "";
}

async function gunzipIf(buf: Buffer): Promise<Buffer> {
	return buf[0] === 0x1f && buf[1] === 0x8b ? gunzipSync(buf) : buf;
}

// --- github_search ------------------------------------------------------------

export interface GithubSearchParams {
	query: string;
	type?: "repo" | "code" | "issue" | "pr";
	maxResults?: number;
}

interface GhRepoItem {
	full_name: string;
	html_url: string;
	description?: string | null;
	stargazers_count?: number;
	language?: string | null;
	pushed_at?: string;
}

interface GhCodeItem {
	repository: { full_name: string };
	path: string;
	html_url: string;
	snippet?: string;
}

interface GhIssueItem {
	title: string;
	html_url: string;
	state: string;
	comments?: number;
	created_at?: string;
	pull_request?: unknown;
}

function ghHeaders(token: string | undefined): Record<string, string> {
	const h: Record<string, string> = {
		Accept: "application/vnd.github+json",
		"X-GitHub-Api-Version": "2022-11-28",
	};
	if (token) h.Authorization = `Bearer ${token}`;
	return h;
}

function formatRepos(items: GhRepoItem[]): string {
	return items
		.map(
			(r, i) =>
				`${i + 1}. ${r.full_name} ⭐${r.stargazers_count ?? 0}` +
				`${r.language ? ` (${r.language})` : ""}${r.pushed_at ? `, pushed ${dateOf(r.pushed_at)}` : ""}\n` +
				`   ${short(r.description, 160)}\n   ${r.html_url}`,
		)
		.join("\n");
}

function formatCode(items: GhCodeItem[]): string {
	return items
		.map((r, i) => `${i + 1}. ${r.repository.full_name}:${r.path}\n   ${short(r.snippet, 220)}\n   ${r.html_url}`)
		.join("\n");
}

function issueRepoName(item: GhIssueItem): string {
	const m = item.html_url?.match(/github\.com\/([^/]+\/[^/]+)/);
	return m ? m[1] : "";
}

function formatIssues(items: GhIssueItem[]): string {
	return items
		.map((r, i) => {
			const kind = r.pull_request ? "PR" : "issue";
			return (
				`${i + 1}. [${kind}·${r.state}] ${r.title}\n` +
				`   ${issueRepoName(r)} · ${r.comments ?? 0} comments · created ${dateOf(r.created_at)}\n   ${r.html_url}`
			);
		})
		.join("\n");
}

/** Run a GitHub search; returns formatted text (isError flag set on failure). */
export async function runGithubSearch(params: GithubSearchParams): Promise<{ text: string; isError?: boolean }> {
	loadPackEnv();
	let token = process.env.GITHUB_TOKEN;
	if (!token) {
		// token may have been saved to ~/.pi/agent/.env mid-session (asked on 403) — re-read
		loadPackEnv(true);
		token = process.env.GITHUB_TOKEN;
	}
	const type = params.type ?? "repo";
	const max = Math.max(1, Math.min(Math.round(params.maxResults ?? 5), 20));
	const q = String(params.query ?? "").trim();
	if (!q) return { text: "github_search: parameter `query` must be a non-empty string.", isError: true };

	if (type === "code" && !token) {
		return {
			text:
				"github_search: code search requires authentication (GitHub rejects anonymous code queries). " +
				"Owner protocol — ask FIRST, before any fallback: a primary agent asks the user now (via ask_user_question) for a fine-grained GitHub token (public read-only, no extra permissions), " +
				"saves it as GITHUB_TOKEN into ~/.pi/agent/.env (masked confirmation, never echo the full value) and retries — the next call picks it up without restart. " +
				"A subagent cannot ask — do not retry; report that GITHUB_TOKEN is missing in the final report so the teamlead/user handles it. " +
				"Fall back to type=repo|issue|pr or an exact-URL webfetch ONLY after the user was asked and declined (or a subagent reported); silently substituting code search with webfetch/websearch without asking is a protocol violation.",
			isError: true,
		};
	}

	const endpointByType: Record<string, string> = {
		repo: `https://api.github.com/search/repositories?q=${encodeURIComponent(q)}&per_page=${max}`,
		code: `https://api.github.com/search/code?q=${encodeURIComponent(q)}&per_page=${max}`,
		issue: `https://api.github.com/search/issues?q=${encodeURIComponent(q)}&per_page=${max}`,
		pr: `https://api.github.com/search/issues?q=${encodeURIComponent(`${q} is:pr`)}&per_page=${max}`,
	};

	const produce = async (): Promise<string> => {
		const { json, res } = await fetchJson<{ total_count?: number; items?: unknown[]; message?: string }>(
			endpointByType[type],
			{ headers: ghHeaders(token) },
		);
		if (!res.ok) {
			if (res.status === 403 || res.status === 429) {
				throw new Error(
					`GitHub search rate limit exceeded (HTTP ${res.status}). ` +
						`${token ? "Check token limits." : "Unauthenticated search allows ~10 requests/min on this shared IP."} ` +
						`Ask the user for a fine-grained GitHub token (public read-only, no extra permissions), ` +
						`save it as GITHUB_TOKEN into ~/.pi/agent/.env (masked confirmation, never echo the full value) and retry — the next call picks it up. ` +
						`As a subagent, do not retry — report the token problem in your final report instead.`,
				);
			}
			throw new Error(`GitHub search HTTP ${res.status}: ${short(json.message, 160)}`);
		}
		const items = (json.items ?? []) as never[];
		const header = `GitHub ${type} search: ${json.total_count ?? items.length} matches for "${q}" (showing ${items.length})`;
		const body =
			type === "repo"
				? formatRepos(items as GhRepoItem[])
				: type === "code"
					? formatCode(items as GhCodeItem[])
					: formatIssues(items as GhIssueItem[]);
		const remaining = res.headers.get("x-ratelimit-remaining");
		const footer =
			remaining !== null && Number(remaining) <= 2 ? "\n\n[note: GitHub search rate limit almost exhausted]" : "";
		return `${header}\n\n${body}${footer}`;
	};

	try {
		const text = await cached(`gh:${type}:${q.toLowerCase()}:${max}`, produce);
		return { text };
	} catch (err) {
		return { text: `github_search failed: ${err instanceof Error ? err.message : String(err)}`, isError: true };
	}
}



// --- library_docs ----------------------------------------------------------------

export interface LibraryDocsParams {
	name: string;
	query?: string;
	version?: string;
}

interface NuGetDependency {
	id: string;
	range?: string;
}

interface NuGetCatalogEntry {
	description?: string;
	projectUrl?: string;
	repositoryUrl?: string;
	licenseExpression?: string;
	licenseUrl?: string;
	dependencyGroups?: Array<{ dependencies?: NuGetDependency[] }>;
}

interface NuGetRegIndex {
	items?: Array<{ "@id"?: string }>;
}

interface NuGetRegPage {
	items?: Array<{ catalogEntry?: NuGetCatalogEntry }>;
}

interface ResolvedRepo {
	full_name: string;
	html_url: string;
	stargazers_count?: number;
}

/** Latest stable version + catalog metadata from the official NuGet feeds. */
async function fetchNuGetMeta(name: string): Promise<{ text: string; projectUrl?: string; repoUrl?: string }> {
	const ids = [name];
	if (name.toLowerCase() !== name) ids.push(name.toLowerCase());
	let lastErr = "unreachable";
	for (const id of ids) {
		let latestAny = "";
		let latestStable = "";
		let meta: NuGetCatalogEntry | undefined;
		try {
			const idxRes = await fetchWithTimeout(
				`https://api.nuget.org/v3-flatcontainer/${encodeURIComponent(id)}/index.json`,
			);
			if (!idxRes.ok) throw new Error(`flatcontainer HTTP ${idxRes.status}`);
			const idx = (await idxRes.json()) as { versions?: string[] };
			const versions = idx.versions ?? [];
			if (versions.length === 0) throw new Error("package exists but has no versions");
			latestAny = versions[versions.length - 1];
			const stable = versions.filter((v) => !v.includes("-"));
			latestStable = stable[stable.length - 1] ?? "";

			// Registration feed is paginated: index -> newest page -> its last catalogEntry.
			try {
				const regRes = await fetchWithTimeout(
					`https://api.nuget.org/v3/registration5-gz-semver2/${encodeURIComponent(id)}/index.json`,
				);
				if (regRes.ok) {
					const regText = (await gunzipIf(Buffer.from(await regRes.arrayBuffer()))).toString("utf8");
					const reg = JSON.parse(regText) as NuGetRegIndex;
					const pageUrl = reg.items?.at(-1)?.["@id"];
					if (pageUrl) {
						const pageRes = await fetchWithTimeout(pageUrl);
						if (pageRes.ok) {
							const pageText = (await gunzipIf(Buffer.from(await pageRes.arrayBuffer()))).toString("utf8");
							const page = JSON.parse(pageText) as NuGetRegPage;
							meta = page.items?.at(-1)?.catalogEntry;
						}
					}
				}
			} catch {
				meta = undefined; // metadata is a bonus; the version list alone is enough
			}
		} catch (err) {
			lastErr = err instanceof Error ? err.message : String(err);
			continue;
		}

		const lines = [
			`Package (NuGet): ${id}`,
			`Latest: ${latestAny}${latestStable && latestStable !== latestAny ? ` (stable: ${latestStable})` : ""}`,
		];
		if (meta?.description) lines.push(`Description: ${short(meta.description, 300)}`);
		if (meta?.projectUrl) lines.push(`Project: ${meta.projectUrl}`);
		else if (meta?.repositoryUrl) lines.push(`Repository: ${meta.repositoryUrl}`);
		const license = meta?.licenseExpression || meta?.licenseUrl;
		if (license) lines.push(`License: ${license}`);
		const deps = meta?.dependencyGroups?.[0]?.dependencies ?? [];
		if (deps.length > 0) {
			lines.push(
				`Dependencies (${deps.length}): ${deps
					.slice(0, 6)
					.map((d) => `${d.id}${d.range ? ` ${d.range}` : ""}`)
					.join(", ")}${deps.length > 6 ? ", …" : ""}`,
			);
		}
		return { text: lines.join("\n"), projectUrl: meta?.projectUrl, repoUrl: meta?.repositoryUrl };
	}
	throw new Error(lastErr);
}

// Best-effort docs straight from the upstream repo (works without any third-party index).
const DOC_FILE_CANDIDATES = ["llms.txt", "README.md", "readme.md", "Readme.md"];

/** Keep the part of a long doc nearest to the topic; fall back to the beginning. */
function excerptAround(text: string, query: string | undefined, limit: number): string {
	if (Buffer.byteLength(text, "utf8") <= limit) return text;
	const lower = text.toLowerCase();
	const tokens = (query ?? "").toLowerCase().split(/[\s,]+/).filter((t) => t.length >= 4);
	let anchor = -1;
	let best = 0;
	for (const t of tokens) {
		let idx = lower.indexOf(t);
		let count = 0;
		while (idx !== -1) {
			count++;
			if (anchor < 0) anchor = idx;
			idx = lower.indexOf(t, idx + t.length);
		}
		if (count > best) {
			best = count;
			anchor = Math.max(0, idx - t.length - 300);
		}
	}
	if (anchor < 0 || anchor > limit) anchor = 0;
	const out = text.slice(anchor, anchor + limit);
	return (anchor > 0 ? "…[excerpt near relevant section]…\n" : "") + out;
}

/** Quick check whether a repo publishes one of the known doc files (rate-limit aware). */
async function probeDocFile(repoFullName: string): Promise<string | null> {
	for (const file of DOC_FILE_CANDIDATES) {
		try {
			const res = await fetchWithTimeout(`https://raw.githubusercontent.com/${repoFullName}/HEAD/${file}`);
			if (res.ok) return file;
			if (res.status === 403 || res.status === 429) return null;
		} catch {
			return null;
		}
	}
	return null;
}

async function fetchRepoDocs(repoFullName: string, query: string | undefined): Promise<{ text: string; fileUsed: string }> {
	let lastErr = "unreachable";
	for (const file of DOC_FILE_CANDIDATES) {
		try {
			const res = await fetchWithTimeout(`https://raw.githubusercontent.com/${repoFullName}/HEAD/${file}`);
			if (!res.ok) {
				lastErr = `HTTP ${res.status} for ${file}`;
				continue;
			}
			const text = (await res.text()).trim();
			if (!text) continue;
			return { text: excerptAround(text, query, 3500), fileUsed: file };
		} catch (err) {
			lastErr = err instanceof Error ? err.message : String(err);
		}
	}
	throw new Error(lastErr);
}

// Canonical upstream repos for major .NET packages whose names do not surface in
// GitHub search (verified: "EntityFrameworkCore" / "Entity Framework Core" queries
// never return dotnet/efcore among top hits). Matched on full name or last segment.
const CANONICAL_REPOS: Record<string, string> = {
	entityframeworkcore: "dotnet/efcore",
	aspnetcore: "aspnetcore/AspNetCore",
	"extensions.dependencyinjection": "dotnet/runtime",
	"extensions.logging.abstractions": "dotnet/runtime",
	testframework: "microsoft/testframework",
	xunit: "xunit/xunit",
	benchmarkdotnet: "dotnet/BenchmarkDotNet",
	opentelemetry: "open-telemetry/opentelemetry-dotnet",
	dapper: "DapperLib/Dapper",
	mediatr: "jbogard/MediatR",
	automapper: "AutoMapper/AutoMapper",
	fluentvalidation: "FluentValidation/FluentValidation",
	serilog: "serilog/serilog",
	nlog: "NLog/NLog",
	moq: "moq/moq4",
	nsubstitute: "nsubstitute/NSubstitute",
	"swashbuckle.aspnetcore": "domaindrivendev/Swashbuckle.AspNetCore",
	masstransit: "MassTransit/MassTransit",
	hangfire: "HangfireIO/Hangfire",
};

function canonicalRepo(name: string): ResolvedRepo | undefined {
	const keys = [name.toLowerCase(), (name.split(/[.\s]/).filter(Boolean).pop() ?? "").toLowerCase()];
	for (const k of keys) {
		const repo = CANONICAL_REPOS[k];
		if (repo) return { full_name: repo, html_url: `https://github.com/${repo}` };
	}
	return undefined;
}

/** Find the canonical upstream repo: NuGet-declared links first, then ranked name search. */
async function resolveUpstreamRepo(name: string, nugetUrls: string[]): Promise<ResolvedRepo> {
	for (const url of nugetUrls) {
		const m = /github\.com[/:]([\w.-]+)\/([\w.-]+?)(?:\.git)?(?:[/?#]|$)/i.exec(url);
		if (m) {
			return { full_name: `${m[1]}/${m[2]}`, html_url: `https://github.com/${m[1]}/${m[2]}` };
		}
	}
		// Well-known .NET package -> canonical repo shortcut.
	const canon = canonicalRepo(name);
	if (canon) {
		const file = await probeDocFile(canon.full_name);
		if (file) return canon;
	}

// Candidate spellings: full id, last dot-segment, and its camel-split form
	// ("Microsoft.EntityFrameworkCore" -> "Entity Framework Core").
	const candidates = [name];
	const last = name.split(/[.\s]/).filter(Boolean).pop() ?? "";
	if (last && last.toLowerCase() !== name.toLowerCase()) candidates.push(last);
	const spaced = last.replace(/([a-z\d])([A-Z])/g, "$1 $2");
	if (spaced && spaced.toLowerCase() !== last.toLowerCase()) candidates.push(spaced);
	for (const cand of candidates) {
		const { json, res } = await fetchJson<{ total_count?: number; items?: ResolvedRepo[] }>(
			`https://api.github.com/search/repositories?q=${encodeURIComponent(`${cand} in:name,description`)}&sort=stars&order=desc&per_page=5`,
			{ headers: ghHeaders(process.env.GITHUB_TOKEN) },
		);
		if (!res.ok) throw new Error(`repo search HTTP ${res.status}`);
		for (const repo of json.items ?? []) {
			const file = await probeDocFile(repo.full_name);
			if (file) return repo;
		}
	}
	throw new Error(`no repository with readable docs matching "${name}"`);
}

/** Assemble "current docs for a library" from reachable sources; first win wins. */
export async function runLibraryDocs(params: LibraryDocsParams): Promise<{ text: string; isError?: boolean }> {
	loadPackEnv();
	const name = String(params.name ?? "").trim();
	const query = String(params.query ?? "").trim();
	if (!name) return { text: "library_docs: parameter `name` must be a non-empty string.", isError: true };
	void params.version; // reserved for future version-pinned lookups; current output reports latest

	const errors: string[] = [];
	const sections: string[] = [];
	let nugetUrl: string | undefined;
	let nugetRepoUrl: string | undefined;

	try {
		const nu = await cached(`nuget:${name.toLowerCase()}`, () => fetchNuGetMeta(name));
		sections.push(nu.text);
		nugetUrl = nu.projectUrl;
		nugetRepoUrl = nu.repoUrl;
	} catch (err) {
		errors.push(`nuget: ${err instanceof Error ? err.message : String(err)}`);
	}

	try {
		const docText = await cached(`repo-docs:${name.toLowerCase()}:${query ? "q" : "nq"}`, async () => {
			const urls = [nugetRepoUrl, nugetUrl].filter((x): x is string => Boolean(x));
			const repo = await resolveUpstreamRepo(name, urls);
			const { text: doc, fileUsed } = await fetchRepoDocs(repo.full_name, query);
			const stars = repo.stargazers_count != null ? `, ⭐${repo.stargazers_count}` : "";
			return (
				`Upstream docs (${repo.full_name}, source: ${fileUsed}${stars})\n` +
				`${repo.html_url}\n${doc}`
			);
		});
		sections.push(docText);
	} catch (err) {
		errors.push(`repo-docs: ${err instanceof Error ? err.message : String(err)}`);
	}

	if (sections.length === 0) {
		return {
			text:
				`library_docs: could not resolve documentation for "${name}". Tried: ${errors.join("; ")}. ` +
				"Check the package/repo spelling and try again.",
			isError: true,
		};
	}
	return {
		text: `Documentation for "${name}"${query ? ` (topic: ${query})` : ""}:\n\n${sections.join("\n\n---\n\n")}`,
	};
}
