# Пошаговое развёртывание с нуля

Время развёртывания: **15–20 минут**. Вам понадобятся бесплатный проект **Supabase**, ключ **Google Gemini API**, токен бота от `@BotFather` в **Telegram** и любой **Linux VPS с Docker** (достаточно от 1–2 ГБ RAM).

---

## Шаг 1. Подготовка базы данных в Supabase

1. Создайте новый проект в [Supabase](https://supabase.com/).
2. Откройте **SQL Editor** и последовательно выполните файлы:
   1. [`supabase/migrations/001_init_warehouse_1c_rag_schema.sql`](../supabase/migrations/001_init_warehouse_1c_rag_schema.sql)
   2. [`supabase/migrations/002_secure_rls_auto_enable_permissions.sql`](../supabase/migrations/002_secure_rls_auto_enable_permissions.sql)
   3. [`supabase/migrations/003_add_record_keepalive_ping_rpc.sql`](../supabase/migrations/003_add_record_keepalive_ping_rpc.sql)
   4. [`supabase/seed.sql`](../supabase/seed.sql) — загрузит 25 позиций номенклатуры 1С и 7 корпоративных регламентов `SOP-01`..`SOP-07`.
3. Сохраните из раздела **Project Settings → API**:
   - `Project URL` (`https://<PROJECT_REF>.supabase.co`)
   - `anon` / publishable key (для read-only `health_ping`)
   - `service_role` secret key (для работы бэкенда n8n)

---

## Шаг 2. Настройка сервера и Docker-стека

1. Склонируйте репозиторий на сервер:
   ```bash
   git clone https://github.com/tagaver/ai-procurement-1c-assistant.git
   cd ai-procurement-1c-assistant
   ```
2. Скопируйте `.env.example` в `.env` и заполните значения:
   ```bash
   cp .env.example .env
   chmod 600 .env
   ```
   Обязательно сгенерируйте длинный случайный `TG_WEBHOOK_SECRET` (например, `openssl rand -hex 24`).
3. **(Опционально) Если с VPS нужен egress-прокси до Telegram/Gemini:**
   - Скопируйте `infra/ss-config.example.json` в `infra/ss-config.json`, пропишите свой сервер и пароль, задайте `chmod 600 infra/ss-config.json`.
   - В `.env` укажите `HTTP_PROXY=http://n8n-proxy:8080` и `HTTPS_PROXY=http://n8n-proxy:8080`.
   - Запустите стек с профилем `proxy`:
     ```bash
     docker compose -f infra/docker-compose.yml --profile proxy up -d
     ```
4. **Если прокси не нужен (прямой доступ открыт):**
   ```bash
   docker compose -f infra/docker-compose.yml up -d
   ```

---

## Шаг 3. Публикация HTTPS для веб-интерфейса n8n

Для безопасного входа в редактор n8n поднимите перед ним Reverse Proxy (например, Caddy) с конфигом из [`infra/Caddyfile.example`](../infra/Caddyfile.example).
Ключевой параметр — `flush_interval -1`, чтобы корректно работали потоковые обновления интерфейса (SSE).

---

## Шаг 4. Импорт workflows, привязка Credentials и индексация

Откройте `https://n8n.example.com/`, завершите первичную регистрацию владельца и выполните шаги из инструкции [`n8n/README.md`](../n8n/README.md):
1. Создайте 6 учётных записей (Credentials).
2. Импортируйте 4 сценария из `n8n/workflows/`.
3. Замените `<YOUR_SUPABASE_PROJECT_REF>` и выберите свои Credentials в узлах.
4. Опубликуйте все 4 workflow и запустите `02-index-1c-catalog-and-rag.json`, чтобы посчитать 3072-мерные эмбеддинги для всех 25 товаров и 7 регламентов.

---

## Шаг 5. Проверка работы в Telegram

Напишите вашему боту:
1. `/start` — получите справку по возможностям и командам.
2. `/catalog` — убедитесь, что подтягиваются 25 позиций номенклатуры 1С по 4 категориям.
3. Любой вопрос текстом, например: *«Что делать при пересортице?»* — бот должен ответить со ссылкой на `SOP-02`.
4. Отправьте фото или PDF счёта/УПД/ТОРГ-12 — бот вернёт отчёт со светофором `✅ / ⚠️ / ❌`, результатами аудита (`SOP-03`, `SOP-04`, `SOP-07`), сохранит документ в `parsed_documents` и пришлёт готовый файл `1c_import_<номер>.json`.
5. `/history` — проверьте, что разобранный документ появился в истории.
