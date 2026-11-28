---
type: entity
title: OpenTelemetry .NET
description: Трассировка и метрики. В ABDT — Protoobp.Trace.Bundle, Abdt.Infrastructure.OpenTelemetry.Metrics.
tags: [opentelemetry, tracing, metrics, observability, abdt]
updated: 2026-07-17
sources:
  - topics/abdt.md
---

# OpenTelemetry .NET

OpenTelemetry — распределённая трассировка и метрики. В ABDT-проектах используется через корпоративные пакеты.

## Обязательные пакеты (Quality Gates)

| Пакет | Назначение |
|-------|-----------|
| `Protoobp.Trace.Bundle` | OpenTelemetry трассировка (корпоративный) |
| `Protoobp.Trace` | OpenTelemetry трассировка (библиотека) |
| `Abdt.Infrastructure.OpenTelemetry.Metrics` | Метрики через OpenTelemetry |

**Не удаляй эти пакеты** — они обязательны для CI/CD пайплайна.

## Docker

Корпоративный трейсинг ProtoOBP требует директорию для логов:
```dockerfile
RUN mkdir -p /var/log/protoobp/dotnet && chmod a+rwx /var/log/protoobp/dotnet
```

См. также: [[entities/abdt-packages]], [[topics/abdt.md]]
