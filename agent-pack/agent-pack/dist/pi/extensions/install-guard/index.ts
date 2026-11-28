/**
 * install-guard — предупреждение о двойной регистрации пака в настройках pi.
 *
 * `pi install <локальный путь>` и `pi install <git URL>` фиксируют пак как два
 * разных источника (identity у pi: local:<path> против git:host/path), и обе
 * копии грузятся: вторая целиком падает с ошибками "Tool X conflicts with ..."
 * — все её тулы/флаги теряются, а на старте ползёт стена из ошибок.
 *
 * На каждом session_start расширяние перечитывает settings.json (глобальный
 * ~/.pi/agent и проектный .pi/), резолвит каждый зарегистрированный источник
 * к каталогу и сравнивает с нашим корнем: один realpath под двумя записями или
 * совпадающее имя пакета = двойная установка. Тогда выводится одна понятная
 * подсказка, какой источник убрать (`pi remove "<источник>"`).
 * Расширение не регистрирует ни тулов, ни флагов, так что само конфликтовать
 * не может; в здоровой установке его стоимость — пара чтений settings.json.
 */
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import {
	findDuplicateSources,
	readPackName,
	readRegisteredEntries,
	type ResolveCtx,
} from "./detect.ts";

const moduleDir = path.dirname(fileURLToPath(import.meta.url));

// Works from both layouts: dist (<pack>/dist/pi/extensions/install-guard) and
// source (<pack>/pi/extensions/install-guard). Take the first ancestor holding
// package.json (same rule as deps-guard).
function findPackRoot(): string | undefined {
	const candidates = [
		path.resolve(moduleDir, "..", "..", ".."),
		path.resolve(moduleDir, "..", "..", "..", ".."),
	];
	return candidates.find((d) => fs.existsSync(path.join(d, "package.json")));
}

export default function (pi: ExtensionAPI): void {
	const packRoot = findPackRoot();
	if (!packRoot) return; // copied elsewhere in dev — nothing to guard
	const packName = readPackName(packRoot);
	if (!packName) return;

	pi.on("session_start", (_event, ctx) => {
		const agentDir = path.join(os.homedir(), ".pi", "agent");
		const entries = readRegisteredEntries([
			{ file: path.join(agentDir, "settings.json"), scope: "user" },
			{ file: path.join(process.cwd(), ".pi", "settings.json"), scope: "project" },
		]);
		const duplicates = findDuplicateSources(entries, packRoot, packName, {
			agentDir,
			cwd: process.cwd(),
			homeDir: os.homedir(),
		} satisfies ResolveCtx);
		if (duplicates.length < 2) return; // одна копия — всё корректно

		const bullets = duplicates.map((s) => `   • ${JSON.stringify(s)}`).join("\n");
		const message =
			`⚠️ ${packName} подключён дважды — пакет зарегистрирован под ${duplicates.length} источниками:\n` +
			`${bullets}\n` +
			`Вторая копия не работает (конфликты имён тулов при загрузке расширений). Оставьте один источник: ` +
			`pi remove "<источник>". Для разработки пака оставьте локальный путь, для повседневной работы — git/npm.`;
		try {
			if (ctx.hasUI) ctx.ui.notify(message, "error");
			else console.error(message); // print-mode: stderr, stdout (json) не трогаем
		} catch {
			/* ui may be gone by the time the hook runs */
		}
	});
}
