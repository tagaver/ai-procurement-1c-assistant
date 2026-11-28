# AI-помощник отдела закупок и склада: разбор первички под 1С + RAG-консультант

[![n8n](https://img.shields.io/badge/Orchestration-n8n-EA4B71?logo=n8n&logoColor=white)](https://n8n.io/)
[![Gemini](https://img.shields.io/badge/AI-Gemini%204%20Hydrogen%20%2B%20Embeddings-4285F4?logo=googlegemini&logoColor=white)](https://ai.google.dev/)
[![Supabase](https://img.shields.io/badge/Database-Supabase%20PostgreSQL%2017-3ECF8E?logo=supabase&logoColor=white)](https://supabase.com/)
[![pgvector](https://img.shields.io/badge/Search-pgvector%20%2B%20pg__trgm%20Hybrid-336791?logo=postgresql&logoColor=white)](https://github.com/pgvector/pgvector)
[![Docker](https://img.shields.io/badge/Deploy-Docker%20Compose-2496ED?logo=docker&logoColor=white)](infra/docker-compose.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

> **End-to-end решение для автоматизации закупок, склада и бухгалтерии прямо в Telegram.**
> Бот принимает фото или PDF первичных документов (Счёт, УПД, ТОРГ-12), распознаёт позиции в строгую JSON-схему, сопоставляет их со справочником номенклатуры 1С гибридным поиском, проводит аудит по регламентам и отдаёт готовый файл для импорта в 1С — а на текстовые вопросы отвечает как RAG-консультант со ссылками на корпоративные SOP и коды 1С.

---

## Зачем это бизнесу (за 30 секунд)

| Боль компании | Как решает AI-помощник | Эффект и контроль рисков |
|---|---|---|
| **Ручной перенос счетов и УПД в 1С** (10–25 мин на документ, разные формулировки у поставщиков) | Мультимодальный Vision-парсер извлекает шапку и строки в `Structured Outputs`, а гибридный поиск (`pgvector + pg_trgm`) находит коды 1С | За секунды формирует готовый `1c_import_*.json` и подсвечивает только спорные строки (**Human-in-the-Loop**: `✅ / ⚠️ / ❌`) |
| **Пропущенные ошибки до оплаты** (битый ИНН, не сходится итог, «упаковки» вместо «штук», превышен лимит) | Детерминированный аудит кодом проверяет реквизиты, математику, единицы измерения (`SOP-03`) и лимиты согласования (`SOP-04`) | Исключает «фантазии» нейросети в критичных проверках и фиксирует все разборы в БД для истории |
| **Регламенты никто не читает** (правила приёмки, пересортицы, брака лежат в длинных инструкциях) | Двухконтурный RAG-консультант ищет ответ сразу по базе регламентов (`SOP-01`..`SOP-07`) и номенклатуре 1С | Короткий точный ответ за 3–5 секунд прямо со склада **со ссылкой на конкретный регламент или код 1С** |

---

## Как это выглядит для пользователя в Telegram

<details>
<summary><b>1. Разбор фото/PDF счёта под 1С + автоаудит (нажмите, чтобы раскрыть пример)</b></summary>

```text
📄 Разбор первички для 1С: Счёт на оплату № СК-4821
📅 Дата: 2026-11-28 | 💰 Итого: 48650.00 RUB
🏢 Поставщик: ООО "СтройЭлектроКомплект" (ИНН 7701234567)
📊 Сопоставление 1С: ✅ 2 | ⚠️ 1 | ❌ 0 (ср. 78%)

✅ 1. Каб ВВГнг-LS 3х2,5 плоский ГОСТ — 300 м × 115.5
   → 00-00001001 Кабель силовой ВВГнг(А)-LS 3х2,5 ок(N,PE)-0,66 ГОСТ (89%)
✅ 2. Монтажная пена PRO всесез. 750мл — 20 шт × 450
   → 00-00001014 Пена монтажная полиуретановая профессиональная всесезонная 750 мл (82%)
⚠️ 3. Быстрый монтаж 6*40 потай (коробка) — 5 упак × 1000
   → 00-00001011 Дюбель-гвоздь 6х40 мм с потайной манжетой (нейлон/сталь) (63%)

🔍 Аудит по регламентам:
• Отличие единиц измерения: стр.3: в док. "упак", в 1С "шт" (SOP-03)
• Сумма 30 000–150 000 ₽: по SOP-04 нужна виза финконтролёра и 2 альтернативных КП.
```

Полные примеры: [отчёт в Telegram](docs/examples/sample_telegram_invoice_report.txt) и [выходной файл `1c-ut11-import/v1`](docs/examples/sample_1c_import.json).

</details>

<details>
<summary><b>2. RAG-консультант по регламентам и справочнику 1С (примеры диалогов)</b></summary>

> **Сотрудник:** Что делать кладовщику, если при приёмке приехал другой артикул или не хватает 3 коробок?  
> **Бот:** Остановить приёмку партии, выполнить фотофиксацию этикеток и упаковки, составить акт по форме **ТОРГ-2** в присутствии перевозчика/поставщика и в течение **2 часов** направить скан в отдел закупок. Товар принимается на ответственное хранение без оприходования в 1С до решения поставщика *(SOP-02)*.

> **Сотрудник:** Какая температура хранения у монтажной пены и какой у неё код в 1С?  
> **Бот:** **Пена монтажная профессиональная 750 мл** — код 1С `00-00001014` (`FOAM-PRO-750`, `шт`, НДС 20%). Хранить строго вертикально клапаном вверх при температуре от **+5°C до +25°C**, контроль сроков по принципу **FEFO** *(SOP-05)*.

Больше примеров: [`docs/examples/sample_telegram_rag_dialog.txt`](docs/examples/sample_telegram_rag_dialog.txt).

</details>

Доступные команды бота: `/start`, `/help`, `/catalog` (справочник 1С по 4 категориям), `/history` (последние 5 документов из БД).

---

## Архитектура и потоки данных

### Общая схема системы

```mermaid
flowchart LR
    U["Сотрудник в Telegram"] --> TG["Telegram Bot API"]
    TG -- "Long Polling (getUpdates 25s)" --> POLLER["n8n-tg-poller (Node.js ~23 MiB)"]
    POLLER -- "POST + X-Telegram-Bot-Api-Secret-Token" --> N8N["n8n Orchestrator (35 узлов)"]
    N8N -- "HTTPS (опциональный Egress Proxy)" --> GEM["Google Gemini (4 Hydrogen + Embedding 001)"]
    N8N -- "HTTPS (опциональный Egress Proxy)" --> TG
    N8N -- "Прямой доступ через NO_PROXY" --> SUPA["Supabase (PostgreSQL 17 + pgvector + pg_trgm)"]
```

### Пайплайн разбора первички под 1С (ветка Document / Photo)

```mermaid
flowchart TD
    IN["Webhook (мгновенный 202 Accepted)"] --> GUARD["Anti-bot Guard и Маршрутизатор (Switch)"]
    GUARD --> DL["Скачивание файла + MIME/15MB проверка + Base64"]
    DL --> VIS["Gemini 4 Hydrogen Vision (responseSchema, temp=0.1)"]
    VIS --> EXP["Очистка ИНН/дат и разворачивание позиций"]
    EXP --> EMB["gemini-embedding-001 (вектор 3072d на строку)"]
    EMB --> RPC["Supabase RPC match_nomenclature_1c (exact / 0.65 vec + 0.35 trgm)"]
    RPC --> AUD["Светофор HITL (0.72 / 0.55) + аудит SOP-03/04/07 + JSON 1C"]
    AUD --> SAVE["Сохранение в parsed_documents"]
    SAVE --> OUT["HTML-отчёт + бинарный 1c_import_*.json в Telegram"]
```

---

## Инженерные решения (для техлидов и архитекторов)

Подробный разбор всех компромиссов вынесен в [`docs/architecture.md`](docs/architecture.md), ниже — ключевые моменты:

1. **Детерминированный пайплайн вместо «чёрного ящика» `AI Agent`.** В разборе накладных порядок шагов фиксирован, а проверки ИНН, арифметики, единиц измерения и лимитов (`SOP-04`) обязаны выполняться в 100% случаев — поэтому проверка реализована чистым кодом, а LLM используется строго там, где нужен интеллект (Vision + RAG).
2. **Гибридный поиск по 1С (`exact` + `pgvector` + `pg_trgm`).** Чистые эмбеддинги плохо отличают близкие маркировки (`ВВГнг 3х1.5` vs `3х2.5`). В RPC `match_nomenclature_1c` совмещены: точный матч по коду 1С/артикулу (`1.0`), косинусная близость вектора (`0.65`) и триграммное сходство (`0.35`).
3. **Обход лимита 2000 измерений в `pgvector` HNSW.** Модель `gemini-embedding-001` выдаёт векторы `3072d`, а индекс HNSW для 32-битного `vector` ограничен `2000d`. В миграциях использован expression-индекс по 16-битному **`halfvec(3072)`** (`halfvec_cosine_ops`) — сохранена полная размерность модели и вдвое снижено потребление памяти индексом.
4. **Long Polling sidecar (`~23 MiB RAM`) + мгновенный `202 Accepted`.** Если входящие вебхуки Telegram блокируются на сетевом уровне или сервер закрыт от входящих соединений, встроенный Telegram Trigger не сработает. Лёгкий Node.js-поллер [tg-poller.mjs](infra/tg-poller/tg-poller.mjs) сам забирает обновления с сохранением `offset`, дедупликацией при старте и *exponential backoff*, а n8n сразу отвечает `202 Accepted`, чтобы тяжёлый разбор PDF не вызывал таймаутов и дублей.
5. **Точная сетевая маршрутизация (`NODE_USE_ENV_PROXY=1` + `NO_PROXY`).** В Node.js 26 встроенный `fetch()` игнорирует `HTTPS_PROXY` без `NODE_USE_ENV_PROXY=1`. Трафик к Telegram/Gemini при необходимости идёт через изолированный прокси-профиль, а запросы к `.supabase.co` — напрямую через `NO_PROXY`.
6. **Безопасность БД (0 WARN / 0 ERROR в Supabase Security Advisor).** На всех 4 таблицах включён **RLS** без публичных политик; рабочие RPC доступны только `service_role`; во всех функциях задан `SET search_path = ''`; вебхуки n8n закрыты `Header Auth`.
7. **Устойчивость к сбоям и бюджет ресурсов (`2 GiB RAM` VPS).** `retryOnFail` (`3 × 5с`), ветки `onError: continueErrorOutput` + `executeOnce: true` (одно сообщение при падении пакета строк), авторотация логов, очистка историй n8n (`168 ч`) и автоматический **keep-alive** для Free-тарифа Supabase каждые 6 часов с кольцевым буфером на 100 записей.

---

## Состав системы: workflows и схема БД

### Сценарии n8n (`n8n/workflows/`)

| Файл | Назначение | Узлы | Защита / Надёжность |
|---|---|---|---|
| [`01-telegram-warehouse-ai-bot.json`](n8n/workflows/01-telegram-warehouse-ai-bot.json) | Главный бот: `/start`, `/catalog`, `/history`, разбор фото/PDF под 1С, RAG-консультант | 35 | Header Auth, `202 Accepted`, anti-bot guard, `retryOnFail`, `onError` |
| [`02-index-1c-catalog-and-rag.json`](n8n/workflows/02-index-1c-catalog-and-rag.json) | Векторизация 25 позиций 1С и 7 SOP через `gemini-embedding-001` (~13.3 с) | 7 | Header Auth (`X-Indexer-Secret`), `executeOnce`, `retryOnFail` |
| [`03-supabase-keepalive.json`](n8n/workflows/03-supabase-keepalive.json) | Антисон для Supabase Free Plan: запуск каждые 6 часов (`Europe/Moscow`) | 3 | Кольцевой буфер 100 строк (`service_role`) + read `health_ping` |
| [`04-global-error-handler.json`](n8n/workflows/04-global-error-handler.json) | Централизованный перехват необработанных ошибок (`Error Trigger`) | 2 | Подключён как `errorWorkflow` ко всем рабочим сценариям |

### База данных Supabase (`supabase/migrations/`)

| Объект | Назначение | Индексы и защита |
|---|---|---|
| `public.nomenclature_1c` | Справочник 1С (25 демо-позиций в 4 категориях, код 1С, артикул, НДС, синонимы) | `HNSW halfvec(3072)`, `GIN pg_trgm`, B-tree, RLS enabled |
| `public.rag_documents` | База знаний регламентов (`SOP-01`..`SOP-07`) с JSONB-метаданными | `HNSW halfvec(3072)`, `GIN jsonb_path_ops`, RLS enabled |
| `public.parsed_documents` | История и результаты разборов первички (`items`, `payload_1c`, уверенность) | Индексы по `telegram_chat_id`, `supplier_inn`, `status`, RLS enabled |
| `public.keepalive_pings` | Журнал антисна (максимум 100 строк по кольцевому буферу) | B-tree `pinged_at DESC`, RLS enabled |
| RPC `match_nomenclature_1c`, `match_documents`, `record_keepalive_ping`, `health_ping` | Гибридный поиск, RAG-поиск, кольцевой пинг и health-check | `SECURITY INVOKER`, `SET search_path = ''`, выдача прав только нужным ролям |

---

## Быстрый старт (5 шагов)

> Подробная пошаговая инструкция лежит в [`docs/deployment.md`](docs/deployment.md) и [`n8n/README.md`](n8n/README.md).

1. **Разверните схему БД в Supabase:** выполните по очереди [`001`](supabase/migrations/001_init_warehouse_1c_rag_schema.sql), [`002`](supabase/migrations/002_secure_rls_auto_enable_permissions.sql), [`003`](supabase/migrations/003_add_record_keepalive_ping_rpc.sql) и демо-данные [`seed.sql`](supabase/seed.sql).
2. **Подготовьте конфиг:** скопируйте [`.env.example`](.env.example) в `.env` и заполните токен Telegram-бота, случайный секрет `TG_WEBHOOK_SECRET` и URL вашего Supabase.
3. **Поднимите контейнеры:**
   ```bash
   docker compose -f infra/docker-compose.yml up -d
   # (или добавьте `--profile proxy`, если нужен egress Shadowsocks-прокси)
   ```
4. **Настройте n8n:** создайте 6 Credentials по инструкции [`n8n/README.md`](n8n/README.md), импортируйте и опубликуйте 4 сценария из [`n8n/workflows/`](n8n/workflows/).
5. **Проиндексируйте базу знаний:** запустите `02-index-1c-catalog-and-rag.json` — после заполнения 3072d-эмбеддингов бот сразу готов принимать фото, PDF и вопросы в Telegram.

---

## План развития до промышленного внедрения (Production Roadmap)

- **Контур ИБ и 152-ФЗ:** переключение HTTP-узлов на корпоративные российские API (YandexGPT / GigaChat) или локальный GPU-кластер (**Qwen2.5-VL** + **bge-m3** через vLLM/Ollama) с переносом PostgreSQL в закрытую сеть компании.
- **Прямая интеграция с 1С:** запись проверенных документов в статусе «Черновик» напрямую через стандартный **OData / HTTP-сервис 1С** и регулярная синхронизация справочника номенклатуры.
- **Контроль качества (Evals):** калибровка порогов (`0.72 / 0.55`) по Precision/Recall на размеченном *golden dataset* реальных накладных.
- **Масштабирование:** батчинг эмбеддингов (`batchEmbedContents`), переход n8n на PostgreSQL + **Queue Mode (Redis)**, авторизация сотрудников по белому списку `telegram_chat_id` и отправка алертов из `04-global-error-handler` в админ-чат.
