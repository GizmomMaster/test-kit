/**
 * Standalone self-test for python-guard/match.ts. Run: node match.test.ts
 * Exits non-zero on the first failure.
 */
import assert from "node:assert";
import { findPythonCommands } from "./match.ts";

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
const hits = (cmd: string): string[] => findPythonCommands(cmd);

// --- positive: interpreters and pip family ---
ok("python script.py", () => assert.deepStrictEqual(hits("python script.py"), ["python"]));
ok("python3 -V", () => assert.deepStrictEqual(hits("python3 -V"), ["python3"]));
ok("python3.12 -m venv", () => assert.deepStrictEqual(hits("python3.12 -m venv"), ["python3.12"]));
ok("PY -3 script.py (case-insensitive)", () => assert.deepStrictEqual(hits("PY -3 script.py"), ["py"]));
ok("pythonw", () => assert.deepStrictEqual(hits("pythonw script.pyw"), ["pythonw"]));
ok("pip install", () => assert.deepStrictEqual(hits("pip install requests"), ["pip"]));
ok("pip3.12", () => assert.deepStrictEqual(hits("pip3.12 install requests"), ["pip3.12"]));
ok("python -m pip", () => assert.deepStrictEqual(hits("python -m pip install"), ["python"]));

// --- positive: path forms and suffixes ---
ok("python.exe", () => assert.deepStrictEqual(hits("python.exe -V"), ["python"]));
ok("absolute unix path", () => assert.deepStrictEqual(hits("/usr/bin/python3 app.py"), ["python3"]));
ok("quoted windows path with spaces", () =>
	assert.deepStrictEqual(hits('"C:\\Program Files\\Python311\\python.exe" -V'), ["python"]));

// --- positive: env assignments, wrappers, compounds, substitutions ---
ok("VAR=value before interpreter", () =>
	assert.deepStrictEqual(hits("PYTHONPATH=. python x.py"), ["python"]));
ok("sudo / env / exec wrappers", () => {
	assert.deepStrictEqual(hits("sudo python3 x.py"), ["python3"]);
	assert.deepStrictEqual(hits("env python x.py"), ["python"]);
	assert.deepStrictEqual(hits("exec pip install -r req.txt"), ["pip"]);
});
ok("compound with && and pipe", () =>
	assert.deepStrictEqual(hits("dotnet build && python a.py | sort"), ["python"]));
ok("dedupe across segments", () => assert.deepStrictEqual(hits("python a.py && python b.py"), ["python"]));
ok("newline-separated segments", () => assert.deepStrictEqual(hits("dotnet build\npython a.py"), ["python"]));
ok("command substitution $()", () => assert.deepStrictEqual(hits("echo $(python gen.py) | sort"), ["python"]));
ok("backtick substitution", () => assert.deepStrictEqual(hits("echo `python gen.py`"), ["python"]));

// --- negative: lookalikes and availability checks stay unguarded ---
ok("grep python foo.py", () => assert.deepStrictEqual(hits("grep python foo.py"), []));
ok("cat python_notes.md", () => assert.deepStrictEqual(hits("cat python_notes.md"), []));
ok("echo python", () => assert.deepStrictEqual(hits("echo python"), []));
ok("which python / command -v python", () => {
	assert.deepStrictEqual(hits("which python"), []);
	assert.deepStrictEqual(hits("command -v python"), []);
});
ok("dotnet run", () => assert.deepStrictEqual(hits("dotnet run"), []));
ok("uv run (own interpreters — not blocked)", () => assert.deepStrictEqual(hits("uv run python"), []));
ok("./foo.py direct script", () => assert.deepStrictEqual(hits("./foo.py"), []));
ok("empty command", () => assert.deepStrictEqual(hits("   "), []));
ok("assignment only (no command)", () => assert.deepStrictEqual(hits("FOO=bar"), []));

console.log(`python-guard/match: ${passed} checks passed`);
