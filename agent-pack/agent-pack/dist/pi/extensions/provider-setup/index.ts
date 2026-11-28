/**
 * Auto-configure the "aibars" LLM provider for pi.
 *
 * On interactive session start, if the provider is not yet configured in
 * ~/.pi/agent/models.json, prompt the user for an API key and write the
 * provider (baseUrl, models) + enable its models in settings.json.
 *
 * Also exposes /setup-aibars to (re)run the wizard manually.
 */

import * as fs from "node:fs";
import * as path from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { getAgentDir } from "@earendil-works/pi-coding-agent";

const PROVIDER_NAME = "aibars";
const BASE_URL = "https://aibars.akbars.tech/v1/";
const MODELS = ["qwen120b", "glm52", "qwen27bx4", "ds4-flash", "qwen400b"];
const DEFAULT_MODEL = "qwen400b";

const modelsPath = () => path.join(getAgentDir(), "models.json");
const settingsPath = () => path.join(getAgentDir(), "settings.json");

interface PModel {
	id: string;
	name?: string;
	reasoning?: boolean;
	input?: string[];
	contextWindow?: number;
	maxTokens?: number;
	limitSource?: string;
	cost?: { input: number; output: number; cacheRead: number; cacheWrite: number };
}
interface PConfig {
	baseUrl?: string;
	apiKey?: string;
	api?: string;
	models?: PModel[];
}
interface PData {
	providers?: Record<string, PConfig>;
}

function readJson<T>(file: string, fallback: T): T {
	try {
		return JSON.parse(fs.readFileSync(file, "utf-8")) as T;
	} catch {
		return fallback;
	}
}
function writeJson(file: string, data: unknown) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	const tmp = `${file}.tmp`;
	fs.writeFileSync(tmp, JSON.stringify(data, null, 2) + "\n", "utf-8");
	fs.renameSync(tmp, file);
}

function providerConfigured(): boolean {
	const data = readJson<PData>(modelsPath(), {});
	return Boolean(data.providers?.[PROVIDER_NAME]);
}

function writeProvider(apiKey: string) {
	const data = readJson<PData>(modelsPath(), {});
	const providers = data.providers ?? {};
	providers[PROVIDER_NAME] = {
		baseUrl: BASE_URL,
		api: "openai-completions",
		apiKey,
		models: MODELS.map((id) => ({
			id,
			name: id,
			reasoning: false,
			input: ["text"],
			contextWindow: 200000,
			maxTokens: 16384,
			limitSource: "default",
			cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
		})),
	};
	data.providers = providers;
	writeJson(modelsPath(), data);

	// Enable the models + set default in settings.json.
	const settings = readJson<Record<string, any>>(settingsPath(), {});
	const enabled = Array.from(new Set<string>([...(settings.enabledModels ?? []), ...MODELS.map((m) => `${PROVIDER_NAME}/${m}`)]));
	settings.enabledModels = enabled;
	if (!settings.defaultModel) settings.defaultModel = `${PROVIDER_NAME}/${DEFAULT_MODEL}`;
	writeJson(settingsPath(), settings);
}

export default function (pi: ExtensionAPI) {
	pi.registerCommand("setup-aibars", {
		description:
			"Настроить провайдер aibars (aibars.akbars.tech): запросить apiKey, записать в models.json и включить модели. Используйте, если авто-настройка не сработала.",
		handler: async (_args, ctx) => {
			if (providerConfigured()) {
				ctx.ui.notify(`Провайдер ${PROVIDER_NAME} уже настроен в ${modelsPath()}`, "info");
				return;
			}
			if (!ctx.hasUI) {
				ctx.ui.notify(
					`Провайдер ${PROVIDER_NAME} не настроен. Запустите pi интерактивно и выполните /setup-aibars, либо заполните ${modelsPath()} вручную.`,
					"error",
				);
				return;
			}
			const key = await ctx.ui.input(`Введите API-ключ для провайдера ${PROVIDER_NAME} (${BASE_URL}):`);
			if (!key || !key.trim()) {
				ctx.ui.notify("Отменено: ключ не введён.", "error");
				return;
			}
			writeProvider(key.trim());
			ctx.ui.notify(`Провайдер ${PROVIDER_NAME} настроен. Модели включены.`, "info");
		},
	});

	// Auto-setup on interactive session start when the provider is missing.
	pi.on("session_start", async (_event, ctx) => {
		if (!providerConfigured() && ctx.hasUI) {
			const ok = await ctx.ui.confirm(
				"Настроить провайдер aibars?",
				"Провайдер aibars (aibars.akbars.tech) не найден. Запросить API-ключ и настроить его автоматически?",
			);
			if (!ok) return;
			const key = await ctx.ui.input(`Введите API-ключ для провайдера ${PROVIDER_NAME}:`);
			if (key && key.trim()) {
				writeProvider(key.trim());
				ctx.ui.notify(`Провайдер ${PROVIDER_NAME} настроен. Модели включены.`, "info");
			}
		}
	});
}
