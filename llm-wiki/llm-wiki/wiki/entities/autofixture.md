---
type: entity
title: AutoFixture
description: Генерация тестовых данных и моков. AutoMoq для автоматического мокирования зависимостей.
tags: [autofixture, testing, test-data, automoq, mocks]
updated: 2026-07-17
sources:
  - topics/testing.md
---

# AutoFixture

AutoFixture — генерация тестовых данных. В ABDT-проектах: `AutoFixture` 4.18.1, `AutoFixture.AutoMoq` 4.18.1, `AutoFixture.Xunit3` 4.19.0.

## Базовый класс для unit-тестов

```csharp
public abstract class BaseUnitTest : IDisposable
{
    protected readonly Mock<ILogger> Logger;
    protected readonly ITestOutputHelper Output;
    protected readonly Fixture Fixture;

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

См. также: [[entities/xunit-v3]], [[topics/testing.md]]
