---
type: entity
title: Coverlet + ReportGenerator (Code Coverage)
description: Измерение покрытия кода тестами — Coverlet (DataCollector, IL-уровень) + ReportGenerator (отчёты); метрики, runsettings, практика CI/CD АБЦТ, исключения кода
tags: [coverlet, reportgenerator, code-coverage, testing, ci-cd, runsettings, quality-gates]
updated: 2026-11-04
sources:
  - https://kb.akbars.ru/spaces/BACKEND/pages/424933489/Code+Coverage+с+Coverlet+и+ReportGenerator+Как+мы+измеряем+качество+тестов (Confluence: 424933489, v36)
  - https://github.com/coverlet-coverage/coverlet
  - https://github.com/danielpalme/ReportGenerator
  - https://gitlab.akbars.tech/cicd/components/unit-test (шаблон job'а unit-test, coverlet.runsettings)
---

# Coverlet + ReportGenerator (Code Coverage)

Пара инструментов для измерения покрытия кода тестами: **Coverlet** — кросс-платформенный
DataCollector (.NET Foundation), фиксирует «сырые» факты выполнения на уровне IL;
**ReportGenerator** — читает Cobertura XML от Coverlet и строит человекочитаемые отчёты.
ReportGenerator сам покрытие не измеряет — без Coverlet у него нет данных, а без ReportGenerator
у Coverlet нет actionable-вывода. Место в тестовом стеке — [[topics/testing]].

## Метрики покрытия

| Метрика | Вопрос | Ценность |
|---------|--------|----------|
| Line | Дошли ли до строки хотя бы раз? | Средняя |
| Branch | Проверены ли все исходы каждого условия? | Высокая |
| Method | Вызвали ли метод вообще? | Низкая (базовая) |

- **Line** — строка выполнена ≥1 раза; ничего не говорит о логике: строка `if` может быть
  «покрыта», даже если ветка `else` не выполнялась никогда.
- **Branch** — все возможные исходы логических условий. Пример: `DiscountService.GetDiscountPercent`
  (premium/regular/else) с единственным тестом премиум-клиента даёт 33% branch coverage,
  хотя line coverage выглядит «зелёным».
- **Method** — вызван ли метод; 100% method coverage при 30% branch — классический признак
  пустых тестов (дёргают метод, не проверяя логику).
- **Асинхронный код** создаёт неочевидные точки ветвления (`useCache && TryGetValue`,
  `IsSuccessStatusCode`); Coverlet корректно отслеживает их на уровне IL-инструкций, включая
  сценарии с прерыванием на `await`.

**Best practice:** в CI/CD опираться в первую очередь на Branch Coverage.

## Золотые правила работы с coverage

- Цель — **70–80%, не 100%** — ориентир качества набора (правило Парето: последние 20% — тривиальный/UI/конфигурационный код); **преграждающий порог CI — Quality Gate: 30% для unit-тестов, растёт со временем** (актуальное значение в конфигурации QG).
- Смотреть на ветки, а не на строки.
- Покрытие — **автоматический порог PR**, а не «посмотреть глазами» (ниже порога для нового кода — merge запрещён).
- Не измерять всё подряд: исключать сгенерированный код, DTO, конфигурации, тестовые сборки.
- Coverage — **индикатор, не самоцель**: метрика отвечает «был ли код выполнен?», но не
  «корректно ли он выполнился?». Полноту утверждений проверяют сами тесты и [[topics/code-review]].

## Как работает Coverlet

Coverlet — DataCollector (не генератор отчётов): подключается к процессу тестов и фиксирует
факты выполнения. Выходные форматы: cobertura, opencover, json, lcov.

**Двухфазная модель:**

1. **Инструментирование (до тестов)** — локализует целевые сборки (критично наличие PDB —
   соответствие IL→строкам) и внедряет код-датчики на sequence points.
2. **Восстановление + отчёт (после тестов)** — возвращает сборки в исходное состояние,
   считывает попадания, генерирует отчёт (по умолчанию JSON).

Ограничения и механика:

- Целевая и тестовая сборки должны быть **разными** — сборку с тестами Coverlet инструментировать не может.
- **Branch coverage считается по IL**: каждая инструкция условного перехода (`brtrue`, `brfalse`,
  `ble`, `beq`, …) — отдельная ветвь; «переход выполнен / не выполнен». Поэтому Coverlet
  находит ветвления, невидимые на уровне строк (тернарники, `&&`/`||`, async).
- Конфигурация — через `.runsettings` (формат, исключения, пороги), см. ниже.

## Конфигурация через coverlet.runsettings

Единый файл в **корне решения**, применяется ко всем проектам (единообразие метрик локально и в CI).
Актуальные настройки брать из шаблона `cicd/components/unit-test` (templates_unit_test), не выдумывать.

```xml
<?xml version='1.0' encoding='utf-8' ?>
<RunSettings>
  <DataCollectionRunSettings>
    <DataCollectors>
      <DataCollector friendlyName='XPlat code coverage'>
        <Configuration>
          <Exclude>[*.Contracts]*,[*.Migrator]*,[*.Migration]*</Exclude>
          <ExcludeByAttribute>Obsolete,GeneratedCodeAttribute,CompilerGeneratedAttribute</ExcludeByAttribute>
          <ExcludeByFile>**/Migrations/*.cs, **/Swagger/*.cs,</ExcludeByFile>
          <SkipAutoProps>true</SkipAutoProps>
        </Configuration>
      </DataCollector>
    </DataCollectors>
  </DataCollectionRunSettings>
</RunSettings>
```

Настраивается: формат выхода, исключение сборок/файлов/атрибутов, включение тестовой сборки,
пороговые значения для строк/ветвей/методов.

