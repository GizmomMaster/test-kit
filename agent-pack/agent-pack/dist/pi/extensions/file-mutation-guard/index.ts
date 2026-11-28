/**
 * file-mutation-guard — runtime enforcement of the pack rule
 * «Файлы правь тулами edit/write» for in-place/append mutations of repo files.
 *
 * Wiki/pack context: the rule is prompt-level (AGENTS.md), and models in fast
 * edit-test loops keep reaching for `sed -i`, `>>` appends and heredoc appends
 * "while we're here" inside compound diagnostic bash commands (observed twice
 * in one session: sed -i over test/Directory.Packages.props and a heredoc
 * append to docs/plans/…/plan.status.md, both later reverted via git). The
 * edit/write tools exist precisely to protect encoding, line endings and
 * typography — and they pass editPaths guards, which a script bypasses.
 *
 * Mechanics: ./match.ts (pure, unit-tested) reports in-place/append mutations
 * of repo-relative files — sed/gsed/perl with `-i`/`--in-place`, `>>`
 * redirects, PowerShell `Add-Content`. Deliberate batch forms (xargs, find
 * -exec, for-loops, ≥3 explicit files, globs) and create-style writes
 * (`>`, `tee`, Set-Content, heredoc-create) pass untouched — they are the
 * allowed script cases of the same rule; temp/absolute/var targets fail open.
 *
 * On a hit the call is BLOCKED with a reason that names both legal outs:
 * use the edit/write tool for the single-file change, or read the
 * scripting-file-mutations skill and run the batch mutation standalone.
 * The guard never throws: handler errors fail open (same policy as
 * agent-guard/python-guard), so a broken matcher can not wedge a session.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { findFileMutations } from "./match.ts";

export default function (pi: ExtensionAPI) {
	pi.on("tool_call", async (event) => {
		try {
			if (event.toolName !== "bash" && event.toolName !== "powershell") return;
			const command = typeof event.input?.command === "string" ? event.input.command : "";
			if (!command) return;
			const hits = findFileMutations(command);
			if (hits.length === 0) return;
			const listed = hits.slice(0, 4).map((h) => `${h.op} → ${h.target}`).join("; ");
			const more = hits.length > 4 ? ` (+${hits.length - 4} ещё)` : "";
			return {
				block: true,
				reason:
					`file-mutation-guard: скрипт-мутация файла репозитория заблокирована (${listed}${more}). ` +
					`Правило пака: файлы правьте тулами edit/write — они сохраняют кодировку, концы строк и проходят editPaths-гвард. ` +
					`Одиночную правку или дописку секции сделайте edit'ом (короткий уникальный якорь вместо длинной строки). ` +
					`Скрипт-мутация допустима только как осознанный батч (xargs/цикл, ≥3 файлов) или генерация нового файла — ` +
					`отдельной командой и по методике скилла scripting-file-mutations, прочитанного тулом чтения ДО мутации. ` +
					`Эту же команду не ретраить.`,
			};
		} catch {
			return; // fail-open: ошибка guard'а не должна ломать сессию
		}
	});
}
