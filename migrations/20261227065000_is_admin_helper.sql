-- Keep the admin predicate used by the protected review queue versioned.
-- Authorization is based only on the server-controlled JWT app_metadata claim.
BEGIN;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
  SELECT COALESCE(auth.jwt()->'app_metadata'->>'role' = 'admin', false);
$function$;

REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated, service_role;

DO $assert$
BEGIN
    IF NOT has_function_privilege('authenticated', 'public.is_admin()', 'EXECUTE')
       OR NOT has_function_privilege('service_role', 'public.is_admin()', 'EXECUTE')
       OR has_function_privilege('anon', 'public.is_admin()', 'EXECUTE') THEN
        RAISE EXCEPTION 'is_admin execute privileges do not match the admin review-queue contract';
    END IF;
END;
$assert$;

COMMIT;
