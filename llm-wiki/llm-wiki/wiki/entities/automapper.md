---
type: entity
title: AutoMapper
description: Библиотека маппинга. Только для поддержки существующего кода. Не расширять без необходимости.
tags: [automapper, mapping, dto]
updated: 2026-07-17
sources:
  - topics/mapping.md
---

# AutoMapper

AutoMapper — библиотека маппинга DTO. В ABDT-проектах используется только для поддержки существующего кода.

## Правила

- Не расширяй использование AutoMapper без явной необходимости
- Не добавляй новые AutoMapper profiles по умолчанию
- Для нового локального маппинга предпочитай ручной маппинг
- Не вводи Mapster в проект, где его раньше не было
- Существующий код на AutoMapper не переписывай без необходимости

См. также: [[entities/mapster]], [[topics/mapping.md]]
