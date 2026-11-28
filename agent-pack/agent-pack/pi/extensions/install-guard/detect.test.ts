/**
 * Standalone self-test for install-guard/detect.ts. Run: node detect.test.ts
 * Exits non-zero on the first failure. Platform-neutral: temp dirs for all
 * filesystem cases, fixed fake dirs for resolver math.
 */
import assert from "node:assert";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
	parseSource,
	resolveSourceRoot,
	readPackName,
	readRegisteredEntries,
	findDuplicateSources,
	type RegisteredEntry,
	type Scope,
} from "./detect.ts";

let passed = 0;
function ok(name: string, fn: () => void) {
	try {
		fn();
		passed++;
	} catch (e) {
		console.error(`FAIL: ${name}`);
		console.error(e);
		process.exit(1);
	}
}

const eq = (actual: unknown, expected: unknown, label?: string) =>
	assert.deepStrictEqual(actual, expected, label);

// --- parseSource: тип источника по правилам pi
ok("npm spec with version", () =>
	eq(parseSource("npm:pi-mcp-adapter@2.32.1"), { type: "npm", name: "pi-mcp-adapter" }));
ok("npm scoped spec", () =>
	eq(parseSource("npm:@juicesharp/rpiv-todo"), { type: "npm", name: "@juicesharp/rpiv-todo" }));
ok("local relative path", () =>
	eq(parseSource("../../tools/agent-pack"), { type: "local", path: "../../tools/agent-pack" }));
ok("local windows backslashes", () =>
	eq(parseSource("..\\..\\..\\..\\tools\\agent-pack"), { type: "local", path: "..\\..\\..\\..\\tools\\agent-pack" }));
ok("https url with branch ref", () =>
	eq(
		parseSource("https://gitlab.akbars.tech/sharedprojects/abdt.llm.agentpack.git@feature/pi-support"),
		{ type: "git", host: "gitlab.akbars.tech", path: "sharedprojects/abdt.llm.agentpack", ref: "feature/pi-support" },
	));
ok("https url without ref", () =>
	eq(
		parseSource("https://gitlab.example.com/team/repo.git"),
		{ type: "git", host: "gitlab.example.com", path: "team/repo" },
	));
ok("git: prefix shorthand with ref", () =>
	eq(
		parseSource("git:gitlab.akbars.tech/sharedprojects/x.git@main"),
		{ type: "git", host: "gitlab.akbars.tech", path: "sharedprojects/x", ref: "main" },
	));
ok("git: prefix + scp-like with ref", () =>
	eq(
		parseSource("git:git@gitlab.example.com:a/b/c.git@dev"),
		{ type: "git", host: "gitlab.example.com", path: "a/b/c", ref: "dev" },
	));
ok("git: prefix + scp-like without ref", () =>
	eq(
		parseSource("git:git@gitlab.example.com:a/b/c.git"),
		{ type: "git", host: "gitlab.example.com", path: "a/b/c" },
	));
ok("bare scp-like stays local (pi без префикса git: так же делает)", () =>
	eq(parseSource("git@gitlab.example.com:a/b/c.git"), { type: "local", path: "git@gitlab.example.com:a/b/c.git" }));
ok("ssh:// url", () =>
	eq(
		parseSource("ssh://git@host.io/a/b.git"),
		{ type: "git", host: "host.io", path: "a/b" },
	));
ok("file: URL stays local", () =>
	eq(parseSource("file:C:/somewhere/pack"), { type: "local", path: "file:C:/somewhere/pack" }));
ok("github: shorthand is not a pi git source", () =>
	eq(parseSource("github:user/repo"), { type: "local", path: "github:user/repo" }));
ok("bare host/path without git: prefix is local", () =>
	eq(parseSource("gitlab.example.com/a/b.git@main"), { type: "local", path: "gitlab.example.com/a/b.git@main" }));
