/**
 * Agent-picker hotkey resolution (pure — keeps pi-coding-agent imports out
 * of the unit test; see index.ts header for the full story).
 *
 * Preferred: shift+tab (legacy Windows terminals mangle ctrl+shift+letter,
 * ESC[Z survives everywhere). Since pi 0.8x the built-in
 * app.thinking.cycle ("Cycle thinking level") occupies shift+tab by default
 * AND is on pi's reserved-for-conflicts list: while a reserved built-in
 * owns the key, an extension shortcut on it is skipped with a startup
 * "[Extension issues]" warning. pi's built-in defaults are not visible to
 * extensions, so they are modeled by the survey below; user overrides from
 * keybindings.json ARE visible and are scanned in full: the key counts as
 * taken when app.thinking.cycle keeps its shift+tab default OR any other
 * action is bound to shift+tab. Free -> preferred, otherwise fallback alt+n
 * (see PICKER_FALLBACK for the key survey).
 */
export const PICKER_PREFERRED = "shift+tab";
/** Fallback when the built-in still owns shift+tab. Key survey (pi core +
 *  TUI editor + bundled pack extensions):
 *  alt+a — atelier sidebar panel (pi-atelier-sidebar-only),
 *  alt+b/f/d/y/z/arrow keys — pi TUI editor,
 *  alt+p — pi core (app.model.cycleBackward),
 *  alt+q / alt+v — pi core (dequeue message / paste image).
 *  -> alt+n is free, and reads as "next agent". */
export const PICKER_FALLBACK = "alt+n";
export const THINKING_CYCLE_ACTION = "app.thinking.cycle";

export type UserBindings = Record<string, string | string[] | null | undefined>;

// pi's default keys for app.thinking.cycle = [shift+tab] (mirrors KEYBINDINGS
// in @earendil-works/pi-coding-agent; pi defaults are not introspectable from
// extensions, so "no user entry" is modeled directly as "key taken").

function includesShiftTab(entry: unknown): boolean {
	const keys: readonly unknown[] = Array.isArray(entry) ? entry : [entry];
	return keys.some((k) => typeof k === "string" && k.toLowerCase() === PICKER_PREFERRED);
}

/** Pick the picker hotkey given the user's keybindings.json contents.
 *  shift+tab is taken when app.thinking.cycle holds it (user entry or pi
 *  default when there is no entry) OR any other action is bound to it.
 *  Taken -> fallback, free -> preferred. */
export function resolvePickerShortcut(userBindings?: UserBindings): string {
	// User override for app.thinking.cycle replaces its pi default.
	const hasEntry = !!userBindings && THINKING_CYCLE_ACTION in userBindings;
	if (!hasEntry || includesShiftTab(userBindings![THINKING_CYCLE_ACTION])) {
		return PICKER_FALLBACK; // pi default keeps shift+tab for thinking.cycle
	}
	// thinking.cycle moved away: free unless ANY other user binding holds shift+tab.
	for (const [action, entry] of Object.entries(userBindings ?? {})) {
		if (action !== THINKING_CYCLE_ACTION && includesShiftTab(entry)) {
			return PICKER_FALLBACK;
		}
	}
	return PICKER_PREFERRED;
}
