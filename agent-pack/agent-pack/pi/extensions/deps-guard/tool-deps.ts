/**
 * Shared tool-dependency scan for the pack extensions: deps-guard's startup
 * warning and atelier-panel's DEPS section read the same source of truth so
 * the two never drift. fs-only PATH scan plus the ~/.dotnet/tools fallback
 * (dotnet global tools may be missing from PATH — jb, roslyn-language-server).
 *
 * Keep the tool list in sync with the human install channels:
 * scripts/setup.ps1 (Test-ToolDeps, winget + dotnet tool) and
 * scripts/setup-linux.sh (ensure_tool_deps, package manager + dotnet tool).
 *
 * Purposes: pwsh/jq/curl — bundled skill scripts; jb — headless Rider
 * inspections (jb-inspect.sh); roslyn-language-server — C# LSP server of
 * pi-lsp (lsp_* tools). jb/roslyn are optional diagnostics-layer deps: the
 * pack degrades gracefully without them, hence the per-tool hints rather
 * than a hard failure.
 */
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

export const TOOL_HINTS_WIN: Record<string, string> = {
	pwsh: "winget install --id Microsoft.PowerShell -e",
	jq: "winget install --id jqlang.jq -e",
	curl: "curl.exe есть в Windows 10+ (C:\\Windows\\System32) — проверьте PATH",
	jb: "dotnet tool install -g JetBrains.ReSharper.GlobalTools",
	"roslyn-language-server": "dotnet tool install -g roslyn-language-server",
};

export const TOOL_HINTS_UNIX: Record<string, string> = {
	jq: "sudo apt-get install -y jq | dnf install jq | brew install jq",
	curl: "sudo apt-get install -y curl | dnf install curl | brew install curl",
	jb: "dotnet tool install -g JetBrains.ReSharper.GlobalTools",
	"roslyn-language-server": "dotnet tool install -g roslyn-language-server",
};

export function findOnPath(tool: string): boolean {
	const isWin = process.platform === "win32";
	const exts = isWin
		? (process.env.PATHEXT ?? ".COM;.EXE;.BAT;.CMD").split(";").map((e) => e.toLowerCase())
		: [""];
	for (const dir of (process.env.PATH ?? "").split(path.delimiter)) {
		if (!dir) continue;
		// Windows-only fallback listing, loaded lazily at most once per dir.
		let listed: string[] | null = null;
		for (const ext of exts) {
			const name = `${tool}${ext}`;
			try {
				if (fs.existsSync(path.join(dir, name))) return true;
			} catch {
				/* unreadable dir — skip */
			}
			// Regular (non-store) installs hit the fast path above; on non-Windows
			// this remains the whole check, behavior unchanged.
			if (!isWin) continue;
			// Special case: console apps installed from the Store (MSIX, e.g.
			// Microsoft.PowerShell 7) appear on PATH as app-execution-alias shims
			// under %LOCALAPPDATA%\Microsoft\WindowsApps. Shells resolve and run
			// those shims fine, but Node's stat raises EACCES on them and
			// existsSync swallows the error -> false negative. An entry that IS
			// listed in the directory yet not stat-able counts as present.
			if (listed === null) {
				try {
					listed = fs.readdirSync(dir).map((n) => n.toLowerCase());
				} catch {
					listed = []; /* unreadable dir — skip */
				}
			}
			if (listed.includes(name)) return true;
		}
	}
	return false;
}

export function dotnetToolPresent(tool: string): boolean {
	const exts = process.platform === "win32" ? [".exe", ".cmd"] : [""];
	const dir = path.join(os.homedir(), ".dotnet", "tools");
	return exts.some((e) => {
		try {
			return fs.existsSync(path.join(dir, tool + e));
		} catch {
			return false;
		}
	});
}

export function requiredTools(isWin = process.platform === "win32"): string[] {
	// pwsh/jq/curl — скрипты скиллов; jb + roslyn-language-server — слой
	// диагностики .NET (jb = headless-инспекции Rider для jb-inspect.sh,
	// roslyn-language-server = C#-сервер pi-lsp для lsp_*-тулов).
	return isWin ? ["pwsh", "jq", "curl", "jb", "roslyn-language-server"] : ["jq", "curl", "jb", "roslyn-language-server"];
}

export interface ToolDepStatus {
	tool: string;
	present: boolean;
	hint: string;
}

export function scanToolDeps(): ToolDepStatus[] {
	const isWin = process.platform === "win32";
	const hints = isWin ? TOOL_HINTS_WIN : TOOL_HINTS_UNIX;
	return requiredTools(isWin).map((t) => ({
		tool: t,
		present: findOnPath(t) || dotnetToolPresent(t),
		hint: hints[t] ?? "",
	}));
}