ok("single-segment repo rejected -> local fallback", () =>
	eq(parseSource("git:example.com/onlyone.git"), { type: "local", path: "git:example.com/onlyone.git" }));

// --- resolveSourceRoot: резолюция каталога установки
const CTX = { agentDir: "/home/u/.pi/agent", cwd: "/w/proj", homeDir: "/home/u" };
if (process.platform !== "win32") {
	ok("local relative -> baseDir по скоупу (user: agentDir, как у pi)", () =>
		eq(resolveSourceRoot({ type: "local", path: "../rel/pack" }, "user", CTX), "/home/u/.pi/rel/pack"));
	ok("local project-scope relative -> cwd/.pi base", () =>
		eq(resolveSourceRoot({ type: "local", path: "../rel/pack" }, "project", CTX), "/w/proj/rel/pack"));
	ok("local absolute untouched", () =>
		eq(resolveSourceRoot({ type: "local", path: "/opt/pack" }, "project", CTX), "/opt/pack"));
	ok("local ~ expansion", () =>
		eq(resolveSourceRoot({ type: "local", path: "~/pack" }, "user", CTX), "/home/u/pack"));
	ok("local backslashes normalized", () =>
		eq(resolveSourceRoot({ type: "local", path: "..\\..\\tools\\agent-pack" }, "user", CTX), "/home/u/tools/agent-pack"));
	ok("git user scope", () =>
		eq(
			resolveSourceRoot({ type: "git", host: "h.io", path: "t/repo" }, "user", CTX),
			"/home/u/.pi/agent/git/h.io/t/repo",
		));
	ok("git project scope", () =>
		eq(
			resolveSourceRoot({ type: "git", host: "h.io", path: "t/repo", ref: "main" }, "project", CTX),
			"/w/proj/.pi/git/h.io/t/repo",
		));
	ok("npm user scope (ref/version never in the path)", () =>
		eq(resolveSourceRoot({ type: "npm", name: "@s/pkg" }, "user", CTX), "/home/u/.pi/agent/npm/node_modules/@s/pkg"));
	ok("npm project scope", () =>
		eq(resolveSourceRoot({ type: "npm", name: "pkg" }, "project", CTX), "/w/proj/.pi/npm/node_modules/pkg"));
} else {
	// win32: те же сценарии, но ожидаемые строки в виндовых слэшам не гадаем —
	// проверяем нормализованные forward-slash-формы через replace.
	const f = (p: string) => p.replace(/\\/g, "/");
	ok("local relative -> baseDir по скоупу (user: agentDir, как у pi)", () =>
		eq(f(resolveSourceRoot({ type: "local", path: "../rel/pack" }, "user", CTX)), "/home/u/.pi/rel/pack"));
	ok("local ~ expansion", () =>
		eq(f(resolveSourceRoot({ type: "local", path: "~/pack" }, "user", CTX)), "/home/u/pack"));
	ok("git user scope", () =>
		eq(
			f(resolveSourceRoot({ type: "git", host: "h.io", path: "t/repo" }, "user", CTX)),
			"/home/u/.pi/agent/git/h.io/t/repo",
		));
	ok("git project scope", () =>
		eq(
			f(resolveSourceRoot({ type: "git", host: "h.io", path: "t/repo" }, "project", CTX)),
			"/w/proj/.pi/git/h.io/t/repo",
		));
}

