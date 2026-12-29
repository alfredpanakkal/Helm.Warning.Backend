-- Later view replacements can reset the security_invoker option.
-- Reassert it after all B4 view definitions have been installed.
BEGIN;

ALTER VIEW public.nav_warnings_active_spatial
    SET (security_invoker = true);
ALTER VIEW public.nav_warnings_review_queue
    SET (security_invoker = true);
ALTER VIEW public.nav_warnings_archive
    SET (security_invoker = true);
ALTER VIEW public.nav_warnings_unverified_spatial
    SET (security_invoker = true);

DO $assert$
DECLARE
    v_name text;
BEGIN
    FOREACH v_name IN ARRAY ARRAY[
        'nav_warnings_active_spatial',
        'nav_warnings_review_queue',
        'nav_warnings_archive',
        'nav_warnings_unverified_spatial'
    ]
    LOOP
        IF NOT COALESCE((
            SELECT reloptions @> ARRAY['security_invoker=true']
            FROM pg_class
            WHERE oid = to_regclass('public.' || v_name)
        ), false) THEN
            RAISE EXCEPTION 'View public.% is not security_invoker', v_name;
        END IF;
    END LOOP;
END;
$assert$;

COMMIT;
