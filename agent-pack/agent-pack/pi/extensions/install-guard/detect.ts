/**
 * install-guard/detect — чистый детектор двойной регистрации agent-pack.
 *
 * pi идентифицирует источники пакетов строкой из settings.json (`packages`).
 * Один и тот же пак можно одновременно подключить по локальному пути
 * (разработка) И по git/npm-URL — пи этого не замечает: дедупликация у него
 * только между глобальной и проектной настройками, а разные типы источников
 * дают разные identity. Обе копии грузятся; вторая сталкивается с первой по
 * именам тулов/флагов ("Tool X conflicts with ...") и целиком не
 * регистрируется.
 *
 * Модуль повторяет правила разбора источников pi (npm:/git:/lokal) без его
 * зависимостей, приводит каждый зарегистрированный источник к корневому
 * каталогу и сравнивает: одинаковый realpath (один каталог под двумя
 * записями) либо совпадающее имя пакета из package.json (две копии одного
 * пака). Чистые функции + файловые чтения — см. index.test.ts.
 */
import * as fs from "node:fs";
import * as path from "node:path";

export type SourceType =
	| { type: "npm"; name: string }
	| { type: "git"; host: string; path: string; ref?: string }
	| { type: "local"; path: string };

export type Scope = "user" | "project";

export interface RegisteredEntry {
	source: string;
	scope: Scope;
}

export interface ResolveCtx {
	agentDir: string; // ~/.pi/agent — база user-scope путей и корень хранилища npm/git
	cwd: string; // cwd pi — база project-scope путей (<cwd>/.pi)
	homeDir: string; // расширение ~/
}

const GIT_PROTOCOL = /^(https?|ssh|git):\/\//i;
const NON_LOCAL_PREFIXES = ["npm:", "git:", "github:", "http:", "https:", "ssh:"];

/** Имя пакета из npm-спецификации ("name@ver" -> "name", scoped поддерживается). */
function npmSpecName(spec: string): string {
	const m = spec.match(/^(@?[^@]+(?:\/[^@]+)?)(?:@.+)?$/);
	return m?.[1] ?? spec;
}

/** Разделение "<repo>@<ref>": первый '@' внутри пути после host'а (как у pi). */
function splitRef(url: string): { repo: string; ref?: string } {
	const scp = url.match(/^git@([^:]+):(.+)$/);
	if (scp) {
		const pp = scp[2] ?? "";
		const i = pp.indexOf("@");
		if (i <= 0 || i === pp.length - 1) return { repo: url };
		return { repo: `git@${scp[1]}:${pp.slice(0, i)}`, ref: pp.slice(i + 1) };
	}
	if (url.includes("://")) {
		try {
			const u = new URL(url);
			const pp = u.pathname.replace(/^\/+/, "");
			const i = pp.indexOf("@");
			if (i <= 0 || i === pp.length - 1) return { repo: url };
			u.pathname = `/${pp.slice(0, i)}`;
			return { repo: u.toString().replace(/\/$/, ""), ref: pp.slice(i + 1) };
		} catch {
			return { repo: url };
		}
	}
	const slash = url.indexOf("/");
	if (slash < 0) return { repo: url };
	const host = url.slice(0, slash);
	const pp = url.slice(slash + 1);
	const i = pp.indexOf("@");
	if (i <= 0 || i === pp.length - 1) return { repo: url };
	return { repo: `${host}/${pp.slice(0, i)}`, ref: pp.slice(i + 1) };
}

/** Git-источник: git:-префикс (все шорткаты) или явный протокол (только URL). */
function parseGitLike(source: string): Extract<SourceType, { type: "git" }> | null {
	const hasGitPrefix = source.startsWith("git:");
	const url = hasGitPrefix ? source.slice(4).trim() : source;
	if (!hasGitPrefix && !GIT_PROTOCOL.test(url)) return null;
	const { repo, ref } = splitRef(url);
	if (!repo) return null;
	let host = "";
	let repoPath = "";
	const scp = repo.match(/^git@([^:]+):(.+)$/);
	if (scp) {
		host = scp[1] ?? "";
		repoPath = scp[2] ?? "";
	} else if (GIT_PROTOCOL.test(repo)) {
		try {
			const u = new URL(repo);
			host = u.hostname;
			repoPath = u.pathname.replace(/^\/+/, "");
		} catch {
			return null;
		}
	} else {
		const i = repo.indexOf("/");
		if (i < 0) return null;
		host = repo.slice(0, i);
		repoPath = repo.slice(i + 1);
		if (!host.includes(".") && host !== "localhost") return null;
	}
	repoPath = repoPath.replace(/^\/+/, "").replace(/\.git$/, "");
	if (!host || !repoPath || repoPath.split("/").length < 2) return null;
	const git: { type: "git"; host: string; path: string; ref?: string } = { type: "git", host, path: repoPath };
	if (ref) git.ref = ref;
	return git;
}

