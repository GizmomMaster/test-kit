/**
 * Standalone self-test for file-mutation-guard/match.ts. Run: node match.test.ts
 * Exits non-zero on the first failure.
 */
import assert from "node:assert";
import { findFileMutations } from "./match.ts";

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
const hits = (cmd: string): string[] => findFileMutations(cmd).map((h) => `${h.op}:${h.target}`);

// --- positive: in-place edits (the LP-5473 session cases) ---
ok("sed -i single repo file", () =>
	assert.deepStrictEqual(hits("sed -i 's/a/b/' src/Directory.Packages.props"), ["sed -i:src/Directory.Packages.props"]));
ok("compound cd && sed -i && grep (observed 09:27)", () =>
	assert.deepStrictEqual(
		hits("cd /c/Repos/x && sed -i '/<PackageVersion Include=\"J\" \\/d' test/Directory.Packages.props && grep -n J test/Directory.Packages.props"),
		["sed -i:test/Directory.Packages.props"],
	));
ok("sed -i.bak", () => assert.deepStrictEqual(hits("sed -i.bak 's/a/b/' f.md"), ["sed -i:f.md"]));
ok("sed --in-place", () => assert.deepStrictEqual(hits("sed --in-place 's/a/b/' f.md"), ["sed -i:f.md"]));
ok("sed script with | delimiters (quote-aware split)", () =>
	assert.deepStrictEqual(hits("sed -i 's|a|b|g' notes.md"), ["sed -i:notes.md"]));
ok("perl -i -pe", () => assert.deepStrictEqual(hits("perl -i -pe 's/x/y/' README.md"), ["perl -i:README.md"]));
ok("quoted sed script inside single quotes with double quotes", () =>
	assert.deepStrictEqual(hits("sed -i '/<PackageVersion Include=\"X\" \\/d' test/Directory.Packages.props"), ["sed -i:test/Directory.Packages.props"]));

// --- positive: appends (the heredoc-append violation) ---
ok("cat >> repo doc <<EOF with body (observed 09:32)", () =>
	assert.deepStrictEqual(hits("cat >> docs/plans/LP-5473/plan.status.md <<'EOF'\n| 4 | row |\nEOF"), [">>:docs/plans/LP-5473/plan.status.md"]));
ok("plain >> append", () => assert.deepStrictEqual(hits("echo x >> .gitignore"), [">>:.gitignore"]));
ok("2>> fd redirect", () => assert.deepStrictEqual(hits("dotnet build 2>> build.err.log"), [">>:build.err.log"]));
ok(">> quoted target with spaces", () => assert.deepStrictEqual(hits("echo x >> \"docs/my file.md\""), [">>:docs/my file.md"]));
ok("Add-Content -Path", () =>
	assert.deepStrictEqual(hits("Add-Content -Path build/out.txt -Value \"x\""), ["Add-Content:build/out.txt"]));
ok("substitution $(sed -i …)", () => assert.deepStrictEqual(hits("echo $(sed -i 's/a/b/' notes.md)"), ["sed -i:notes.md"]));
ok("python call with >> append is caught by the append rule", () =>
	assert.deepStrictEqual(hits("python x.py >> run.log"), [">>:run.log"]));
ok("dedupe of identical hits", () => assert.deepStrictEqual(hits("echo a >> f.log && echo b >> f.log"), [">>:f.log"]));

// --- negative: allowed script cases (fail-open) ---
ok("batch via explicit 3+ files", () => assert.deepStrictEqual(hits("sed -i 's/a/b/' a.md b.md c.md"), []));
ok("glob target", () => assert.deepStrictEqual(hits("sed -i 's/a/b/' *.md"), []));
ok("xargs batch", () => assert.deepStrictEqual(hits("find . -name '*.csproj' | xargs sed -i 's/a/b/'"), []));
ok("for-loop batch (do segment, not sed word)", () =>
	assert.deepStrictEqual(hits("for f in *.csproj; do sed -i 's/a/b/' \"$f\"; done"), []));
ok("stream transform without -i", () => assert.deepStrictEqual(hits("sed 's/\\x1b//g' /tmp/job.log > /tmp/job_clean.log"), []));
ok("heredoc CREATE of a temp file", () =>
	assert.deepStrictEqual(hits("cat > /tmp/coverlet.runsettings <<'EOF'\n<xml/>\nEOF"), []));
ok("heredoc CREATE via $VAR probe dir", () =>
	assert.deepStrictEqual(hits("cat > \"$PROBE/probe.csproj\" <<'EOF'\n<Project/>\nEOF"), []));
ok("single > redirect is not an append", () => assert.deepStrictEqual(hits("git log > patch.diff"), []));
ok("absolute target", () => assert.deepStrictEqual(hits("sed -i 's/a/b/' /c/Repos/x/f.md"), []));
ok("/tmp target", () => assert.deepStrictEqual(hits("echo x >> /tmp/build.log"), []));
ok("$TEMP target", () => assert.deepStrictEqual(hits("echo x >> $TEMP/build.log"), []));
ok("sed without -i on repo file", () => assert.deepStrictEqual(hits("sed -n '1p' f.md"), []));

// --- negative: lookalikes stay unguarded ---
ok("grep -i sed (sed not the command word)", () => assert.deepStrictEqual(hits("grep -i sed x.md"), []));
ok(">> inside quotes", () => assert.deepStrictEqual(hits("echo \"a >> b\""), []));
ok("arithmetic shift in $(())", () => assert.deepStrictEqual(hits("echo $((a >> 2))"), []));
ok("tee -a (output capture, v1 fail-open)", () => assert.deepStrictEqual(hits("dotnet test 2>&1 | tee -a results.log"), []));
ok("empty command", () => assert.deepStrictEqual(hits("   "), []));
ok("Set-Content/Out-File (create-style, v1 fail-open)", () =>
	assert.deepStrictEqual(hits("Set-Content -Path f.txt -Value x"), []));

console.log(`file-mutation-guard/match: ${passed} checks passed`);
