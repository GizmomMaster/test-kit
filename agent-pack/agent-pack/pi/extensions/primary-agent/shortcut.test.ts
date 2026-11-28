/**
 * Standalone self-test for primary-agent/shortcut.ts. Run: node shortcut.test.ts
 * Exits non-zero on the first failure.
 */
import assert from "node:assert";
import { PICKER_FALLBACK, PICKER_PREFERRED, resolvePickerShortcut } from "./shortcut.ts";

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

ok("constants distinct", () => assert.notStrictEqual(PICKER_PREFERRED, PICKER_FALLBACK));

// No keybindings.json / no entry: pi default keeps app.thinking.cycle on
// shift+tab -> reserved -> fallback.
ok("undefined bindings -> fallback", () => assert.strictEqual(resolvePickerShortcut(undefined), PICKER_FALLBACK));
ok("empty config -> fallback", () => assert.strictEqual(resolvePickerShortcut({}), PICKER_FALLBACK));
ok("unrelated entries -> fallback", () =>
	assert.strictEqual(resolvePickerShortcut({ "tui.editor.undo": "ctrl+y" }), PICKER_FALLBACK));

// User moved the built-in away: shift+tab is free again.
ok("moved to alt+t -> preferred", () =>
	assert.strictEqual(resolvePickerShortcut({ "app.thinking.cycle": "alt+t" }), PICKER_PREFERRED));
ok("moved to array -> preferred", () =>
	assert.strictEqual(resolvePickerShortcut({ "app.thinking.cycle": ["ctrl+shift+x"] }), PICKER_PREFERRED));
ok("explicitly unbound (null) -> preferred", () =>
	assert.strictEqual(resolvePickerShortcut({ "app.thinking.cycle": null }), PICKER_PREFERRED));
ok("empty array (unbound) -> preferred", () =>
	assert.strictEqual(resolvePickerShortcut({ "app.thinking.cycle": [] }), PICKER_PREFERRED));

// Still occupying shift+tab (case-insensitive): stay on fallback.
ok("kept as SHIFT+TAB -> fallback", () =>
	assert.strictEqual(resolvePickerShortcut({ "app.thinking.cycle": "SHIFT+TAB" }), PICKER_FALLBACK));
ok("array containing Shift+Tab -> fallback", () =>
	assert.strictEqual(resolvePickerShortcut({ "app.thinking.cycle": ["other", "Shift+Tab"] }), PICKER_FALLBACK));

// Full scan: shift+tab held by ANY user binding blocks the preferred key,
// not just app.thinking.cycle.
ok("other action on shift+tab, no thinking entry -> fallback", () =>
	assert.strictEqual(resolvePickerShortcut({ "tui.editor.undo": "shift+tab" }), PICKER_FALLBACK));
ok("custom action on shift+tab while thinking.cycle moved away -> fallback", () =>
	assert.strictEqual(
		resolvePickerShortcut({ "app.thinking.cycle": "alt+t", "custom.action": "Shift+Tab" }),
		PICKER_FALLBACK,
	));
ok("moved away + unrelated bindings -> preferred", () =>
	assert.strictEqual(
		resolvePickerShortcut({ "app.thinking.cycle": "alt+t", "tui.editor.undo": "ctrl+y" }),
		PICKER_PREFERRED,
	));

console.log(`OK: ${passed} groups passed`);
