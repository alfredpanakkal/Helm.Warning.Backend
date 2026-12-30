-- Runs only in the disposable PostgreSQL/PostGIS integration database.
DO $acl$
BEGIN
  IF has_function_privilege('anon', 'public.rls_auto_enable()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.rls_auto_enable()', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.rls_auto_enable()', 'EXECUTE') THEN
    RAISE EXCEPTION 'API roles retain direct execution of rls_auto_enable';
  END IF;

  IF NOT has_function_privilege('postgres', 'public.rls_auto_enable()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Function owner lost execution privilege';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_event_trigger e
    JOIN pg_proc p ON p.oid = e.evtfoid
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'rls_auto_enable'
      AND e.evtname = 'ensure_rls'
      AND e.evtevent = 'ddl_command_end'
      AND e.evtenabled = 'O'
  ) THEN
    RAISE EXCEPTION 'ensure_rls event trigger was disabled or detached';
  END IF;
END;
$acl$;

-- If the event trigger still fires after the EXECUTE revoke, this new public
-- table must have RLS enabled automatically by ensure_rls.
CREATE TABLE public.rls_auto_enable_acl_probe (id integer);

DO $rls$
BEGIN
  IF NOT (
    SELECT relrowsecurity
    FROM pg_class
    WHERE oid = 'public.rls_auto_enable_acl_probe'::regclass
  ) THEN
    RAISE EXCEPTION 'ensure_rls stopped enabling RLS after API execution was revoked';
  END IF;
END;
$rls$;

DROP TABLE public.rls_auto_enable_acl_probe;
DROP EVENT TRIGGER ensure_rls;
DROP FUNCTION public.rls_auto_enable();
