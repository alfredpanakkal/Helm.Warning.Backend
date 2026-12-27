-- Minimal disposable Supabase-like schema for B4 PostgreSQL/PostGIS integration tests.
-- This fixture contains synthetic data only and is never connected to Production.

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN BYPASSRLS;

CREATE SCHEMA auth;
CREATE OR REPLACE FUNCTION auth.jwt()
RETURNS jsonb
LANGUAGE sql
STABLE
AS $function$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claims', true), '')::jsonb,
    '{}'::jsonb
  );
$function$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated;
GRANT EXECUTE ON FUNCTION auth.jwt() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
  SELECT COALESCE(auth.jwt()->'app_metadata'->>'role' = 'admin', false);
$function$;
REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;

CREATE TABLE public.nav_warnings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  canonical_id text NOT NULL UNIQUE,
  navarea text NOT NULL,
  title text NOT NULL,
  area_text text,
  categories text[] NOT NULL DEFAULT '{}',
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'cancelled', 'expired', 'unobserved', 'superseded')),
  status_basis text,
  status_changed_at timestamptz,
  triage_tier text NOT NULL DEFAULT 'C'
    CHECK (triage_tier IN ('A', 'B', 'C')),
  data_quality text NOT NULL DEFAULT 'EXPLICIT'
    CHECK (data_quality IN ('EXPLICIT', 'AMBIGUOUS', 'INFERRED')),
  parsing_method text NOT NULL DEFAULT 'RULE'
    CHECK (parsing_method IN ('RULE', 'AI')),
  qa_flags jsonb NOT NULL DEFAULT '[]'::jsonb,
  unplotted_reason text,
  valid_from timestamptz,
  valid_to timestamptz,
  raw_text text,
  source_id text,
  duplicate_of_id uuid,
  radio_frequencies text[],
  space_launch_mission text,
  span_edits jsonb,
  issued_at timestamptz,
  severity text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_tier_a_invariants CHECK (
    triage_tier <> 'A'
    OR (
      data_quality = 'EXPLICIT'
      AND parsing_method = 'RULE'
      AND unplotted_reason IS NULL
      AND status <> 'superseded'
    )
  )
);

CREATE TABLE public.nav_warning_geometries (
  geom_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  warning_id uuid NOT NULL REFERENCES public.nav_warnings(id),
  zone_label text,
  feature_type text NOT NULL
    CHECK (feature_type IN ('POINT', 'LINE', 'POLYGON', 'CORRIDOR', 'SWEEP_ARC', 'BOUNDING_BOX')),
  buffer_nm numeric NOT NULL DEFAULT 0,
  corridor_half_width_nm double precision,
  altitude_floor_m double precision,
  altitude_ceiling_fl double precision,
  sweep_radius_nm double precision,
  sweep_start_azimuth double precision,
  sweep_end_azimuth double precision,
  geom_postgis geography NOT NULL
);
CREATE INDEX nav_warning_geometries_warning_id_idx
  ON public.nav_warning_geometries(warning_id);

-- Preserve the existing manual-ingest publication member while adding the
-- warning/geometry tables in the additive Realtime migration.
CREATE TABLE public.manual_ingest_queue (id uuid PRIMARY KEY DEFAULT gen_random_uuid());
CREATE PUBLICATION supabase_realtime;
ALTER PUBLICATION supabase_realtime ADD TABLE public.manual_ingest_queue;

ALTER TABLE public.nav_warnings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nav_warning_geometries ENABLE ROW LEVEL SECURITY;

CREATE POLICY "public read nav_warnings"
  ON public.nav_warnings FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "admin_write_nav_warnings"
  ON public.nav_warnings FOR ALL TO authenticated
  USING ((auth.jwt()->'app_metadata'->>'role') = 'admin')
  WITH CHECK ((auth.jwt()->'app_metadata'->>'role') = 'admin');

CREATE POLICY "public read geometries"
  ON public.nav_warning_geometries FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "nwg_admin_all"
  ON public.nav_warning_geometries FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

-- Pre-B4 views, with the original column order expected by CREATE OR REPLACE VIEW.
CREATE VIEW public.nav_warnings_active_spatial AS
SELECT
  w.id AS warning_id,
  w.canonical_id,
  w.navarea,
  w.title,
  w.area_text,
  w.categories,
  w.status,
  w.triage_tier,
  w.data_quality,
  w.valid_from,
  w.valid_to,
  w.radio_frequencies,
  w.space_launch_mission,
  g.geom_id,
  g.zone_label,
  g.feature_type,
  g.buffer_nm,
  g.corridor_half_width_nm,
  g.altitude_floor_m,
  g.altitude_ceiling_fl,
  g.geom_postgis,
  ST_AsGeoJSON(g.geom_postgis::geometry)::jsonb AS geojson_blob
FROM public.nav_warnings w
JOIN public.nav_warning_geometries g ON w.id = g.warning_id
WHERE w.status = 'active' AND w.triage_tier = 'A';

CREATE VIEW public.nav_warnings_review_queue AS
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
  w.created_at
FROM public.nav_warnings w
WHERE w.triage_tier = 'B'
  AND w.status IN ('active', 'superseded')
ORDER BY w.issued_at DESC NULLS LAST;

GRANT SELECT ON public.nav_warnings, public.nav_warning_geometries,
  public.nav_warnings_active_spatial, public.nav_warnings_review_queue
  TO anon, authenticated;
GRANT ALL ON public.nav_warnings, public.nav_warning_geometries TO service_role;
