/**
 * Company ASCII logo (figlet small: ab_dgtl) as the pi session header,
 * replacing the built-in one (TUI only). /default-header restores it.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const GREEN = 114; // ANSI 256, Catppuccin Mocha green (#a6e3a1)

// figlet small / ab_dgtl — same art as the sidebar logo panel
const LOGO = [
	"       _         _      _   _",
	"  __ _| |__   __| |__ _| |_| |",
	" / _` | '_ \\ / _` / _` |  _| |",
	" \\__,_|_.__/_\\__,_\\__, |\\__|_|",
	"          |___|   |___/",
];

export default function (pi: ExtensionAPI) {
	pi.on("session_start", async (_event, ctx) => {
		if (ctx.mode !== "tui") return;

		ctx.ui.setHeader((_tui, _theme) => {
			return {
				render(width: number): string[] {
					const maxW = LOGO.reduce((m, l) => Math.max(m, l.length), 0);
					const pad = " ".repeat(Math.max(0, Math.floor((width - maxW) / 2)));
					return LOGO.map((line) => `\x1b[38;5;${GREEN}m${pad}${line}\x1b[0m`);
				},
				invalidate() {},
			};
		});
	});

	pi.registerCommand("default-header", {
		description: "Вернуть встроенный хедер pi",
		handler: async (_args, ctx) => {
			ctx.ui.setHeader(undefined);
			ctx.ui.notify("Встроенный хедер восстановлен", "info");
		},
	});
}
