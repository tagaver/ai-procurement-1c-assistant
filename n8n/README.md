# Настройка workflows и Credentials в n8n

В папке `n8n/workflows/` лежат 4 готовых экспорта в порядке зависимости:

| Файл | Назначение | Узлы |
|---|---|---|
| `04-global-error-handler.json` | Глобальный перехватчик ошибок (`Error Trigger`) | 2 |
| `03-supabase-keepalive.json` | Антисон для Free-тарифа Supabase (раз в 6 часов) | 3 |
| `02-index-1c-catalog-and-rag.json` | Векторизация справочника 1С (25 SKU) и SOP (7 док.) через `gemini-embedding-001` | 7 |
| `01-telegram-warehouse-ai-bot.json` | Основной Telegram AI-бот (разбор первички под 1С + RAG-консультант) | 35 |

---

## Шаг 1. Создайте Credentials в интерфейсе n8n

Перед импортом откройте **Credentials → Add credential** и создайте 6 учётных записей (точные типы обязательны):

1. **Telegram API** (`telegramApi`)
   - Рекомендуемое имя: `Telegram Bot (Warehouse AI)`
   - **Access Token**: токен бота от `@BotFather` (тот же, что в `TG_BOT_TOKEN`).
2. **Google Gemini (PaLM) API** (`googlePalmApi`)
   - Рекомендуемое имя: `Google Gemini (Hydrogen / Embeddings)`
   - **API Key**: ключ Google Gemini API.
3. **Supabase** (`supabaseApi`)
   - Рекомендуемое имя: `Supabase account`
   - **Host**: `https://<YOUR_SUPABASE_PROJECT_REF>.supabase.co`
   - **Service Role Secret**: `service_role` ключ вашего проекта Supabase (нужен для работы в обход RLS и вызова защищённых RPC).
4. **Header Auth** (`httpHeaderAuth`) — для чтения `health_ping()`
   - Рекомендуемое имя: `Supabase Publishable Key (Keep-Alive)`
   - **Name**: `apikey`
   - **Value**: публичный `anon` / publishable ключ Supabase.
5. **Header Auth** (`httpHeaderAuth`) — защита входящего вебхука от поллера
   - Рекомендуемое имя: `Telegram Poller Webhook Secret`
   - **Name**: `X-Telegram-Bot-Api-Secret-Token`
   - **Value**: то же значение, что в переменной `TG_WEBHOOK_SECRET` из `.env`.
6. **Header Auth** (`httpHeaderAuth`) — защита вебхука индексации
   - Рекомендуемое имя: `Internal Indexer Webhook Secret`
   - **Name**: `X-Indexer-Secret`
   - **Value**: сгенерированный случайный секрет.

---

## Шаг 2. Импортируйте workflows и подставьте свой Project Ref

1. Во всех трёх JSON (`01`, `02`, `03`) замените плейсхолдер `<YOUR_SUPABASE_PROJECT_REF>` на реальный reference вашего проекта Supabase (либо вручную в URL HTTP-узлов после импорта).
2. Сначала импортируйте и **опубликуйте (`Publish`)** `04-global-error-handler.json`. Скопируйте его ID из URL редактора n8n (например, `/workflow/<ERROR_WORKFLOW_ID>`).
3. Импортируйте `03`, `02` и `01`:
   - В каждом узле, требующем аутентификацию, выберите созданные на Шаге 1 Credentials (в экспортах стоят безопасные плейсхолдеры `REPLACE_WITH_*_CREDENTIAL_ID`).
   - В **Settings → Error Workflow** сценариев `01`, `02` и `03` выберите `Handle workflow errors`.
4. Опубликуйте (`Publish`) все 4 сценария.

---

## Шаг 3. Первичная индексация базы знаний

После публикации `02-index-1c-catalog-and-rag.json` запустите индексацию (можно через кнопку **Execute workflow** или запросом на продакшн-вебхук):

```bash
curl -X POST https://n8n.example.com/webhook/index-1c-embeddings \
  -H "X-Indexer-Secret: <YOUR_INDEXER_SECRET>"
```

После выполнения в таблицах `public.nomenclature_1c` (25 строк) и `public.rag_documents` (7 строк) заполнится колонка `embedding`, и бот готов к работе.
