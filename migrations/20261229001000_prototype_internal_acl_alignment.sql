-- Prototype-safe version of internal-table ACL hardening.
-- Historical Prototype schemas may not contain pipeline_runs; skip absent
-- optional tables instead of aborting unrelated, valid ACL hardening.
BEGIN;

DO $non_crud$
DECLARE
    r record;
BEGIN
    FOR r IN
        SELECT n.nspname AS schema_name, c.relname AS table_name
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public'
          AND c.relkind IN ('r', 'p')
          AND c.relname <> 'spatial_ref_sys'
          AND pg_get_userbyid(c.relowner) NOT IN ('supabase_admin')
    LOOP
        EXECUTE format(
            'REVOKE TRUNCATE, REFERENCES, TRIGGER, MAINTAIN ON TABLE %I.%I FROM anon, authenticated',
            r.schema_name, r.table_name
        );
    END LOOP;
END;
$non_crud$;

DO $service_only$
DECLARE
    v_name text;
    v_rel regclass;
BEGIN
    FOREACH v_name IN ARRAY ARRAY[
        'nav_warning_audits',
        'parsing_audit_runs',
        'parsing_correction_proposals',
        'nav_warning_cancellations',
        'nav_warning_schedules',
        'raw_artifacts',
        'pipeline_logs',
        'scraper_runs',
        'nav_warning_guard_snapshot',
        'nav_warnings_archive_legacy'
    ]
    LOOP
        v_rel := to_regclass('public.' || v_name);
        IF v_rel IS NULL THEN
            CONTINUE;
        END IF;

        EXECUTE format('REVOKE ALL PRIVILEGES ON TABLE %s FROM anon, authenticated', v_rel);

        IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = v_rel) THEN
            RAISE EXCEPTION 'RLS must remain enabled on public.%', v_name;
        END IF;

        IF has_table_privilege('anon', v_rel, 'SELECT')
           OR has_table_privilege('anon', v_rel, 'INSERT')
           OR has_table_privilege('anon', v_rel, 'UPDATE')
           OR has_table_privilege('anon', v_rel, 'DELETE')
           OR has_table_privilege('authenticated', v_rel, 'SELECT')
           OR has_table_privilege('authenticated', v_rel, 'INSERT')
           OR has_table_privilege('authenticated', v_rel, 'UPDATE')
           OR has_table_privilege('authenticated', v_rel, 'DELETE') THEN
            RAISE EXCEPTION 'API-role table privileges remain on service-only table %', v_name;
        END IF;

        IF NOT has_table_privilege('service_role', v_rel, 'SELECT')
           OR NOT has_table_privilege('service_role', v_rel, 'INSERT')
           OR NOT has_table_privilege('service_role', v_rel, 'UPDATE')
           OR NOT has_table_privilege('service_role', v_rel, 'DELETE') THEN
            RAISE EXCEPTION 'service_role access was not preserved on %', v_name;
        END IF;
    END LOOP;
END;
$service_only$;

DO $admin_only$
DECLARE
    v_name text;
    v_rel regclass;
BEGIN
    FOREACH v_name IN ARRAY ARRAY['admin_users', 'manual_ingest_queue', 'pipeline_runs']
    LOOP
        v_rel := to_regclass('public.' || v_name);
        IF v_rel IS NULL THEN
            CONTINUE;
        END IF;

        EXECUTE format('REVOKE ALL PRIVILEGES ON TABLE %s FROM anon', v_rel);

        IF has_table_privilege('anon', v_rel, 'SELECT') THEN
            RAISE EXCEPTION 'Anonymous SELECT remains on admin-only table %', v_name;
        END IF;

        IF NOT has_table_privilege('authenticated', v_rel, 'SELECT') THEN
            RAISE EXCEPTION 'Authenticated admin SELECT access was not preserved on %', v_name;
        END IF;
    END LOOP;
END;
$admin_only$;

COMMIT;
