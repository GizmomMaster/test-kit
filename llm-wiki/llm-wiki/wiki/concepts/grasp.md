---
type: concept
title: GRASP (распределение ответственностей)
description: 9 паттернов GRASP и их роль в Vertical Slice Architecture — Information Expert, Creator, Controller, Coupling/Cohesion, Pure Fabrication, Indirection, Polymorphism, Protected Variations.
tags: [grasp, architecture, vertical-slice, responsibilities, solid, shared-kernel]
updated: 2026-08-19
sources:
  - https://ru.wikipedia.org/wiki/GRASP
  - https://bool.dev/blog/detail/grasp-printsipy
  - https://milanjovanovic.tech/blog/vertical-slice-architecture-dotnet
  - https://nadirbad.dev/vertical-slice-architecture-folder-structure-4-approaches-compared
  - https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f
---

# GRASP и Vertical Slice Architecture

**GRASP** (General Responsibility Assignment Software Patterns) — шаблоны распределения ответственностей между классами в ООП. В отличие от паттернов GoF, это обобщённые подходы и рекомендации, а не готовые структуры. В контексте VSA GRASP помогает решить, *кому внутри вертикального среза* отдать ту или иную ответственность.

> Примеры ниже — на ABDT-нейтральном домене (Invoice, Payment, Account) в стиле шаблона ServiceTemplate: Handle — статический метод с DI через параметры, **без MediatR** (см. [[concepts/vertical-slice]]).

## 9 паттернов GRASP

| # | Паттерн | Суть |
|---|---------|------|
| 1 | **Information Expert** | Логику кладём туда, где живут данные (в агрегат/сущность) |
| 2 | **Creator** | Кто создаёт объект — логичный кандидат: кто агрегирует/хранит/использует его |
| 3 | **Controller** | Точка входа, принимающая запрос и делегирующая эксперту |
| 4 | **Low Coupling** | Минимизация зависимостей между классами |
| 5 | **High Cohesion** | Сфокусированность класса на одной задаче |
| 6 | **Pure Fabrication** | Искусственный класс-сервис, не представляющий доменное понятие |
| 7 | **Indirection** | Посредник между двумя классами (интерфейс/абстракция) |
| 8 | **Polymorphism** | Поведение по типу через абстракцию/интерфейс |
| 9 | **Protected Variations** | Изоляция точек изменения за стабильной абстракцией |

## Совместимость GRASP и VSA

| Паттерн GRASP | В VSA | Применение в ABDT |
|---------------|-------|-------------------|
| **Information Expert** | ✅ Естественный союзник | Логика живёт рядом с данными: `Invoice` сам считает сумму/проверяет состояние внутри среза. Усиливает иммутабельность агрегатов (`{ get; internal set; }` — см. [[topics/coding-standards]]). C# 14 `field` keyword упрощает инкапсуляцию |
| **Creator** | ✅ Рекомендуется | `Invoice` создаёт свои `InvoiceLine`/`Payment`. Создатель и создаваемый объект — в одном срезе |
| **Controller** | ✅ Точка входа в срез | Endpoint — контроллер GRASP. Принимает запрос и делегирует Handle/эксперту внутри среза |
| **High Cohesion** | ✅ Основа VSA | Все классы среза (`ProcessPayment`, `FraudChecker`, `Payment`) сфокусированы на одной задаче |
| **Low Coupling** | ⚠️ Изменённая цель | Связность *внутри* среза максимизируется; *между* срезами минимизируется через интерфейсы/контракты |
| **Pure Fabrication** | ⚠️ Осторожно (ловушка VSA) | Искусственные сервисы (`CurrencyConverter`) допустимы, если вынесены в Shared Kernel. Не превращай их в подобие слоёв |
| **Indirection** | ✅ Инфраструктура срезов | Интерфейсы шлюзов (`IPaymentGateway`), абстракции Shared Kernel для косвенности между endpoint и бизнес-логикой |
| **Polymorphism** | ✅ Внутри среза | Обработка разных типов счетов/документов через единый абстрактный класс внутри среза |
| **Protected Variations** | ✅ Изоляция внешних API | Внешние интеграции прячутся за интерфейсами внутри среза или в Shared Kernel (см. [[topics/adapter]] — Transformation-слой) |

