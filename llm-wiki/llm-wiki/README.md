# Работа с LLM Wiki

> Эта инструкция — для **пользователя** (краткий quick-start).
> Для агента (frontmatter, синтез, cross-ссылки) см. `wiki/contributing.md`.
> Точка входа агента — `AGENTS.md`.

LLM Wiki — персистентная база знаний .NET/ABDT-стандартов по паттерну Karpathy.
Знания компилируются один раз и поддерживаются актуальными.
Wiki — общий артефакт для любого LLM-harness.

## Структура

```
llm-wiki/
├── README.md          # этот файл (для пользователя)
├── AGENTS.md          # точка входа для агента (schema, конвенции, workflows)
├── raw/               # файловые источники (опционально; онлайновые читаются на лету)
└── wiki/
    ├── index.md       # routing-файл (агент читает первым)
    ├── log.md         # append-only журнал изменений
    ├── overview.md    # обзор wiki
    ├── contributing.md# техническая инструкция для агента
    ├── topics/        # 24 доменных стандарта
    ├── entities/      # 38 библиотек и инструментов
    └── concepts/      # 22 паттерна и подхода
```

## Установка LLM Wiki

Репозиторий: <https://gitlab.akbars.tech/sharedprojects/abdt.llm.wiki.git>

### Первичная установка

Linux/macOS:

```bash
git clone --branch master https://gitlab.akbars.tech/sharedprojects/abdt.llm.wiki.git ~/.local/share/llm-wiki
```

Windows (PowerShell):

```powershell
git clone --branch master https://gitlab.akbars.tech/sharedprojects/abdt.llm.wiki.git "$env:USERPROFILE\.local\share\llm-wiki"
```

Windows (командная строка, cmd):

```bat
git clone --branch master https://gitlab.akbars.tech/sharedprojects/abdt.llm.wiki.git "%UserProfile%\.local\share\llm-wiki"
```

### Обновление (если уже установлено)

Linux/macOS:

```bash
git -C ~/.local/share/llm-wiki pull
```

Windows (PowerShell):

```powershell
git -C "$env:USERPROFILE\.local\share\llm-wiki" pull
```

Windows (командная строка, cmd):

```bat
git -C "%UserProfile%\.local\share\llm-wiki" pull
```

При первом запуске Claude Code попросит подтвердить внешний `@`-импорт из `~/.local/share/llm-wiki/AGENTS.md` — подтвердите (одноразовое одобрение).

## Когда обновлять данные в wiki?

| Триггер | Что сделать | Пример |
|---------|-------------|--------|
| Новая версия .NET / ABDT-пакета / библиотеки | Обновить соответствующую страницу в `wiki/topics/` или `wiki/entities/` | Вышел .NET 11 — обновить `entities/dotnet.md` и страницы затронутых библиотек (`entities/ef-core.md`) |
| Новая документация или исходники | Ингестировать через `/ingest-source` | Microsoft опубликовали новую документацию по Minimal APIs — `/ingest-source https://learn.microsoft.com/...` |
| PR добавил фичу / endpoint / архитектурное решение | Ингестировать через `/ingest-pr` (проектная wiki) | PR добавил кэширующий слой в заказах — выполнить `/ingest-pr` для репозитория сервиса |
| Нашли неочевидную проблему и workaround | Добавить gotcha-страницу в проектную wiki | Обнаружили deadlock при использовании `async void` в ABDT-обработчиках — создать `gotchas/async-void-deadlock.md` с описанием симптомов и обходным путём |
| Информация устарела | Обновить страницу и дату `updated:` в frontmatter | В `topics/logging.md` описан устаревший синтаксис `Abdt.Logger` — запросить агента: «Обнови страницу `logging.md`, используя актуальную доку `Abdt.Infrastructure.Logger`» |

## Как добавить знания в wiki?

### Автоматически (команды)

```
/ingest-source <путь-к-источнику-или-URL>
```
Читает источник (документация, код, ABDT-исходники), синтезирует знания, создаёт/обновляет страницы, проставляет cross-ссылки, обновляет `index.md` и `log.md`, запускает lint.

```
/ingest-pr
```
Ингестирует изменения из PR в **проектную** wiki (`<repo>/docs/wiki/`).

### Вручную

Попросите агента: «Обнови страницу `wiki/entities/ef-core.md` с учётом EF Core 10». Агент прочтёт источник, обновит контент, frontmatter и `log.md`.

> Источники (raw) не копируются в wiki — агент синтезирует знания и цитирует источник ссылкой (`src/...:NN`, URL). Секреты в wiki **не помещать**.

## Как проверить здоровье wiki?

```
/lint-wiki
```
Проверки: целостность frontmatter, orphan-страницы (без входящих ссылок), code/API drift, пробелы в покрытии, противоречия, устаревшие утверждения, свежесть lint.

## Регулярность обновлений

| Wiki | Ingest | Lint |
|------|--------|------|
| Глобальная (эта) | Квартально + по необходимости | Квартально |
| Проектная (`<repo>/docs/wiki/`) | Каждый PR (`/ingest-pr`) | Еженедельно (`/lint-wiki`) |

## Подробнее

- `wiki/contributing.md` — технический процесс ingest (frontmatter, cross-ссылки, антипаттерны).
- `AGENTS.md` — структура, конвенции, workflows для агента.
- `wiki/index.md` — каталог страниц со ссылками и summaries.
