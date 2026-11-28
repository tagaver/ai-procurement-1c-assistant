-- Extensions in dedicated schema
CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;

-- 1. 1C Nomenclature Catalog
CREATE TABLE IF NOT EXISTS public.nomenclature_1c (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code_1c text NOT NULL UNIQUE,
  article text NOT NULL,
  name text NOT NULL,
  unit text NOT NULL,
  vat_rate numeric(5,2) NOT NULL DEFAULT 20.00,
  category text NOT NULL,
  aliases text[] NOT NULL DEFAULT '{}',
  search_text text NOT NULL,
  embedding extensions.vector(3072),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_nomenclature_1c_article_lower
  ON public.nomenclature_1c (lower(article));
CREATE INDEX IF NOT EXISTS idx_nomenclature_1c_category
  ON public.nomenclature_1c (category);
CREATE INDEX IF NOT EXISTS idx_nomenclature_1c_search_trgm
  ON public.nomenclature_1c USING gin (search_text extensions.gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_nomenclature_1c_embedding_hnsw
  ON public.nomenclature_1c USING hnsw ((embedding::extensions.halfvec(3072)) extensions.halfvec_cosine_ops);

ALTER TABLE public.nomenclature_1c ENABLE ROW LEVEL SECURITY;

-- 2. RAG Knowledge Base (compatible with n8n Supabase Vector Store node)
CREATE TABLE IF NOT EXISTS public.rag_documents (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  content text NOT NULL,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  embedding extensions.vector(3072),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_rag_documents_metadata_gin
  ON public.rag_documents USING gin (metadata jsonb_path_ops);
CREATE INDEX IF NOT EXISTS idx_rag_documents_embedding_hnsw
  ON public.rag_documents USING hnsw ((embedding::extensions.halfvec(3072)) extensions.halfvec_cosine_ops);

ALTER TABLE public.rag_documents ENABLE ROW LEVEL SECURITY;

-- 3. Parsed Primary Documents Log (1C export history)
CREATE TABLE IF NOT EXISTS public.parsed_documents (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  telegram_chat_id bigint,
  telegram_username text,
  doc_type text NOT NULL,
  supplier_name text,
  supplier_inn text,
  doc_number text,
  doc_date date,
  total_amount numeric(14,2),
  currency text NOT NULL DEFAULT 'RUB',
  items jsonb NOT NULL DEFAULT '[]'::jsonb,
  payload_1c jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL DEFAULT 'draft',
  avg_confidence numeric(5,4),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_parsed_documents_chat_created
  ON public.parsed_documents (telegram_chat_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_parsed_documents_supplier_inn
  ON public.parsed_documents (supplier_inn);
CREATE INDEX IF NOT EXISTS idx_parsed_documents_status
  ON public.parsed_documents (status);

ALTER TABLE public.parsed_documents ENABLE ROW LEVEL SECURITY;

-- 4. Keep-alive Pings
CREATE TABLE IF NOT EXISTS public.keepalive_pings (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  source text NOT NULL DEFAULT 'n8n-cron',
  pinged_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_keepalive_pings_pinged_at
  ON public.keepalive_pings (pinged_at DESC);

ALTER TABLE public.keepalive_pings ENABLE ROW LEVEL SECURITY;

-- 5. Safe DB Keep-alive RPC (read-only, exposes zero table data)
CREATE OR REPLACE FUNCTION public.health_ping()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT jsonb_build_object('status', 'ok', 'db_time', now());
$$;

REVOKE ALL ON FUNCTION public.health_ping() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.health_ping() TO anon, authenticated, service_role;

-- 6. RAG Vector Search RPC (compatible with n8n Supabase Vector Store)
CREATE OR REPLACE FUNCTION public.match_documents(
  query_embedding extensions.vector(3072),
  match_count int DEFAULT 5,
  filter jsonb DEFAULT '{}'::jsonb
)
RETURNS TABLE (
  id bigint,
  content text,
  metadata jsonb,
  similarity float
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT
    d.id,
    d.content,
    d.metadata,
    1 - (d.embedding::extensions.halfvec(3072) OPERATOR(extensions.<=>) query_embedding::extensions.halfvec(3072))::float AS similarity
  FROM public.rag_documents d
  WHERE d.embedding IS NOT NULL
    AND (filter = '{}'::jsonb OR d.metadata @> filter)
  ORDER BY d.embedding::extensions.halfvec(3072) OPERATOR(extensions.<=>) query_embedding::extensions.halfvec(3072)
  LIMIT GREATEST(match_count, 1);
$$;

REVOKE ALL ON FUNCTION public.match_documents(extensions.vector(3072), int, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_documents(extensions.vector(3072), int, jsonb) TO service_role;

-- 7. Hybrid 1C Nomenclature Matching RPC (exact code/article + pg_trgm + pgvector halfvec)
CREATE OR REPLACE FUNCTION public.match_nomenclature_1c(
  query_text text,
  query_embedding extensions.vector(3072) DEFAULT NULL,
  match_count int DEFAULT 5
)
RETURNS TABLE (
  id bigint,
  code_1c text,
  article text,
  name text,
  unit text,
  vat_rate numeric,
  category text,
  aliases text[],
  vector_similarity float,
  trgm_similarity float,
  combined_score float
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH scored AS (
    SELECT
      n.id,
      n.code_1c,
      n.article,
      n.name,
      n.unit,
      n.vat_rate,
      n.category,
      n.aliases,
      CASE
        WHEN query_embedding IS NOT NULL AND n.embedding IS NOT NULL
          THEN (1 - (n.embedding::extensions.halfvec(3072) OPERATOR(extensions.<=>) query_embedding::extensions.halfvec(3072)))::float
        ELSE 0.0::float
      END AS v_sim,
      GREATEST(
        extensions.similarity(lower(n.search_text), lower(COALESCE(query_text, ''))),
        extensions.word_similarity(lower(COALESCE(query_text, '')), lower(n.search_text))
      )::float AS t_sim,
      CASE
        WHEN lower(n.code_1c) = lower(trim(COALESCE(query_text, '')))
          OR lower(n.article) = lower(trim(COALESCE(query_text, '')))
          THEN 1.0::float
        ELSE 0.0::float
      END AS exact_bonus
    FROM public.nomenclature_1c n
  )
  SELECT
    s.id,
    s.code_1c,
    s.article,
    s.name,
    s.unit,
    s.vat_rate,
    s.category,
    s.aliases,
    s.v_sim AS vector_similarity,
    s.t_sim AS trgm_similarity,
    CASE
      WHEN s.exact_bonus > 0 THEN 1.0::float
      WHEN query_embedding IS NOT NULL AND s.v_sim > 0 THEN (0.65 * s.v_sim + 0.35 * s.t_sim)::float
      ELSE s.t_sim
    END AS combined_score
  FROM scored s
  ORDER BY combined_score DESC, s.t_sim DESC, s.id ASC
  LIMIT GREATEST(match_count, 1);
$$;

REVOKE ALL ON FUNCTION public.match_nomenclature_1c(text, extensions.vector(3072), int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_nomenclature_1c(text, extensions.vector(3072), int) TO service_role;
