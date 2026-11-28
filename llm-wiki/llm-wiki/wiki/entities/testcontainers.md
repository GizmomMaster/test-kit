---
type: entity
title: Testcontainers
description: Docker-контейнеры для интеграционных тестов (PostgreSQL, RabbitMQ, Kafka, Redis).
tags: [testcontainers, testing, docker, integration-tests]
updated: 2026-07-17
sources:
  - topics/testing.md
---

# Testcontainers

Testcontainers — библиотека для запуска Docker-контейнеров в интеграционных тестах. Версия в ABDT: `4.13.0`.

## Поддерживаемые контейнеры

- PostgreSQL, RabbitMQ, Kafka, Redis — через Testcontainers
- Интеграционные тесты требуют Docker
- В CI — обычно в отдельном job'е

## Использование с WebApplicationFactory

Инфраструктура (БД, очереди) создаётся через Testcontainers и инициализируется в `IAsyncLifetime.InitializeAsync()`.

См. также: [[entities/web-application-factory]], [[entities/npgsql]], [[topics/testing.md]]
