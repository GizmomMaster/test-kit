---
type: concept
title: Vertical Slice Architecture
description: Каждая бизнес-фича — самодостаточная вертикаль в своей папке. Endpoint + Handle + DTO + Mapping + Validators.
tags: [architecture, vertical-slice, features, endpoints]
updated: 2026-08-31
sources:
  - topics/architecture.md
---

# Vertical Slice Architecture

Vertical Slice — архитектурный паттерн, где каждая бизнес-фича — самодостаточная «вертикаль» в своей папке.

## Структура фичи

```
Feature/
  Invoice/
    Create/
      Create.cs              <- Endpoint + Handle
      Create.InvoiceRequest.cs <- Request DTO
      Create.Mapping.cs      <- Маппинг
      Create.Validators.cs   <- Валидаторы
```

## Ключевые принципы

- Фича содержит: Endpoint + Handle + Request DTO + Mapping + Validators
- Endpoint обнаруживается автоматически (сканирование сборок через Scrutor)
- Handle — статический метод с DI через параметры (не MediatR)
- Не вводи MediatR, CQRS handlers, request/response abstractions, если проект ранее их не использовал

## Domain Events без MediatR

- События — `record`-типы, наследующие базовый класс
- Обработчики регистрируются через сканирование сборок (keyed DI)
- Dispatcher — кастомный класс, работающий через `IServiceProvider`
- Локальные события диспатчатся ДО SaveChanges, интеграционные — ПОСЛЕ

См. также: [[concepts/entry-pattern]], [[entities/scrutor]], [[concepts/endpoint-base]], [[topics/architecture.md]], [[concepts/story-decomposition]]
