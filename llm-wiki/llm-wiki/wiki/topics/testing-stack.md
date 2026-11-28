---
type: topic
title: Тесты — стек библиотек, паттерны и производительность
description: Стандартный тестовый стек ABDT (xunit.v3+MTP, Moq, AutoFixture, Testcontainers, WebApplicationFactory), паттерны BaseUnitTest/ApplicationFactory/BaseApiTest, perf-методика BDN/k6
tags: [testing, autofixture, testcontainers, webapplicationfactory, benchmarkdotnet, k6, xunit, mtp]
updated: 2026-11-26
sources:
  - https://antondevtips.com/blog/how-to-make-ai-write-high-quality-code-in-dotnet (Anton Martyniuk, 2026-10-06)
  - https://learn.microsoft.com/en-us/aspnet/core/test/load-tests (Microsoft Learn: ASP.NET Core load/stress testing)
  - https://github.com/PragmaticFlow/NBomber (Confluence: нет; лицензия org — платная, v6.6.0)
  - https://k6.io/ (Grafana k6, OSS)
  - https://kb.akbars.ru/spaces/BACKEND/pages/410246728/Регламент+по+написанию+unit+и+интеграционных+тестов (Confluence: 410246728)
---

# Тесты — стек библиотек, паттерны и производительность

> Детализация [[topics/testing]]: каким стеком тестировать, готовые паттерны инфраструктуры
> тестов и выбор perf-методики. Скоуп и гейты чистоты — на родительской странице.

## Библиотеки

Для тестов, моков и assertion library следуй существующему стеку проекта.

### Распространённые стеки

| Роль | Возможные библиотеки |
|------|---------------------|
| Фреймворк | xUnit v2, xUnit v3 + Microsoft.Testing.Platform, MSTest, NUnit |
| Assertions | FluentAssertions, Assert (встроенный), Shouldly |
| Мокирование | Moq, NSubstitute |
| Генерация данных | AutoFixture + AutoMoq, Bogus |
| Интеграция | WebApplicationFactory (Microsoft.AspNetCore.Mvc.Testing) |
| Контейнеры | Testcontainers |

### Стандартный стек ABDT

Проекты ABDT ServiceTemplate используют следующий стек тестирования:

| Роль | Пакет |
|------|-------|
| Фреймворк | `xunit.v3` + `Microsoft.Testing.Platform` (MTP) |
| Assertions | `Assert` (встроенный xUnit) |
| Мокирование | `Moq` |
| Генерация данных | `AutoFixture` + `AutoFixture.AutoMoq` + `AutoFixture.Xunit3`, `Bogus` |
| Контейнеры | `Testcontainers` (+ `Testcontainers.PostgreSql`/`RabbitMq`/`Kafka`) |
| Интеграция | `Microsoft.AspNetCore.Mvc.Testing` (WebApplicationFactory) |

Версии не фиксируй — используй **последние актуальные** версии пакетов (шаблон централизует их в `test/Directory.Packages.props` с плавающими версиями там, где это допустимо). Уточняй текущие версии по фактическому `Directory.Packages.props` проекта, а не по wiki — версии быстро устаревают.

### Версионные ограничения

- **FluentAssertions** — не поднимай выше `7.x` без явного разрешения (версии `8.x` платные).
- **xUnit v3** — использует Microsoft.Testing.Platform (MTP), не VSTest. Синтаксис фильтров отличается.

Не меняй тестовый стек проекта без явной необходимости.

По Регламенту для утверждений по умолчанию — встроенный `Assert` xUnit: легковесный, без внешних зависимостей. `FluentAssertions` допускается, когда улучшает читаемость проверки сложных условий; не смешивай оба стиля в одном проекте. Моки: Moq или NSubstitute — одна библиотека на весь жизненный цикл продукта (выбор фиксируется на старте).

## Unit-тесты

### Базовый класс для unit-тестов (если используется)

```csharp
public abstract class BaseUnitTest : IDisposable
{
    protected readonly Mock<ILogger> Logger;
    protected readonly ITestOutputHelper Output;
    protected readonly Fixture Fixture; // AutoFixture

    protected BaseUnitTest(ITestOutputHelper output)
    {
        Output = output;
        Logger = new Mock<ILogger>();
        Fixture = new Fixture().Customize(new AutoMoqCustomization());
    }

    public virtual void Dispose()
    {
        Logger.Verify(x => x.Log(It.Is<LogLevel>(l => l >= LogLevel.Warning), ...), Times.Never());
    }
}
```

