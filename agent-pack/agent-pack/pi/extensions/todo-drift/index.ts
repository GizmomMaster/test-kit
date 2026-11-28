/**
 * todo-drift — защита от застарелых статусов todo (механический nudge модели).
 *
 * Симптом, который лечим: работа выполнена, а в оверлее над редактором и в /todos
 * «зависает» статус последней задачи — модель сделала финальные обновления pачком в
 * конце хода и прописала не все (upstream juicesharp/rpiv-mono#159; фикса в 2.10.x нет).
 * Хранилище rpiv-todo при этом честно отражает состояние — данные протухли, потому что
 * обновление просто не было записано.
 *
 * Механика (логика — ./drift.ts, чистая и тестируемая): по tool-результатам сессии
 * считаем тишину с последнего todo-вызова. Есть открытые задачи + N silent-вызовов →
 * в очередной tool-результат дописываем короткое напоминание сверить статусы
 * (cooldown + потолок на run, чтобы не спамить игнорирующей моделью). Снапшот
 * состояния берём из details самого todo tool-result (last-write-wins) — внешнее
 * хранилище и оверлей не трогаем, только добавляем контекст для модели.
 */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { freshSession, onRunStart, onTodoResult, onToolResult, type SessionDrift } from "./drift.ts";

interface ToolResultEventLike {
	toolName: string;
	isError?: boolean;
	details?: unknown;
	content?: Array<{ type: string; text?: string }>;
}

export default function (pi: ExtensionAPI) {
	const sessions = new Map<string, SessionDrift>();

	const sidOf = (ctx: unknown): string => {
		try {
			return ((ctx as { sessionManager?: { getSessionId?(): string | undefined } })?.sessionManager?.getSessionId?.() ?? "");
		} catch {
			return ""; // stale ctx (race with session disposal) — без bucket, событие пропускаем
		}
	};

	const sessionFor = (sid: string): SessionDrift | undefined => {
		if (!sid) return undefined;
		let s = sessions.get(sid);
		if (!s) {
			s = freshSession();
			sessions.set(sid, s);
		}
		return s;
	};

	pi.on("tool_result", async (event, ctx) => {
		const ev = event as unknown as ToolResultEventLike;
		const s = sessionFor(sidOf(ctx));
		if (!s) return;
		if (ev.toolName === "todo") {
			onTodoResult(s, ev.details);
			return;
		}
		const reminder = onToolResult(s);
		if (!reminder) return;
		const base = Array.isArray(ev.content) ? ev.content : [];
		return { content: [...base, { type: "text" as const, text: reminder }] };
	});

	// Новый run пользователя: сброс бюджета напоминаний (см. onRunStart).
	pi.on("before_agent_start", async (_event, ctx) => {
		const s = sessionFor(sidOf(ctx));
		if (s) onRunStart(s);
	});

	// Гигиена памяти: слот живёт столько, сколько сессия.
	pi.on("session_shutdown", async (_event, ctx) => {
		const sid = sidOf(ctx);
		if (sid) sessions.delete(sid);
	});
}
