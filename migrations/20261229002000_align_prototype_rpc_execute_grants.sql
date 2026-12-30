-- Match Production's service-only ingestion RPC boundary.
-- Keep the existing admin-write trigger; only remove direct API execution
-- privileges from its SECURITY DEFINER trigger function.
BEGIN;

REVOKE ALL ON FUNCTION public.upsert_nav_warning(jsonb)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_nav_warning(jsonb)
    TO service_role;

REVOKE ALL ON FUNCTION public.enforce_nav_warning_write_access()
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.enforce_nav_warning_write_access()
    TO service_role;

DO $assert$
BEGIN
    IF has_function_privilege('anon', 'public.upsert_nav_warning(jsonb)', 'EXECUTE')
       OR has_function_privilege('authenticated', 'public.upsert_nav_warning(jsonb)', 'EXECUTE')
       OR NOT has_function_privilege('service_role', 'public.upsert_nav_warning(jsonb)', 'EXECUTE') THEN
        RAISE EXCEPTION 'upsert_nav_warning execution privileges do not match the service-only contract';
    END IF;

    IF has_function_privilege('anon', 'public.enforce_nav_warning_write_access()', 'EXECUTE')
       OR has_function_privilege('authenticated', 'public.enforce_nav_warning_write_access()', 'EXECUTE')
       OR NOT has_function_privilege('service_role', 'public.enforce_nav_warning_write_access()', 'EXECUTE') THEN
        RAISE EXCEPTION 'write-access trigger function execution privileges are not restricted';
    END IF;
END;
$assert$;

COMMIT;