> **Governance:** изменение `.runsettings` — через лидера хаба или руководителя ЦК,
> затем задача на SRE. Самовольно правила исключений не менять.

## Как работает ReportGenerator

Установка: `dotnet tool install -g dotnet-reportgenerator-globaltool`. Читает входные файлы
(Cobertura XML), сгенерированные Coverlet.

**Агрегация снизу вверх:** sequence points → методы → классы → namespace/сборки.
Вклад метода в класс — пропорционально строкам (Line) или ветвям (Branch), т.е. взвешенное
усреднение, а не среднее процентов.

Формулы для класса:

- `Line Coverage = Covered lines / Coverable lines × 100%` — Coverable исключает комментарии,
  пустые строки, сигнатуры и прочий неисполняемый код.
- `Branch Coverage = Covered branches / Total branches × 100%` — значения **не пересчитываются**,
  берутся от Coverlet: качество branch-метрики зависит от корректности определения ветвлений на уровне IL.
- `Method Coverage = Covered methods / Total methods` — метод покрыт, если есть ≥1 покрытая строка.

Статусы строк: `NotCoverable` (не может быть покрыта), `NotCovered`, `Covered`,
`PartiallyCovered` (в строке есть ветвления — тернарник, `if` в одну строку — и пройдены не все ветви).

Sequence points ≠ строки: один sequence point может охватывать несколько строк кода;
ReportGenerator сам отображает их на строки исходников.

### Виды вывода в отчёте

| Вид | Что показывает | Нюансы |
|-----|----------------|--------|
| Risk Hotspots | Файлы/классы с максимальным риском: `risk ~ (1 − Branch/100) × CoverableLines` | Не знает критичность кода, зависит от качества данных Coverlet, не различает старый/новый код |
| Таблица по модулям | Обзор по сборкам/проектам; строка Total | Total — агрегация от общих количеств строк/ветвей/методов, **не** среднее процентов модулей |
| Детализированный | Классы/методы/строки: какая ветка/строка не покрыта | Отвечает «что конкретно тестировать» |
| TextSummary | Текстовая сводка для CI и PR-комментариев | На уровне классов показывает **только Line Coverage**; branch — лишь в детализированных форматах |

## Практика АБЦТ: CI/CD

- Отдельная **job** в пайплайне — только тесты + сбор метрик покрытия (параллельность с другими
  этапами, переиспользование отчёта, отдельная вкладка с деталями прогонов). См. шаблон
  `cicd/components/unit-test` в GitLab.
- `coverlet.collector` **не добавляется** в `.csproj` тестовых проектов для CI — подключается
  на уровне команды запуска тестов (`dotnet test --collect:"XPlat Code Coverage"`): без правки
  проектов, без рассинхронизации версий между разработчиками и CI.
- **Критерий «достаточно покрытия»** — общее значение **Branch Coverage всего решения**; если в
  проекте нет ветвлений — Line Coverage (ReportGenerator не выводит Branch-строку, берётся Line
  во избежание ложного падения). Причины: branch объективнее отражает качество тестирования;
  агрегат по решению сглаживает аномалии модулей; сравнивать один общий процент проще;
  fallback на Line защищает от ложного реджекта.

## Локальный запуск

1. **Подключить `coverlet.collector`** в тестовые проекты как NuGet-зависимость (отличие от CI,
   где пакет подключается «на лету»): `PackageVersion` в `Directory.Packages.props` +
   `PackageReference` в props тестового проекта (версия — по фактическому `Directory.Packages.props`
   проекта/шаблона, не фиксировать в wiki).
2. **`coverlet.runsettings`** — взять из актуальных настроек шаблона `templates_unit_test`,
   положить в корень решения.
3. **Команды** из корня решения:

```bash
dotnet tool install -g dotnet-reportgenerator-globaltool

dotnet test --collect:"XPlat Code Coverage" --settings coverlet.runsettings --results-directory .\TestResults

# детальный HTML-отчёт
reportgenerator "-reports:TestResults/**/coverage.cobertura.xml" "-targetdir:CoverageReport\CoverageReportHtml" -reporttypes:Html
# текстовая сводка (то, что публикуется в CI)
reportgenerator "-reports:TestResults/**/coverage.cobertura.xml" "-targetdir:coveragereport\CoverageReportTextSummary" -reporttypes:TextSummary
```

4. Анализировать отчёт до отправки кода в репозиторий — не ждать красного CI.

## Исключение кода из покрытия

| Способ | Когда применять | Механика |
|--------|-----------------|----------|
| Фильтры в `.runsettings` | Централизованно: сборки, namespace, файлы, атрибуты (по маске и напрямую) | Правка через лидера хаба/рукЦК + задача на SRE |
| Уровень проекта (`.csproj`) | Целые проекты: тестовые сборки, примеры, легаси, без бизнес-логики | `<AssemblyAttribute Include="System.Diagnostics.CodeAnalysis.ExcludeFromCodeCoverageAttribute" />` в `ItemGroup` |
| Атрибут `[ExcludeFromCodeCoverage]` | Точечно: тривиальные DTO, конструкторы только для DI, отладка/логирование, global exception handlers | `System.Diagnostics.CodeAnalysis`; применим к классам, методам, свойствам; меняет исходный код |

Атрибут понимают Coverlet, ReportGenerator и большинство .NET-инструментов; типичный пример —
Entry-классы DI-регистрации ([[concepts/entry-pattern]]).

## См. также

[[topics/testing]], [[entities/mtp]], [[entities/xunit-v3]], [[topics/abdt]], [[concepts/entry-pattern]], [[topics/code-review]]
