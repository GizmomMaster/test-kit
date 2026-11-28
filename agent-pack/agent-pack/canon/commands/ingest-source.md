---
description: Ингестировать raw-источник в wiki (код/ADR/URL/документация)
argumentHint: <источник>
allowedTools: [read, grep, glob, edit, write, shell]
---

Прочитай источник и интегрируй знания в wiki.

## Параметры

$1 — путь к источнику (файл, URL, или категория: microsoft-learn, abdt-gitlab, release-notes)

## Шаги

1. **Прочитай источник** (Read / MCP microsoft-learn / навык abdt-gitlab)
2. **Синтезируй знания** — не копируй raw, извлеки определения, правила, грабли, взаимосвязи
3. **Создай/обнови страницу**:
   - Global — запись в клон репо `abdt.llm.wiki` (`~/.local/share/llm-wiki/`; чтение корпуса — только MCP `wiki_read`, не файлы клона): `wiki/topics/<area>.md` или `entities/<name>.md` / `concepts/<name>.md`
   - Project: `docs/wiki/<domain|features|api|decisions|gotchas|modules|dependencies>/<name>.md`
4. **Frontmatter** (обязательно):
   ```yaml
   type: topic | entity | concept | domain | feature | api | decision | gotcha | module | dependency | source
   title: <заголовок>
   description: <однострочное summary>
   tags: [tag1, tag2]
   updated: YYYY-MM-DD
   sources:
     - raw/<category>/source.md
     - src/Path/File.cs:NN
     - https://...
   ```
5. **Cross-ссылки** `[[...]]` — каждая новая страница >=1 входящая ссылка
6. **Обнови index.md** — добавь/скорректируй строку с summary
7. **Допиши log.md**: `## [YYYY-MM-DD] ingest | <source> -> <pages>`
8. **Запусти `/lint-wiki`**

## Конвенции

- Один источник истины (не дублировать сущность)
- Compress, не copy: 100 raw-файлов -> ~15 wiki-страниц
- Цитировать источники в `sources[]` и в тексте
- Без секретов
- Frontmatter обязателен
- Проектная ссылается на глобальную, не дублирует

Подробно — MCP `wiki_read("wiki/contributing.md")` (contributing корпуса `abdt.llm.wiki`)
<!-- BEGIN claude-only -->
Подробно — `~/.agent-pack/refs/wiki-schema.md` (schema формата; актуальная схема корпуса — MCP `wiki_read("wiki/contributing.md")`). Запись в глобальную wiki — работа контрибьютора в клоне репо `abdt.llm.wiki` (локальный коммит по явному разрешению человека, push/MR — человек).
<!-- END claude-only -->
<!-- BEGIN kilo-only -->
Подробно — `~/.agent-pack/refs/wiki-schema.md` (schema формата; актуальная схема корпуса — MCP `wiki_read("wiki/contributing.md")`). Запись в глобальную wiki — работа контрибьютора в клоне репо `abdt.llm.wiki` (локальный коммит по явному разрешению человека, push/MR — человек).
<!-- END kilo-only -->