## Пример: срез `ProcessPayment` (статический Handle)

Вся логика — в одной папке фичи. Endpoint и Handle без MediatR, ответы через `TypedResults` (см. [[concepts/typed-results]]).

```csharp
// Feature/Payments/ProcessPayment/ProcessPayment.cs  (Endpoint + Handle)
public static class ProcessPayment
{
    public sealed record Request(Guid FromAccountId, Guid ToAccountId, decimal Amount, string Currency);
    public sealed record Response(Guid TransactionId, string Status);

    public static void Map(IEndpointRouteBuilder app)
    {
        app.MapPost("/payments", async (BankDbContext db, IPaymentGateway gateway,
                ILogger<ProcessPayment> logger, Request req, CancellationToken ct) =>
        {
            // Controller: endpoint делегирует логику внутри среза.
            // Information Expert: BankAccount сам знает, может ли перевести средства.
            var fromAccount = await db.Accounts.FindAsync(req.FromAccountId, ct);
            if (fromAccount is null)
                return TypedResults.NotFound();

            var toAccount = await db.Accounts.FindAsync(req.ToAccountId, ct);

            // High Cohesion: вся логика списания инкапсулирована в BankAccount.
            fromAccount.Withdraw(req.Amount);
            toAccount?.Deposit(req.Amount);

            // Protected Variations: внешняя система через абстракцию (IPaymentGateway).
            var paymentResult = await gateway.ProcessAsync(req.Amount, req.Currency, ct);

            // Creator: BankAccount создаёт Transaction (через Withdraw/Deposit).
            await db.SaveChangesAsync(ct);

            return TypedResults.Ok(new Response(paymentResult.TransactionId, "Completed"));
        });
    }
}
```

> Роль паттернов в срезе: Endpoint = Controller, `BankAccount` = Information Expert + Creator, `IPaymentGateway` = Indirection + Protected Variations, `Withdraw`/`Deposit` = Polymorphism (для разных типов счетов), `BankDbContext`/gateway — через DI в параметры Handle.

## Главная ловушка: преждевременное извлечение

В домене легко заметить дублирование. Например, проверка состояния нужна и в `ProcessPayment`, и в `ChargeFee`, и в `CloseAccount`.

**Ошибка (антипаттерн VSA):** создать общий `AccountStateValidator` в слое `Application.Services`. Это воссоздаёт Service Layer, который VSA стремится уничтожить (см. [[topics/architecture]] — «Не создавай автоматически»). Изменение валидации затронет все срезы.

**Правильный путь:** на первых порах **дублируй код** внутри каждого среза. Когда логика стабилизируется и станет ясно, что это *единое бизнес-правило* (а не совпадение кода), вынеси её в доменную модель (Information Expert) или в Shared Kernel как Value Object (например, `Money`/`Balance`), который будут использовать срезы.

## Практические рекомендации

1. **Начинай с простого (Transaction Script)** — если сложность растёт, рефактори в более сложные паттерны (Domain Model, CQRS) *внутри того же среза*.
2. **Дублируй осознанно** — небольшое дублирование лучше преждевременной абстракции. Дублирование в 3+ местах — сигнал выделить общий код, но через **интерфейсы** в Shared Kernel, а не конкретные классы.
3. **Минимум абстракций** — создавай их только при реальной необходимости (см. [[topics/architecture]] — «Не создавай автоматически»).
4. **Организуй код по функциям, а не по слоям** — `Feature/.../Create/` лучше, чем `Controllers/`, `Services/`, `Repositories/`.
5. **VSA как эволюционный шаг** — начать с вертикальных срезов в монолите, затем каждый срез можно превратить в отдельный микросервис.

См. также: [[concepts/vertical-slice]], [[concepts/entry-pattern]], [[topics/architecture]], [[topics/adapter]], [[topics/coding-standards]]
