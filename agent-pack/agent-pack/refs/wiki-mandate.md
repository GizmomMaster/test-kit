<!-- agent-pack-managed: refs/wiki-mandate.md — глобальный wiki-мандат пака. Kilo-плагин
     инжектит путь ~/.agent-pack/refs/wiki-mandate.md в config.instructions (append-if-absent).
     Правки — в репо пака; файл не генерируется (не canon), доставляется якорем refs. -->
# База знаний — LLM Wiki по MCP (обязательно)

База знаний — корпоративный MCP-сервер `abdt-mcp` (corpus `abdt.llm.wiki`; тула `wiki_*`).
При старте **каждой** задачи, до написания/изменения кода, вызови `wiki_index()`: по
routing-оглавлению определи стандарты, применимые к задаче, и прочитай релевантные страницы
(`topics/` / `entities/` / `concepts/`) через `wiki_read(path)` — путь от корня корпуса,
например `"wiki/topics/architecture.md"`. Текстовый поиск — `wiki_search(query, limit)`,
фильтр по типу/тегам — `wiki_list(type?, tags?)`. Корневые файлы корпуса (index.md,
overview.md, contributing.md) читаются тем же инструментом; актуальная схема формата —
`wiki_read("AGENTS.md")`, vendored-копия — `~/.agent-pack/refs/wiki-schema.md`.
Имена тулов зависят от harness: Kilo — `abdt-mcp_wiki_index`, `abdt-mcp_wiki_read`,
`abdt-mcp_wiki_search`, `abdt-mcp_wiki_list`; pi — `mcp__abdt_mcp__wiki_*`;
Claude Code — `mcp__plugin_agent-pack_abdt-mcp__wiki_*`.
Ссылки внутри index.md — имена страниц БЕЗ префикса, а не пути `wiki_read` — как есть
не передавай. `[wiki.path_not_found]` — не вывод «страницы нет»: возьми канонический путь
из `wiki_search` (он возвращает пути с префиксом) или добавь `wiki/` сам; не нашлось
и поиском — сообщи, что раздел wiki недоступен, и продолжай по AGENTS.md/CLAUDE.md проекта.
Обрезанная выдача wiki_read («Warning: truncated output») — не «страница прочитана»:
в предупреждении указан файл полного вывода — прочитайте его `read` с offset/limit;
точечный добор раздела — `wiki_search`. Не опирайтесь на секцию, которой в выдаче не было.

Стандарты wiki действуют по умолчанию и имеют приоритет над догадками; отклонения —
только на основе фактов из файлов проекта. Пропуск проверки wiki недопустим.

Запись в глобальную wiki — только через git-MR репо `abdt.llm.wiki` (контрибьюторы:
команда `/ingest-source` в клоне `~/.local/share/llm-wiki`, локальный коммит по явному
разрешению человека, push/MR — человек). Проектная wiki (`docs/wiki/`) — файлы репозитория:
`/init-wiki` → `/ingest-pr` → `/lint-wiki`; механический lint —
`bash ~/.agent-pack/refs/wiki-tools/lint-wiki.sh docs/wiki/`.

Если сервер `abdt-mcp` недоступен (нет соединения или `SELF_SIGNED_CERT_IN_CHAIN` — node-рантаймы
не читают хранилище сертификатов Windows: нужен user-level env `NODE_USE_SYSTEM_CA=1`,
node ≥ 22.15/23.8, либо `NODE_EXTRA_CA_CERTS` с PEM Russian Trusted Root CA) — сообщи об этом
в ответе (в т.ч. пользователю в начале работы) и продолжай по AGENTS.md/CLAUDE.md проекта;
при восстановлении доступности сверься с wiki в первой возможности. Файловая система —
канал внесения изменений, не чтения: клон `~/.local/share/llm-wiki/` (репо `abdt.llm.wiki`) —
контрибьюторские правки страниц; проектные wiki — файлы `docs/wiki/` репозитория.
