---
type: entity
title: RateLimiting — конфигурация, лимиты и ключи Redis
description: Детализация Abdt.Infrastructure.RateLimiting — атрибут [RateLimit], LimitType/LimitInterval/BlockInterval, LimitResult, композитный ключ и binders, general-лимиты, полная конфигурация, форматы ключей Redis, извлечение IP.
tags: [abdt, rate-limiting, redis, configuration, lua, sliding-window, binders]
updated: 2026-11-04
sources:
  - src/Abdt.Infrastructure.RateLimiting/Binding/RequestCompositeBinder.cs
  - src/Abdt.Infrastructure.RateLimiting/Utils/IpExtractor.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Contracts/RateLimitAttribute.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Contracts/RateLimitingSettings.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Contracts/LimitType.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Contracts/LimitInterval.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Contracts/BlockInterval.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Core/RedisStore.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Core/RateLimiter.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Core/RateLimiterManager.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Core/RateLimitingRedisConnection.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/Core/IRateLimitingRedisConnection.cs
  - src/Abdt.Infrastructure.RateLimiting.Core/RateLimitingConst.cs
---

# RateLimiting — конфигурация, лимиты и ключи Redis

> Детализация [[entities/abdt-rate-limiting]]: контракт бизнес-лимитов (`[RateLimit]` и enum-ы),
> общие лимиты DDoS-защиты, полная конфигурация, форматы ключей Redis и извлечение IP.
> Архитектура, подключение, грабли — на родительской странице.

## Бизнес-лимиты

### RateLimitAttribute

```csharp
[AttributeUsage(AttributeTargets.Method | AttributeTargets.Class, AllowMultiple = true)]
public class RateLimitAttribute : Attribute, IRateLimit
{
    public string EndpointKey { get; }      // ключ эндпоинта (URL)
    public long Value { get; }              // лимит
    public LimitInterval Interval { get; }  // интервал
    public BlockInterval Block { get; }     // блокировка после превышения
    public LimitType LimitType { get; }     // тип (алгоритм ключа)
    public int Order { get; }               // порядок применения
    public string[] ModelPropertyKeys { get; } // ключи из route/query/form/body
    public bool IsPrivateKeys { get; }      // хэшировать SHA256
}
```

**Валидация**: `value > 0`, `interval != None` (защита от деления на ноль).

### Примеры

```csharp
// MVC
[HttpPost]
[Route("ProtectedEndpoint")]
[RateLimit(endpointKey: "test/ProtectedEndpoint", value: 5, interval: LimitInterval.InMinute,
    block: BlockInterval.OnHour, limitType: LimitType.ByKey)]
public IActionResult ProtectedEndpoint() => Ok("Ok");

// Отключение всех лимитов эндпоинта
[DisableRateLimit]
public IActionResult OpenEndpoint() => Ok("Ok");

// Minimal API
endpoints.MapPost("/api/echo", () => "Ok")
    .WithMetadata(new RateLimitAttribute("api/echo", 5, LimitInterval.InMinute,
        BlockInterval.OnHour, LimitType.ByKey));
```

### LimitType (алгоритм формирования ключа)

| Значение | Описание |
|----------|----------|
| `ByKey` | Лимит по ключу эндпоинта + композитному ключу модели |
| `ByKeySession` | + сессия (Authorization/SessionToken/Session) |
| `ByKeyIp` | + IP клиента |
| `ByKeyIpUserAgent` | + IP + User-Agent (MD5-хэш) |

Определяет, какой из `LimitPolicy.*Limit` заполняется в `CreateLimitPolicy` (остальные — `null`, связка не проверяется).

### LimitInterval (секунды)

`None=0`, `InSecond=1`, `In5Seconds=5`, `In10Seconds=10`, `In15Seconds=15`, `In30Seconds=30`, `InMinute=60`, `InFiveMinutes=300`, `InTenMinutes=600`, `InHalfHour=1800`, `InHour=3600`, `InTwoHours=7200`, `InThreeHours=10800`, `InFiveHours=18000`, `InSevenHours=25200`, `InDay=86400`.

### BlockInterval (секунды)

`None=0`, `OnMinute=60`, `OnTenMinute=600`, `OnHalfHour=1800`, `OnHour=3600`, `OnThreeHour=10800`, `OnDay=86400`, `OnWeek=604800`, `OnTwoWeeks=1209600`, `OnMonth=2678400`.

### LimitResult

| Значение | Описание |
|----------|----------|
| `Allowed` | Запрос разрешён |
| `TooManyHitsOnKey` | Превышен лимит по ключу |
| `TooManyHitsOnKeyFromSession` | Превышен лимит по ключу+сессии |
| `TooManyHitsOnKeyFromIp` | Превышен лимит по ключу+IP |
| `TooManyHitsOnKeyFromIpUserAgent` | Превышен лимит по ключу+IP+UA |
| `BlacklistedKey` | Ключ в чёрном списке |
| `BlacklistedIp` | IP в чёрном списке |

Порядок проверки связок в `RateLimiterManager.EvaluatePolicy`: Session -> Ip -> IpUserAgent -> Key (первое превышение определяет `LimitResult`). При наличии `BlockTime` превышение фиксирует ключ в blacklist.

### Композитный ключ

`RequestCompositeBinder.ExtractCompositeKey` проходит по binder-ам, ищет значения по `ModelPropertyKeys`:

| Binder | Источник |
|--------|----------|
| `FormBinder` | Form-данные |
| `RouteBinder` | Route-значения |
| `QueryBinder` | Query-string |
| `JsonBodyBinder` | JSON-тело (System.Text.Json) |
| `XmlBodyBinder` | XML-тело (System.Xml) |

