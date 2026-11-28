/**
 * todo-drift/drift.ts — чистая state-machine дрейфа todo-статусов (без pi-импортов,
 * юнит-тестится standalone: node pi/extensions/todo-drift/drift.test.ts).
 *
 * Контекст: rpiv-todo держит статусы только тогда, когда модель сама их обновляет
 * инструментом `todo`. Известный сбой (upstream juicesharp/rpiv-mono#159): модель
 * батчит обновления в самом конце работы (или просто пропускает последнюю задачу),
 * и на экране «висит» статус уже выполненной задачи. Данные при этом непротиворечивы
 * — обновление просто не зафиксировано. Механика below не трогает данные/оверлей
 * rpiv-todo; она лишь подсказывает модели сверить статусы, когда дрейф стал видимым.
 */

/** Минимум non-todo tool-result'ов после последнего todo-вызова до первого напоминания. */
export const DRIFT_THRESHOLD = 8;
/** Перерыв между напоминаниями в tool-result'ах (в пределах одного run'а). */
export const INJECT_COOLDOWN = 8;
/** Сколько напоминаний максимум за один run пользователя. */
export const MAX_INJECTIONS_PER_RUN = 3;
const MAX_LISTED_TASKS = 5;
const SUBJECT_MAX = 60;

export interface DriftTask {
	id: number;
	subject: string;
	status: string;
}

export interface DriftSnapshot {
	tasks: DriftTask[];
	nextId: number;
}

export interface SessionDrift {
	/** Последний принятый снапшот todo-состояния (details.toolResult). null — todo ещё не видел. */
	snap: DriftSnapshot | null;
	/** Счётчик non-todo tool-result'ов с последнего todo-результата. */
	since: number;
	/** Сколько напоминаний вставлено в текущем run'е пользователя. */
	injectedThisRun: number;
	/** Значение `since` при последней вставке (для cooldown). */
	lastInjectAt: number;
}

export function freshSession(): SessionDrift {
	return { snap: null, since: 0, injectedThisRun: 0, lastInjectAt: Number.NEGATIVE_INFINITY };
}

/** Control-символы из subject'ов (гигиена контекста) + усечение до читаемой длины. */
export function cleanSubject(s: unknown): string {
	const str = String(s ?? "").replace(/[\u0000-\u001f\u007f]/g, " ").trim();
	return str.length > SUBJECT_MAX ? `${str.slice(0, SUBJECT_MAX - 1)}…` : str;
}

/**
 * Распознать и нормализовать details результата `todo` (форма rpiv-todo:
 * `{ tasks: [...], nextId }`). Невалидные формы → null; невалидные элементы списываются.
 */
export function normalizeSnapshot(details: unknown): DriftSnapshot | null {
	if (!details || typeof details !== "object") return null;
	const d = details as Record<string, unknown>;
	if (!Array.isArray(d.tasks) || typeof d.nextId !== "number") return null;
	const tasks: DriftTask[] = [];
	for (const raw of d.tasks) {
		if (!raw || typeof raw !== "object") continue;
		const t = raw as Record<string, unknown>;
		if (typeof t.id !== "number" || typeof t.status !== "string") continue;
		tasks.push({ id: t.id, subject: String(t.subject ?? ""), status: t.status });
	}
	return { tasks, nextId: d.nextId };
}

/** Открытые задачи снапшота: pending + in_progress (completed/deleted закрыты). */
export function openTasks(snap: DriftSnapshot): DriftTask[] {
	return snap.tasks.filter((t) => t.status === "pending" || t.status === "in_progress");
}

/**
 * Пришёл tool-result инструмента todo: перенимаем снапшот (last-write-wins, как replay
 * rpiv-todo) и сбрасываем счётчик дрейфа. true, если снапшот принят.
 */
export function onTodoResult(s: SessionDrift, details: unknown): boolean {
	const snap = normalizeSnapshot(details);
	if (!snap) return false;
	s.snap = snap;
	s.since = 0;
	return true;
}

/**
 * Новый run пользователя (before_agent_start): сбрасываем бюджет напоминаний, а дрейф,
 * начавшийся в прошлом run, сразу снова допустим (без ожидания нового порога) —
 * иначе финальный ответ без tool-вызовов остался бы без напоминания.
 */
export function onRunStart(s: SessionDrift): void {
	s.injectedThisRun = 0;
	s.lastInjectAt = Math.min(s.lastInjectAt, s.since - INJECT_COOLDOWN);
}

/**
 * Доставлен non-todo tool-result. Возвращает текст напоминания для вставки в результат
 * (или undefined, когда напоминать рано/нерезонантно).
 */
export function onToolResult(s: SessionDrift): string | undefined {
	s.since += 1;
	if (!s.snap) return undefined;
	const open = openTasks(s.snap);
	if (open.length === 0) return undefined;
	if (s.since < DRIFT_THRESHOLD) return undefined;
	if (s.since - s.lastInjectAt < INJECT_COOLDOWN) return undefined;
	if (s.injectedThisRun >= MAX_INJECTIONS_PER_RUN) return undefined;
	s.lastInjectAt = s.since;
	s.injectedThisRun += 1;
	return buildReminder(open);
}

/** Текст напоминания (model-facing, короткий и императивный). */
export function buildReminder(open: readonly DriftTask[]): string {
	const lines = open.slice(0, MAX_LISTED_TASKS).map((t) => `  #${t.id} [${t.status}] ${cleanSubject(t.subject)}`);
	if (open.length > MAX_LISTED_TASKS) lines.push(`  … and ${open.length - MAX_LISTED_TASKS} more`);
	return (
		`⚠ Todo drift: ${open.length} task(s) still open while you keep working without updating the todo list:\n` +
		lines.join("\n") +
		"\nUpdate statuses now: mark the active task in_progress before its work and completed IMMEDIATELY when its work is done — do not batch or defer status updates. If the listed work is already finished, record the completions right away."
	);
}
