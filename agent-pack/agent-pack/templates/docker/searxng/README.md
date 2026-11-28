# SearXNG — локальный бэкенд websearch-тула (docker)

Референс деплоя (без авто-установки): поднимает SearXNG на `127.0.0.1:8888`
и отдаёт JSON-API для тула `websearch` пака (`ABDT_WEBSEARCH_URL`).

## Установка на машину

```bash
mkdir -p ~/searxng && cd ~/searxng
cp <пак>/templates/docker/searxng/{docker-compose.yml,settings.yml.example} .
mv settings.yml.example settings.yml
# в settings.yml впиши свой secret_key (любая случайная строка)
docker compose up -d
curl "http://127.0.0.1:8888/search?q=test&format=json"   # должен вернуть JSON
```

Затем в harness-`.env` (для pi — `~/.pi/agent/.env`):

```
ABDT_WEBSEARCH_URL=http://127.0.0.1:8888/search?format=json
```

Подробнее: `settings.yml.example` (лимитер выключен — API-запросы без браузерных
заголовков), `docker-compose.yml` (наружу смотрит только 127.0.0.1).
