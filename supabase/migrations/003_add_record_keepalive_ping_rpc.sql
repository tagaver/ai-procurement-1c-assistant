CREATE OR REPLACE FUNCTION public.record_keepalive_ping(
  p_source text DEFAULT 'n8n-cron',
  p_keep_last integer DEFAULT 100
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_source text := coalesce(nullif(btrim(p_source), ''), 'n8n-cron');
  v_slots integer := greatest(coalesce(p_keep_last, 100), 1);
  v_slot bigint;
  v_pinged_at timestamptz;
  v_retained bigint;
BEGIN
  SELECT coalesce(
    (SELECT (id % v_slots) + 1 FROM public.keepalive_pings ORDER BY pinged_at DESC, id DESC LIMIT 1),
    1
  ) INTO v_slot;

  INSERT INTO public.keepalive_pings (id, source, pinged_at)
  OVERRIDING SYSTEM VALUE
  VALUES (v_slot, v_source, now())
  ON CONFLICT (id) DO UPDATE
    SET source = EXCLUDED.source,
        pinged_at = EXCLUDED.pinged_at
  RETURNING pinged_at INTO v_pinged_at;

  SELECT count(*) INTO v_retained FROM public.keepalive_pings;

  RETURN jsonb_build_object(
    'status', 'ok',
    'id', v_slot,
    'source', v_source,
    'pinged_at', v_pinged_at,
    'retained_rows', v_retained
  );
END;
$$;

REVOKE ALL ON FUNCTION public.record_keepalive_ping(text, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_keepalive_ping(text, integer) TO service_role;

NOTIFY pgrst, 'reload schema';