// --- readRegisteredEntries: формы записей и битые файлы
ok("settings: strings, objects, broken and absent files", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "install-guard-settings-"));
	const goodUser = path.join(dir, "user.json");
	fs.writeFileSync(goodUser, JSON.stringify({ packages: ["../a", { source: "https://x.io/g/p.git@r", autoload: false }, 42] }));
	const goodProj = path.join(dir, "proj.json");
	fs.writeFileSync(goodProj, JSON.stringify({ packages: ["C:/proj-pack"] }));
	const broken = path.join(dir, "broken.json");
	fs.writeFileSync(broken, "{ oops");
	const entries = readRegisteredEntries([
		{ file: goodUser, scope: "user" },
		{ file: path.join(dir, "absent.json"), scope: "user" },
		{ file: broken, scope: "project" },
		{ file: goodProj, scope: "project" },
	]);
	eq(entries.length, 3); // строка + объект; 42 и битые/отсутствующие файлы отброшены
	eq(entries[0], { source: "../a", scope: "user" });
	eq(entries[1].source, "https://x.io/g/p.git@r");
	eq(entries.filter((e: RegisteredEntry) => e.scope === "project").map((e: RegisteredEntry) => e.source), ["C:/proj-pack"]);
	fs.rmSync(dir, { recursive: true, force: true });
});

// --- findDuplicateSources: реальные временные каталоги
const PACK_NAME = "abdt-llm-agentpack";
function makePack(parent: string, name: string): string {
	const root = fs.mkdtempSync(path.join(parent, "pack-"));
	fs.writeFileSync(path.join(root, "package.json"), JSON.stringify({ name, version: "0.1.0" }));
	return root;
}

ok("two copies of the same pack are both reported", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "install-guard-dupes-"));
	try {
		const a = makePack(dir, PACK_NAME);
		const b = makePack(dir, PACK_NAME);
		const other = makePack(dir, "some-other-package");
		const entries: RegisteredEntry[] = [
			{ source: a, scope: "user" },
			{ source: b, scope: "user" },
			{ source: other, scope: "user" },
			{ source: path.join(dir, "does-not-exist"), scope: "user" },
		];
		const dupes = findDuplicateSources(entries, a, PACK_NAME, { agentDir: dir, cwd: dir, homeDir: dir });
		assert.strictEqual(dupes.length, 2, `expected 2, got: ${JSON.stringify(dupes)}`);
		assert.ok(!dupes.includes(other), "unrelated pack must not be flagged");
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

ok("same dir registered twice under different spellings", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "install-guard-same-"));
	try {
		const a = makePack(dir, PACK_NAME);
		// та же папка двумя записями: абсолютный путь и относительный от agentDir
		const rel = path.relative(dir, a);
		assert.notStrictEqual(rel, "", "test setup: pack must live under agentDir");
		const entries: RegisteredEntry[] = [
			{ source: a, scope: "user" },
			{ source: rel, scope: "user" },
		];
		const dupes = findDuplicateSources(entries, a, PACK_NAME, { agentDir: dir, cwd: dir, homeDir: dir });
		assert.strictEqual(dupes.length, 2, `expected 2, got: ${JSON.stringify(dupes)}`);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

ok("unique spelling deduped, project scope annotated", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "install-guard-proj-"));
	try {
		const a = makePack(dir, PACK_NAME);
		const b = makePack(dir, PACK_NAME);
		const entries: RegisteredEntry[] = [
			{ source: a, scope: "user" },
			{ source: a, scope: "user" }, // повтор той же записи
			{ source: b, scope: "project" },
		];
		const dupes = findDuplicateSources(entries, a, PACK_NAME, { agentDir: dir, cwd: dir, homeDir: dir }).slice().sort();
		eq(dupes, [a, `${b} (проект)`].slice().sort());
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

ok("single healthy registration reports nothing", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "install-guard-ok-"));
	try {
		const a = makePack(dir, PACK_NAME);
		const dupes = findDuplicateSources(
			[{ source: a, scope: "user" as Scope }],
			a,
			PACK_NAME,
			{ agentDir: dir, cwd: dir, homeDir: dir },
		);
		// одна зарегистрированная копия (мы сами) -> порог «>= 2» не срабатывает
		eq(dupes, [a]);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

ok("readPackName: present and absent", () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), "install-guard-name-"));
	try {
		const a = makePack(dir, "my-pkg");
		eq(readPackName(a), "my-pkg");
		eq(readPackName(path.join(dir, "nope")), undefined);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

console.log(`OK: ${passed} groups passed`);
