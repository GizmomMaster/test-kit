---
type: topic
title: Маппинг
description: Ручной маппинг, Mapster, AutoMapper — приоритеты и конвенции
tags: [mapping, mapster, automapper, extension-methods]
updated: 2026-07-17
sources: []
---

# 03 — Маппинг

Для нового кода предпочитай ручной маппинг.

## Приоритет

1. ручной маппинг
2. Mapster - только если он уже используется в проекте
3. AutoMapper - только для поддержки существующего участка кода

## Ручной маппинг через extension-методы

Если проект использует ручной маппинг, предпочитай extension-методы на DTO:

```csharp
internal static class CreateMappingExtensions
{
    public static Invoice ToInvoice(this CreateInvoiceRequest request)
    {
        var invoice = Invoice.Create(request.OwnerUuid, request.Name, request.FullAmount);
        foreach (var item in request.Items)
        {
            invoice.AddItem(item.Name, new Quantity(item.Quantity.Value, item.Quantity.Measure), item.ItemAmount);
        }
        return invoice;
    }
}
```

Правила:
- `internal static class` с suffix `MappingExtensions`
- Extension-метод на Request DTO: `ToDomainEntity()`
- Вызов factory-методов агрегата (`Aggregate.Create(...)`)
- Маппинг вложенных объектов — вручную, через конструкторы / factory-методы

## Если в проекте есть AutoMapper

- не расширяй его использование без явной необходимости
- не добавляй новые AutoMapper profiles по умолчанию
- для нового локального маппинга предпочитай ручной маппинг
- не вводи Mapster в проект, где его раньше не было, без явного запроса

Существующий код на AutoMapper не переписывай без необходимости.

