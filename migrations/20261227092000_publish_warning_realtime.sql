-- The frontend subscribes to warning and geometry changes. Publish only
-- these public operational tables; audit/review/admin tables remain excluded.
BEGIN;

DO $preflight$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime'
    ) THEN
        RAISE EXCEPTION 'supabase_realtime publication is missing';
    END IF;

    IF NOT COALESCE((
        SELECT relrowsecurity
        FROM pg_class
        WHERE oid = 'public.nav_warnings'::regclass
    ), false) OR NOT COALESCE((
        SELECT relrowsecurity
        FROM pg_class
        WHERE oid = 'public.nav_warning_geometries'::regclass
    ), false) THEN
        RAISE EXCEPTION 'RLS must remain enabled before publishing warning tables';
    END IF;
END;
$preflight$;

DO $publish$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname='supabase_realtime'
          AND schemaname='public'
          AND tablename='nav_warnings'
    ) THEN
        EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE public.nav_warnings';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname='supabase_realtime'
          AND schemaname='public'
          AND tablename='nav_warning_geometries'
    ) THEN
        EXECUTE 'ALTER PUBLICATION supabase_realtime ADD TABLE public.nav_warning_geometries';
    END IF;
END;
$publish$;

DO $assert$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname='supabase_realtime'
          AND schemaname='public'
          AND tablename='nav_warnings'
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname='supabase_realtime'
          AND schemaname='public'
          AND tablename='nav_warning_geometries'
    ) THEN
        RAISE EXCEPTION 'Warning tables are not both present in supabase_realtime';
    END IF;

    IF EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname='supabase_realtime'
          AND schemaname='public'
          AND tablename IN (
            'nav_warning_audits',
            'parsing_audit_runs',
            'parsing_correction_proposals',
            'admin_users'
          )
    ) THEN
        RAISE EXCEPTION 'A private audit/admin table was added to supabase_realtime';
    END IF;
END;
$assert$;

COMMIT;