- AutoFixture + AutoMoq для генерации тестовых данных и моков
- Логгер всегда мокается
- В `Dispose` проверяется отсутствие логов ошибок

## Интеграционные тесты

### WebApplicationFactory паттерн

```csharp
public class ApplicationFactory : WebApplicationFactory<Program>, IAsyncLifetime
{
    private readonly InfrastructureForTest _infrastructure = new();

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.ConfigureServices(services => services.RemoveAll<IHostedService>());
        builder.UseEnvironment("IntegrationTests");
    }

    public async ValueTask InitializeAsync() => await _infrastructure.InitializeAsync();
}

[CollectionDefinition(ApplicationFactory.CollectionName)]
public class ApplicationFactoryCollection : ICollectionFixture<ApplicationFactory> { }
```

Ключевые правила:

- Все `IHostedService` удаляются в тестовой фабрике
- Используется специальный environment (`IntegrationTests`)
- Инфраструктура (БД, очереди) создаётся через Testcontainers

### Testcontainers

- PostgreSQL, RabbitMQ, Kafka, Redis — через Testcontainers
- Интеграционные тесты требуют Docker
- В CI интеграционные тесты обычно в отдельном job'е

## API-тесты: BaseApiTest паттерн

Паттерн HTTP-клиента поверх ApplicationFactory. Интеграционный тест через HTTP — единственный уровень, дающий шагу API-кейса TestRail статус «покрыт» (шкала покрытия и метка кейса — [[topics/testing]]):

```csharp
public class BaseApiTest : IAsyncDisposable
{
    protected readonly HttpClient ApiClient;
    protected readonly IServiceScope Scope;

    public BaseApiTest(ApplicationFactory factory)
    {
        ApiClient = factory.CreateClient();
        Scope = factory.Services.CreateScope();
    }
}
```

## Проверка производительности

Perf-методика выбирается по вопросу; Stopwatch-тест в основной сюите методикой не является:

| Вопрос | Методика |
|--------|----------|
| Достаточно ли быстра реализация; какой подход быстрее; аллокации | BenchmarkDotNet — task-scoped бенчмарк |
| Держит ли сервис SLO (RPS, p95/p99) под конкурентной нагрузкой | Нагрузочный прогон: **k6** (по умолчанию); bombardier — точечный замер; NBomber — только при купленной org-лицензии |
| Защита от регрессий в будущих PR | Постоянная BDN-coverage-сюита отдельным CI-job (сравнение с baseline-артефактом) либо алгоритмический счётчик операций |
| Куда уходит время | Профилирование: `dotnet-trace`, PerfView, BDN + Diagnoser |

- **Stopwatch-гейты в основной тестовой сюите запрещены**: одиночный прогон без прогрева и перцентилей измеряет шум CI-агента, порог привязан к железу — флейм и ложные красные тесты
- **BenchmarkDotNet**: отдельный консольный проект вне `dotnet test`; валидация `--job Dry` → итерации `--job Short` → финал по умолчанию (кейс 15–25 с); `[MemoryDiagnoser]`, `[Params]` на размер входа, инициализация в `[GlobalSetup]`, возвращай результат (иначе DCE), сравнение подходов — `Baseline = true`; отчёт `*-report-github.md` — артефакт-доказательство в changes.md, не постоянный тест (детали — скилл `microbenchmarking`)
- **Нагрузочное (k6)**: сценарий версионируется в репозитории; гоняется отдельным job'ом на release-сборке (не debug); метрики — RPS/латентность-перцентили/доля ошибок; thresholds — pass/fail-критерий CI; вывод в Prometheus/Grafana (стек ABDT Monitoring)
- Легитимный постоянный perf-гейт в сюите — `[Trait("Performance")]` с исключением из дефолтного прогона CI, либо грубая асимптотика (счётчик операций, запас ×10), но не время на Stopwatch

## Связанные страницы

- [[topics/testing]] — скоуп, чистота, структура тестов
- [[entities/autofixture]], [[entities/testcontainers]], [[entities/web-application-factory]], [[entities/xunit-v3]], [[entities/mtp]] — детальные разборы библиотек
- [[concepts/time-provider]] — детерминизм времени в тестах
