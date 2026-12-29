-- Protect the operator-only review queue without breaking the public
-- active, unverified-spatial, or archive view contracts.
BEGIN;

DO $preflight$
BEGIN
    IF to_regprocedure('public.is_admin()') IS NULL THEN
        RAISE EXCEPTION 'public.is_admin() is required to protect the review queue';
    END IF;

    IF NOT has_function_privilege('authenticated', 'public.is_admin()', 'EXECUTE') THEN
        RAISE EXCEPTION 'authenticated administrators cannot execute public.is_admin()';
    END IF;

    IF to_regclass('public.nav_warnings_review_queue') IS NULL THEN
        RAISE EXCEPTION 'nav_warnings_review_queue is missing';
    END IF;

    -- Production may already have revoked anon access before this migration.
    -- Authenticated SELECT is the only pre-existing grant required here.
    IF NOT has_table_privilege('authenticated', 'public.nav_warnings_review_queue', 'SELECT') THEN
        RAISE EXCEPTION 'Expected authenticated review-queue grant is missing';
    END IF;

    IF NOT has_table_privilege('anon', 'public.nav_warnings_unverified_spatial', 'SELECT')
       OR NOT has_table_privilege('authenticated', 'public.nav_warnings_unverified_spatial', 'SELECT')
       OR NOT has_table_privilege('anon', 'public.nav_warnings_archive', 'SELECT')
       OR NOT has_table_privilege('authenticated', 'public.nav_warnings_archive', 'SELECT') THEN
        RAISE EXCEPTION 'Public unverified/archive view grants must be preserved';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname='public' AND tablename='nav_warnings'
          AND policyname='public read nav_warnings' AND qual='true'
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname='public' AND tablename='nav_warning_geometries'
          AND policyname='public read geometries' AND qual='true'
    ) THEN
        RAISE EXCEPTION 'Public base-table read policies differ from the expected public warning contract';
    END IF;
END;
$preflight$;

-- Preserve the original 15-column order and append the columns consumed by
-- fetchReviewQueueRows(), including the id alias expected by PostgREST.
CREATE OR REPLACE VIEW public.nav_warnings_review_queue AS
SELECT
    w.id AS warning_id,
    w.canonical_id,
    w.navarea,
    w.title,
    w.status,
    w.triage_tier,
    w.data_quality,
    w.parsing_method,
    w.qa_flags,
    w.unplotted_reason,
    w.raw_text,
    w.span_edits,
    w.issued_at,
    w.created_at,
    w.severity,
    w.area_text,
    w.categories,
    w.duplicate_of_id,
    w.valid_from,
    w.valid_to,
    w.updated_at,
    w.id AS id
FROM public.nav_warnings AS w
WHERE w.triage_tier = 'B'
  AND w.status IN ('active', 'superseded')
  AND (public.is_admin() OR current_user = 'service_role')
ORDER BY w.issued_at DESC NULLS LAST;

-- CREATE OR REPLACE VIEW can reset view options; explicitly restore invoker
-- semantics after replacing the definition.
ALTER VIEW public.nav_warnings_review_queue
    SET (security_invoker = true);

-- Anon must not read the operator queue. Authenticated admins retain access;
-- the view predicate returns no rows to authenticated non-admin users.
REVOKE SELECT ON public.nav_warnings_review_queue FROM anon, PUBLIC;
GRANT SELECT ON public.nav_warnings_review_queue TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_admin() TO service_role;

DO $assert$
BEGIN
    IF NOT COALESCE((
        SELECT reloptions @> ARRAY['security_invoker=true']
        FROM pg_class
        WHERE oid='public.nav_warnings_review_queue'::regclass
    ), false) THEN
        RAISE EXCEPTION 'Review queue view must use security_invoker=true';
    END IF;

    IF has_table_privilege('anon', 'public.nav_warnings_review_queue', 'SELECT') THEN
        RAISE EXCEPTION 'Anonymous SELECT privilege remains on the review queue';
    END IF;

    IF NOT has_table_privilege('authenticated', 'public.nav_warnings_review_queue', 'SELECT')
       OR NOT has_table_privilege('service_role', 'public.nav_warnings_review_queue', 'SELECT')
       OR NOT has_function_privilege('service_role', 'public.is_admin()', 'EXECUTE') THEN
        RAISE EXCEPTION 'Authenticated/service-role review queue access was not preserved';
    END IF;

    IF NOT has_table_privilege('anon', 'public.nav_warnings_unverified_spatial', 'SELECT')
       OR NOT has_table_privilege('anon', 'public.nav_warnings_archive', 'SELECT') THEN
        RAISE EXCEPTION 'Public unverified/archive view access was unexpectedly removed';
    END IF;

    IF NOT (
        SELECT pg_get_viewdef('public.nav_warnings_review_queue'::regclass, true) ILIKE '%is_admin%'
    ) THEN
        RAISE EXCEPTION 'Review queue view is missing its authenticated-admin/service-role predicate';
    END IF;

    IF (
        SELECT count(*)
        FROM information_schema.columns
        WHERE table_schema='public'
          AND table_name='nav_warnings_review_queue'
          AND column_name IN (
            'id','area_text','categories','duplicate_of_id',
            'valid_from','valid_to','updated_at'
          )
    ) <> 7 THEN
        RAISE EXCEPTION 'Review queue view does not expose the complete frontend column contract';
    END IF;
END;
$assert$;

COMMIT;