- При `IsPrivateKeys=true` значения хэшируются SHA256 (`MiscHelper.GetSha256Hash`).
- Тело читается с `EnableBuffering()` и **кэшируется в `HttpContext.Items`** (ключ `__RateLimiting_CachedRequestBody` — одно чтение на запрос при нескольких body-лимитах).
- Компоненты объединяются через `#`.

> **Два разных хэша.** Приватные ключи модели — SHA256 в `RequestCompositeBinder`. User-Agent-сегмент ключа в `RedisStore` — **MD5** (`Md5Hash`). Не путайте: разные алгоритмы в разных слоях.

## General-лимиты (DDoS-защита)

### Конфигурация

```json
"App": {
  "RateLimiting": {
    "ClientAppUniqueName": "MyApp",
    "RedisConnection": "localhost:6379",
    "GeneralRules": [ { "Limit": 1000, "Interval": "InMinute" } ],
    "GeneralPartitionBy": "Ip",
    "GeneralMode": "All"
  }
}
```

| Поле | Описание | Значение по умолчанию |
|------|----------|----------------------|
| `GeneralRules` | Правила general-лимитов (применяется первое активное) | `[]` |
| `GeneralPartitionBy` | Тип разделителя: `Ip` или `ClientId` | `Ip` |
| `GeneralMode` | Режим: `All` (все запросы) или `OptIn` (только с `[EnableGeneralRateLimit]`) | `All` |
| `QuotaExceededMessage` | Сообщение при 429 | `"Too many requests"` |

### RedisGeneralRateLimiter

Stateless-наследник `System.Threading.RateLimiting.RateLimiter`:
- Создаётся на каждый запрос (нет in-process кэширования -> нет memory leak).
- Счётчики в Redis через Lua-скрипт (тот же sliding-window two-bucket).
- `AcquireAsync(permitCount: 1)` -> `RateLimitLease`.
- Fail-open при ошибке Redis.

## Конфигурация (полная)

```json
"App": {
  "RateLimiting": {
    "ClientAppUniqueName": "MyApp",
    "RedisConnection": "localhost:6379",
    "RateLimitingEnabled": true,
    "IgnoreEmptyKeys": false,
    "ApiResponseError": false,
    "BalancerRealIpHeader": "X-Real-IP",
    "BalancerForwardedForHeader": "X-Forwarded-For",
    "ClientIdHeader": "Authorization",
    "IpWhitelist": [],
    "PrivateIpList": [ "10." ],
    "QuotaExceededMessage": "Too many requests",
    "GeneralRules": [ { "Limit": 1000, "Interval": "InMinute" } ],
    "GeneralPartitionBy": "Ip",
    "GeneralMode": "All"
  }
}
```

| Поле | Описание | Значение по умолчанию |
|------|----------|----------------------|
| `ClientAppUniqueName` | Уникальное имя приложения (**обязательно**) | — |
| `RedisConnection` | Строка подключения Redis (**обязательно**) | — |
| `RateLimitingEnabled` | Включение бизнес-лимитов | `true` |
| `IgnoreEmptyKeys` | Пропускать лимиты с пустым композитным ключом | `false` |
| `ApiResponseError` | JSON-ответ при 429 (иначе plain text) | `false` |
| `BalancerRealIpHeader` | Заголовок реального IP | `X-Real-IP` |
| `BalancerForwardedForHeader` | Заголовок цепочки перенаправлений | `X-Forwarded-For` |
| `ClientIdHeader` | Заголовок идентификатора клиента | `Authorization` |
| `IpWhitelist` | IP-адреса, пропускаемые без проверки | `[]` |
| `PrivateIpList` | Префиксы приватных IP | `["10."]` |

### Извлечение IP

`IpExtractor.GetClientIp`:
1. `X-Forwarded-For` — первый IP; если приватный (по `PrivateIpList`) — fallback.
2. `X-Real-IP`.
3. `Constants.UnknownIp` (`0.0.0.0`).

Whitelist: точное + префиксное сравнение.

## Ключи Redis и алгоритм счётчиков

### Форматы ключей

| Тип | Формат ключа |
|-----|-------------|
| Business-счётчик | `rl:{ClientAppUniqueName}:key:{endpointKey}#{modelCompositeKey}:{windowId}` (+ сегменты `ip:`/`session:`/`useragent:`) |
| Business-blacklist | `rlbl:{ClientAppUniqueName}:key:{...}` |
| IP-blacklist | `rlblip:{ip}` |
| General-счётчик | `rl:general:{ClientAppUniqueName}:{partitionType}:{partitionKey}:{windowId}` |

Компоненты ключей санитизируются (`:`/`#`/`\0` -> `_`) для предотвращения коллизий (IPv6, токены).

### Sliding-Window (Two-Bucket) — Lua-скрипт

Атомарные счётчики через Redis Lua-скрипты (`ScriptEvaluateAsync`, один round-trip):

```lua
local current = redis.call('INCRBY', @currentKey, @incrementValue)
if tonumber(current) == tonumber(@incrementValue) then
    redis.call('EXPIRE', @currentKey, @ttlSeconds)
end
local prev = redis.call('GET', @prevKey)
return {current, prev}
```

- `windowId = floor(now.Ticks / interval.Ticks)` — текущее окно, `windowId-1` — предыдущее.
- `slidingCount = currentCount + prevCount * (1 - (now % interval) / interval)` — взвешенное приближение.
- TTL = `interval * 2` — протухание обоих окон.
- Атомарность `INCRBY` исключает race (в отличие от неатомарного read-modify-write через `IDistributedCache`).
- **Fail-open**: при ошибке Redis или некорректном интервале — запрос пропускается.

## Связанные страницы

- [[entities/abdt-rate-limiting]] — обзор, архитектура, подключение, грабли, история версий
- [[entities/abdt-caching]] — Redis-инфраструктура
