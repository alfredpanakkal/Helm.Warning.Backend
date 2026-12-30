-- The ensure_rls event trigger is a DDL safety hook, not an API RPC.
-- Keep its SECURITY DEFINER owner execution for event-trigger invocation,
-- but remove direct execution from all PostgREST API roles.
BEGIN;

DO $preflight$
DECLARE
  v_function oid;
  v_owner name;
  v_trigger_count integer;
BEGIN
  SELECT p.oid, pg_get_userbyid(p.proowner)
    INTO v_function, v_owner
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname = 'rls_auto_enable'
    AND pg_get_function_identity_arguments(p.oid) = '';

  IF v_function IS NULL THEN
    RAISE EXCEPTION 'Expected public.rls_auto_enable() event-trigger function is missing';
  END IF;

  IF v_owner <> 'postgres' THEN
    RAISE EXCEPTION 'Unexpected owner for public.rls_auto_enable(): %', v_owner;
  END IF;

  SELECT count(*) INTO v_trigger_count
  FROM pg_event_trigger
  WHERE evtfoid = v_function
    AND evtname = 'ensure_rls'
    AND evtevent = 'ddl_command_end'
    AND evtenabled = 'O';

  IF v_trigger_count <> 1 THEN
    RAISE EXCEPTION 'Expected one enabled ensure_rls DDL event trigger; found %',
      v_trigger_count;
  END IF;
END;
$preflight$;

REVOKE ALL ON FUNCTION public.rls_auto_enable()
  FROM PUBLIC, anon, authenticated, service_role;

DO $assert$
BEGIN
  IF has_function_privilege('anon', 'public.rls_auto_enable()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.rls_auto_enable()', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.rls_auto_enable()', 'EXECUTE') THEN
    RAISE EXCEPTION 'rls_auto_enable remains directly executable by an API role';
  END IF;

  IF NOT has_function_privilege('postgres', 'public.rls_auto_enable()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Function owner lost execute privilege';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_event_trigger e
    JOIN pg_proc p ON p.oid = e.evtfoid
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'rls_auto_enable'
      AND e.evtname = 'ensure_rls'
      AND e.evtevent = 'ddl_command_end'
      AND e.evtenabled = 'O'
  ) THEN
    RAISE EXCEPTION 'ensure_rls event trigger is no longer enabled';
  END IF;
END;
$assert$;

COMMIT;
