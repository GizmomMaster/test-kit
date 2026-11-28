/**
 * python-guard — one-shot runtime check that Python is actually available.
 *
 * Wiki bans Python (запрет Python-скриптов, topics/overview.md), but the rule
 * is prompt-level and models keep trying `python`/`pip` anyway. On machines
 * without Python every attempt burns a turn on a confusing failure — or, on
 * Windows, on the Microsoft Store app-execution-alias stub sitting on PATH.
 *
 * Mechanics: the FIRST bash/powershell call that invokes a Python interpreter
 * (./match.ts decides) probes the machine ONCE per process — `--version` spawn
 * of the platform candidates, verdict cached for the session. Verdict:
 *
 *   absent  -> the call is blocked with a reason telling the model to stop
 *              trying python/pip/py and what to use instead (PowerShell, Bash,
 *              dotnet/csharp-scripts, Node.js); every later attempt hits the
 *              same cached verdict, no re-probe, no wasted turns;
 *   present -> calls pass through untouched (fail-open: the guard is only
 *              about the missing-interpreter case; the wiki ban stays a
 *              prompt-level rule).
 *
 * The probe is a real spawn, not a fs-only PATH scan: the Windows Store stub
 * python.exe exists on PATH even without Python and would give a false
 * "present". Exit code 0 + a "Python N.N" banner is the only "present"
 * signal; ENOENT, non-zero exit (stub exits 9009), timeout and any other
 * weirdness degrade to "absent" for that candidate. The guard never throws:
 * handler errors fail open (same policy as agent-guard), so a broken probe
 * can not wedge a session. Installing Python mid-session needs /reload or a
 * restart to re-probe — the verdict is cached by design ("один раз").
 */
import { spawn } from "node:child_process";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { findPythonCommands } from "./match.ts";

type Verdict = "present" | "absent";

const PROBE_TIMEOUT_MS = 5000;

/** Probe candidates in first-match-wins order. */
function candidates(): string[] {
	return process.platform === "win32" ? ["python", "python3", "py"] : ["python3", "python"];
}

/** `name --version`: true iff exit 0 and a "Python N.N" banner. Never rejects. */
function probeCandidate(name: string): Promise<boolean> {
	return new Promise((resolve) => {
		let settled = false;
		const settle = (v: boolean): void => {
			if (!settled) {
				settled = true;
				resolve(v);
			}
		};
		let child: ReturnType<typeof spawn>;
		try {
			child = spawn(name, ["--version"], { windowsHide: true, stdio: ["ignore", "pipe", "pipe"] });
		} catch {
			settle(false);
			return;
		}
		const timer = setTimeout(() => {
			try {
				child.kill();
			} catch {
				/* already dead */
			}
			settle(false);
		}, PROBE_TIMEOUT_MS);
		let banner = "";
		child.stdout?.on("data", (d: Buffer) => {
			banner += String(d);
		});
		child.stderr?.on("data", (d: Buffer) => {
			banner += String(d);
		});
		child.on("error", () => {
			clearTimeout(timer);
			settle(false); // ENOENT and friends: candidate is not usable
		});
		child.on("close", (code) => {
			clearTimeout(timer);
			settle(code === 0 && /Python\s+\d/.test(banner));
		});
	});
}

export default function (pi: ExtensionAPI) {
	let verdict: Verdict | null = null; // null = not probed yet
	let probing: Promise<Verdict> | null = null;

	/** Single in-flight probe; the result is cached for the process lifetime. */
	function ensureVerdict(): Promise<Verdict> {
		if (verdict !== null) return Promise.resolve(verdict);
		if (!probing) {
			probing = (async () => {
				for (const name of candidates()) {
					if (await probeCandidate(name)) return "present" as const;
				}
				return "absent" as const;
			})()
				.then((v) => {
					verdict = v;
					return v;
				})
				.finally(() => {
					probing = null;
				});
		}
		return probing;
	}

	pi.on("tool_call", async (event) => {
		try {
			if (event.toolName !== "bash" && event.toolName !== "powershell") return;
			const command = typeof event.input?.command === "string" ? event.input.command : "";
			const hits = command ? findPythonCommands(command) : [];
			if (hits.length === 0) return;
			if ((await ensureVerdict()) === "present") return; // Python есть — не мешаем
			return {
				block: true,
				reason:
					`python-guard: Python на этой машине недоступен (проверено один раз: ${candidates().join("/")} не найдены в PATH) — вызов «${hits.join(", ")}» заблокирован. ` +
					`Повторные python/pip/py-вызовы тоже будут отклонены: не тратьте ходы на ретраи и проверки наличия. ` +
					`Python в этом окружении запрещён (wiki: запрет Python-скриптов) — используйте PowerShell, Bash, dotnet (csharp-scripts) или Node.js.`,
			};
		} catch {
			return; // fail-open: ошибка guard'а не должна ломать сессию
		}
	});
}
