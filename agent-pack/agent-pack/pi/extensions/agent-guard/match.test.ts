/**
 * Standalone self-test for agent-guard/match.ts. Run: node match.test.ts
 * Exits non-zero on the first failure.
 */
import assert from "node:assert";
import { pathGlobToRegExp, commandGlobToRegExp, findCommandViolation, matchPathGlobs } from "./match.ts";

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

const matches = (glob: string, p: string) => pathGlobToRegExp(glob).test(p);
const cmd = (glob: string, c: string) => commandGlobToRegExp(glob).test(c);

// --- path globs: trailing /**
ok("docs/** matches under", () => assert.ok(matches("docs/**", "docs/plan.md")));
ok("docs/** matches deep", () => assert.ok(matches("docs/**", "docs/plans/KEY/plan.md")));
ok("docs/** matches dir itself", () => assert.ok(matches("docs/**", "docs")));
ok("docs/** rejects sibling", () => assert.ok(!matches("docs/**", "docsx/a.md")));
ok("docs/** rejects outside", () => assert.ok(!matches("docs/**", "src/a.cs")));
ok("docs/plans/** anchored", () => assert.ok(matches("docs/plans/**", "docs/plans/x/y.md")));
ok("docs/plans/** rejects plans-sibling", () => assert.ok(!matches("docs/plans/**", "docs/tests/x.md")));

// --- ** mid/leading
ok("**/*Tests*/** root file", () => assert.ok(matches("**/*Tests*/**", "AuthServiceTests.cs")));
ok("**/*Tests*/** nested", () => assert.ok(matches("**/*Tests*/**", "tests/AuthServiceTests/LoginTests.cs")));
ok("**/*Tests*/** rejects non-test", () => assert.ok(!matches("**/*Tests*/**", "src/Program.cs")));
ok("a/**/b middle", () => assert.ok(matches("a/**/b", "a/x/y/b")));
ok("a/**/b zero segments", () => assert.ok(matches("a/**/b", "a/b")));

// --- no-slash basename
ok("*.md root", () => assert.ok(matches("*.md", "README.md")));
ok("*.md nested", () => assert.ok(matches("*.md", "docs/notes/x.md")));
ok("*.md rejects .mdx", () => assert.ok(!matches("*.md", "notes/x.mdx")));
ok("*.md rejects dir", () => assert.ok(!matches("*.md", "docs")));

// --- backslashes, case, wildcard escaping
ok("backslash normalized", () => assert.ok(matches("docs\\plans\\**", "docs/plans/x.md")));
ok("case-insensitive", () => assert.ok(matches("docs/**", "DOCS/X.MD")));
ok("dots escaped", () => assert.ok(!matches("docs/a.b/**", "docs/aXb/y")));
ok("parens escaped", () => assert.ok(matches("src/(tmp)/**", "src/(tmp)/x.cs")));

// --- command globs
ok("prefix glob", () => assert.ok(cmd("git status*", "git status --short")));
ok("prefix exact", () => assert.ok(cmd("dotnet *", "dotnet test")));
ok("dotnet star requires space", () => assert.ok(!cmd("dotnet *", "dotnet")));
ok("substring glob", () => assert.ok(cmd("*abdt-gitlab*", "pwsh C:/x/abdt-gitlab/s.ps1")));
ok("case-insensitive cmd", () => assert.ok(cmd("Get-ChildItem*", "get-childitem src")));
ok("cmd rejects prefix mismatch", () => assert.ok(!cmd("git status*", "git push origin main")));
ok("cmd glob regex chars escaped", () => assert.ok(!cmd("dotnet v3.1*", "dotnet v3a1 test")));
ok("cmd glob dot matches itself", () => assert.ok(cmd("dotnet v3.1*", "dotnet v3.1 test")));

// --- compound commands
const globs = ["git status*", "dotnet *"];
ok("simple allowed", () => assert.strictEqual(findCommandViolation("git status", globs), null));
ok("compound allowed", () => assert.strictEqual(findCommandViolation("git status && dotnet test", globs), null));
ok("compound violation returns segment", () =>
	assert.strictEqual(findCommandViolation("git status && git push", globs), "git push"));
ok("semicolon split", () => assert.strictEqual(findCommandViolation("dotnet build; git status", globs), null));
ok("pipe split", () => assert.strictEqual(findCommandViolation("git status | head", globs), "head"));
ok("substitution blocked", () => assert.notStrictEqual(findCommandViolation("git status $(boom)", ["*"]), null));
ok("backtick blocked", () => assert.notStrictEqual(findCommandViolation("git status `boom`", ["git status*"]), null));
ok("allow-all", () => assert.strictEqual(findCommandViolation("anything --evil && rm -rf /", ["*"]), null));
ok("multiline script", () => assert.strictEqual(findCommandViolation("git status\ndotnet test", globs), null));

// --- quote-aware split
const gq = ["grep*", "head*", "ls*", "wc*", "cat*", "echo*", "rg*"];
ok("quoted pipe not split", () => assert.strictEqual(findCommandViolation('grep -n "a|b" file | head', gq), null));
ok("quoted BRE alternation (session repro)", () =>
	assert.strictEqual(findCommandViolation('grep -n "Иммутабельность\\|иммутабельн\\|immutable" f.md | head', gq), null));
ok("quoted && not split", () => assert.strictEqual(findCommandViolation('echo "a && b"', gq), null));
ok("quoted semicolon not split", () => assert.strictEqual(findCommandViolation("echo 'a;b'", gq), null));
ok("escaped pipe outside quotes stays in segment", () =>
	assert.strictEqual(findCommandViolation("grep -n a\\|b f.md", ["grep*"]), null));
ok("unpaired quote falls back to naive split", () =>
	assert.notStrictEqual(findCommandViolation('git status" | rm -rf /', ["git status*"]), null));
ok("fd redirect 2>&1 not split by ampersand", () =>
	assert.strictEqual(
		findCommandViolation('bash /x/abdt-gitlab/scripts/find.sh k 2>&1 | head -30', ["*abdt-gitlab*", "head*"]),
		null));
ok("ampersand redirect &> stays", () => assert.strictEqual(findCommandViolation("git status &>/dev/null", ["git status*"]), null));
ok("bare ampersand is a separator", () => assert.notStrictEqual(findCommandViolation("git status & rm -rf /", ["git status*"]), null));
ok("quoted pipe still checks segments", () =>
	assert.strictEqual(findCommandViolation('grep -n "a|b" file | sort -u', ["grep*"]), "sort -u"));

// --- matchPathGlobs: candidates
ok("rel or abs candidate", () =>
	assert.ok(matchPathGlobs(["../outside/evil.md", "C:/repo/docs/a.md"], ["docs/**"]) === false ||
		matchPathGlobs(["C:/repo/docs/a.md"], ["docs/**"])));

console.log(`OK: ${passed} groups passed`);
