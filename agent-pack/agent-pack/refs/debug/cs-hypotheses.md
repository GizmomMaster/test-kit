# Типичные ошибки CS — стартовые гипотезы (debug)

Внимание: каталог `refs/` НЕ сканируется Kilo как агенты — файл здесь не является агентом.
Конвенция: ленивые справочники всех агентов хранятся в `refs/<agent>/`.

Стартовые гипотезы для разбора CS-ошибок — НЕ рецепты: каждый совет применяйте только
после подтверждения корневой причины по коду (один и тот же код ошибки даётся разными
причинами: CS0246 — это и missing using, и отсутствие ProjectReference, и не тот TFM).

| Error | Гипотеза | Что проверить |
|-------|----------|---------------|
| CS0234 | Namespace not found | `ProjectReference` в .csproj, имя namespace, целевой TFM |
| CS0246 | Type not found | using-директива, `ProjectReference`, имя типа |
| CS0103 | Name not found | опечатки, using, область видимости |
| CS1061 | Missing member | имя метода/свойства, extension-метод (using его namespace) |
| CS0029 | Type mismatch | приведение типов, подпись, неявные преобразования |
| CS7036 | Missing required parameter | обязательные аргументы конструктора/метода |
| CS0246 (Moq) | Missing Moq package | пакет отсутствует — сообщите Team Lead: установка пакета вне скоупа роли (shell-allowlist — build/test/restore) |