/** Тип источника по правилам pi: npm: -> npm; локальные префиксы/пути -> local; иначе пробуем git. */
export function parseSource(raw: string): SourceType {
	const source = raw.trim();
	if (source.startsWith("npm:")) return { type: "npm", name: npmSpecName(source.slice(4).trim()) };
	if (!NON_LOCAL_PREFIXES.some((p) => source.startsWith(p))) return { type: "local", path: source };
	return parseGitLike(source) ?? { type: "local", path: source };
}

/** Корневой каталог установленного источника (резолюция как у package-manager pi):
 *  npm/git — хранилище pi (user: <agentDir>, project: <cwd>/.pi);
 *  локальные пути — относительно baseDir по скоупу (user: <agentDir>,
 *  project: <cwd>/.pi), как getBaseDirForScope в pi. */
export function resolveSourceRoot(parsed: SourceType, scope: Scope, ctx: ResolveCtx): string {
	const storageDir = scope === "project" ? path.join(ctx.cwd, ".pi") : ctx.agentDir;
	if (parsed.type === "npm") {
		return path.join(storageDir, "npm", "node_modules", parsed.name);
	}
	if (parsed.type === "git") {
		return path.join(storageDir, "git", parsed.host, parsed.path);
	}
	// Записанные пути могут содержать виндовые обратные слэши — нормализуем.
	const p = parsed.path.replace(/\\/g, "/");
	const expanded = p === "~" ? ctx.homeDir : p.startsWith("~/") ? path.join(ctx.homeDir, p.slice(2)) : p;
	const normalized = path.normalize(expanded);
	return path.isAbsolute(normalized) ? normalized : path.normalize(path.join(storageDir, normalized));
}

/** Имя пакета из <root>/package.json (undefined, если прочитать не удалось). */
export function readPackName(root: string): string | undefined {
	try {
		const pkg = JSON.parse(fs.readFileSync(path.join(root, "package.json"), "utf-8"));
		return typeof pkg?.name === "string" ? pkg.name : undefined;
	} catch {
		return undefined;
	}
}

/** Регистрация из settings.json: строка или объект с полем source. */
export function readRegisteredEntries(files: Array<{ file: string; scope: Scope }>): RegisteredEntry[] {
	const out: RegisteredEntry[] = [];
	for (const { file, scope } of files) {
		let settings: unknown;
		try {
			settings = JSON.parse(fs.readFileSync(file, "utf-8"));
		} catch {
			continue; // нет файла / битый JSON — молча пропускаем (pi сам сообщит)
		}
		const packages = (settings as { packages?: unknown })?.packages;
		if (!Array.isArray(packages)) continue;
		for (const entry of packages) {
			if (typeof entry === "string") out.push({ source: entry, scope });
			else if (entry && typeof entry === "object" && typeof (entry as { source?: unknown }).source === "string")
				out.push({ source: (entry as { source: string }).source, scope });
		}
	}
	return out;
}

const normKey = (p: string): string => p.toLowerCase();

/**
 * Источники, дублирующие наш пак: тот же realpath, что и selfRoot, либо то же
 * имя пакета. Невозможно резолвнуть / каталог отсутствует — пропускается
 * (не может конфликтовать в рантайме). Возвращает строки исходников, как они
 * записаны (проектные помечены), отсортированные, без повторов.
 */
export function findDuplicateSources(
	entries: RegisteredEntry[],
	selfRoot: string,
	selfPackName: string | undefined,
	ctx: ResolveCtx,
): string[] {
	let selfReal: string | undefined;
	try {
		selfReal = normKey(fs.realpathSync(selfRoot));
	} catch {
		selfReal = normKey(path.resolve(selfRoot));
	}
	const out: string[] = [];
	const seen = new Set<string>();
	for (const entry of entries) {
		const key = `${entry.scope}:${entry.source}`;
		if (seen.has(key)) continue;
		seen.add(key);
		const root = resolveSourceRoot(parseSource(entry.source), entry.scope, ctx);
		if (!fs.existsSync(root)) continue;
		let real: string;
		try {
			real = fs.realpathSync(root);
		} catch {
			continue;
		}
		const norm = normKey(real);
		const dupe = norm === selfReal || (norm !== selfReal && selfPackName !== undefined && readPackName(real) === selfPackName);
		if (dupe) out.push(entry.scope === "project" ? `${entry.source} (проект)` : entry.source);
	}
	return out.sort();
}
