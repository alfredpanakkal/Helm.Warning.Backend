-- Limit public warning reads to active Tier-A operational records.
-- The existing admin policies remain in place so authenticated administrators
-- retain access to the review queue and all child geometries.
BEGIN;

DO $preflight$
BEGIN
    IF NOT COALESCE((
        SELECT relrowsecurity
        FROM pg_class
        WHERE oid = 'public.nav_warnings'::regclass
    ), false) THEN
        RAISE EXCEPTION 'nav_warnings RLS must be enabled before policy hardening';
    END IF;

    IF NOT COALESCE((
        SELECT relrowsecurity
        FROM pg_class
        WHERE oid = 'public.nav_warning_geometries'::regclass
    ), false) THEN
        RAISE EXCEPTION 'nav_warning_geometries RLS must be enabled before policy hardening';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warnings'
          AND policyname = 'public read nav_warnings'
          AND cmd = 'SELECT'
          AND 'anon'::name = ANY(roles)
          AND 'authenticated'::name = ANY(roles)
    ) THEN
        RAISE EXCEPTION 'Expected public warning SELECT policy is missing; refusing to guess policy state';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warning_geometries'
          AND policyname = 'public read geometries'
          AND cmd = 'SELECT'
          AND 'anon'::name = ANY(roles)
          AND 'authenticated'::name = ANY(roles)
    ) THEN
        RAISE EXCEPTION 'Expected public geometry SELECT policy is missing; refusing to guess policy state';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warnings'
          AND policyname = 'admin_write_nav_warnings'
          AND cmd = 'ALL'
          AND 'authenticated'::name = ANY(roles)
    ) THEN
        RAISE EXCEPTION 'Authenticated admin warning policy is missing; refusing to remove admin access';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warning_geometries'
          AND policyname = 'nwg_admin_all'
          AND cmd = 'ALL'
          AND 'authenticated'::name = ANY(roles)
    ) THEN
        RAISE EXCEPTION 'Authenticated admin geometry policy is missing; refusing to remove admin access';
    END IF;
END;
$preflight$;

-- The public map reads only active, publishable Tier-A records. Tier B/C,
-- superseded, cancelled and archived records remain available to admins only.
ALTER POLICY "public read nav_warnings"
    ON public.nav_warnings
    USING (status = 'active' AND triage_tier = 'A');

-- Apply the same boundary to direct child-geometry reads. The parent lookup
-- uses the already-restricted warning policy for public roles.
ALTER POLICY "public read geometries"
    ON public.nav_warning_geometries
    USING (
        EXISTS (
            SELECT 1
            FROM public.nav_warnings AS w
            WHERE w.id = warning_id
              AND w.status = 'active'
              AND w.triage_tier = 'A'
        )
    );

DO $assert$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warnings'
          AND policyname = 'public read nav_warnings'
          AND qual ILIKE '%status%'
          AND qual ILIKE '%active%'
          AND qual ILIKE '%triage_tier%'
          AND qual ILIKE '%A%'
    ) THEN
        RAISE EXCEPTION 'Public warning policy was not narrowed to active Tier A';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warning_geometries'
          AND policyname = 'public read geometries'
          AND qual ILIKE '%nav_warnings%'
          AND qual ILIKE '%triage_tier%'
          AND qual ILIKE '%A%'
    ) THEN
        RAISE EXCEPTION 'Public geometry policy was not narrowed to active Tier A';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warnings'
          AND policyname = 'admin_write_nav_warnings'
          AND cmd = 'ALL'
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'nav_warning_geometries'
          AND policyname = 'nwg_admin_all'
          AND cmd = 'ALL'
    ) THEN
        RAISE EXCEPTION 'Authenticated admin policies were not preserved';
    END IF;
END;
$assert$;

COMMIT;
