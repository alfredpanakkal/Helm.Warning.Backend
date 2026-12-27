-- Minimal disposable PostgreSQL/PostGIS schema for F10 tests.
-- Synthetic fixtures only; this script must never target Supabase.
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN BYPASSRLS; END IF;
END;
$roles$;

-- These four tables mirror the read-only Production catalog snapshot.
-- Production has no user-defined triggers on these four tables; the test
-- intentionally recreates the Production CHECK/FK constraints below.
CREATE TABLE public.nav_warnings (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    canonical_id text NOT NULL UNIQUE,
    navarea text NOT NULL,
    source_id text NOT NULL,
    publisher_id text,
    series text,
    warning_number integer,
    warning_year integer,
    title text NOT NULL,
    area_text text,
    raw_text text NOT NULL,
    status text NOT NULL DEFAULT 'active'
      CHECK (status IN ('active','cancelled','expired','superseded','unverified')),
    status_basis text,
    data_quality text NOT NULL DEFAULT 'EXPLICIT'
      CHECK (data_quality IN ('EXPLICIT','INFERRED','AMBIGUOUS','INVALID')),
    triage_tier text NOT NULL DEFAULT 'C'
      CHECK (triage_tier IN ('A','B','C')),
    parsing_method text NOT NULL DEFAULT 'RULE'
      CHECK (parsing_method IN ('RULE','AI')),
    unplotted_reason text CHECK (unplotted_reason IS NULL OR unplotted_reason IN (
      'no_coordinates','parse_failure','meta_list','text_unavailable',
      'empty_stub','cancellation_only','truncated_clause','missing_hemisphere',
      'duplicate_of','validation_failed','no_valid_geometry'
    )),
    cancels_ids text[] NOT NULL DEFAULT '{}',
    qa_flags jsonb NOT NULL DEFAULT '[]'::jsonb,
    span_edits jsonb NOT NULL DEFAULT '[]'::jsonb,
    radio_communications jsonb NOT NULL DEFAULT '[]'::jsonb,
    radio_frequencies text[] NOT NULL DEFAULT '{}',
    categories text[] DEFAULT '{}',
    space_launch_mission text,
    altitude_ceiling_fl integer,
    shoal_depth_m double precision CHECK (
      shoal_depth_m IS NULL OR
      (shoal_depth_m > -50.0 AND shoal_depth_m <> -9999.0 AND shoal_depth_m < 12000.0)
    ),
    is_depth_unknown boolean NOT NULL DEFAULT false,
    tow_length_m double precision,
    tow_speed_kts double precision,
    applicable_vessel_filter text,
    valid_from timestamptz,
    valid_to timestamptz,
    issued_at timestamptz,
    duplicate_of_id uuid REFERENCES public.nav_warnings(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    status_changed_at timestamptz,
    superseded_by uuid REFERENCES public.nav_warnings(id) ON DELETE SET NULL,
    severity text CHECK (severity IS NULL OR severity IN ('critical','high','moderate')),
    CONSTRAINT chk_tier_a_invariants CHECK (
      triage_tier <> 'A' OR (
        data_quality='EXPLICIT' AND unplotted_reason IS NULL
        AND parsing_method='RULE' AND status <> 'superseded'
      )
    ),
    CONSTRAINT chk_tier_a_qa_flags CHECK (
      triage_tier <> 'A' OR NOT (qa_flags ?| ARRAY['has_incomplete_zone','has_repairs'])
    )
);

CREATE TABLE public.nav_warning_geometries (
    geom_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    warning_id uuid NOT NULL REFERENCES public.nav_warnings(id) ON DELETE CASCADE,
    zone_label text,
    feature_type text NOT NULL
      CHECK (feature_type IN ('POINT','LINE','POLYGON','CORRIDOR','SWEEP_ARC','BOUNDING_BOX')),
    geom_postgis geography(Geometry,4326) NOT NULL,
    buffer_nm double precision NOT NULL DEFAULT 0.0,
    corridor_half_width_nm double precision,
    altitude_floor_m double precision NOT NULL DEFAULT 0.0,
    altitude_ceiling_fl integer,
    sweep_start_azimuth double precision,
    sweep_end_azimuth double precision,
    sweep_radius_nm double precision,
    snapping_rule text NOT NULL DEFAULT 'NONE'
      CHECK (snapping_rule IN ('NONE','COASTAL_CONTOUR')),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    corridor_clearance_nm double precision
);
CREATE INDEX nav_warning_geometries_warning_id_idx
    ON public.nav_warning_geometries(warning_id);

CREATE TABLE public.nav_warning_audits (
    audit_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    warning_id uuid NOT NULL REFERENCES public.nav_warnings(id) ON DELETE CASCADE,
    operator_id text NOT NULL,
    previous_tier text NOT NULL,
    new_tier text NOT NULL,
    action text NOT NULL,
    reason text,
    signature_hash text NOT NULL,
    diff_patch jsonb DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.nav_warning_cancellations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    cancelling_warning_id uuid NOT NULL REFERENCES public.nav_warnings(id) ON DELETE CASCADE,
    target_canonical_id text NOT NULL,
    target_warning_id uuid REFERENCES public.nav_warnings(id) ON DELETE SET NULL,
    cancellation_type text NOT NULL DEFAULT 'EXPLICIT_NOTICE'
      CHECK (cancellation_type IN ('EXPLICIT_NOTICE','IN_FORCE_OMISSION','PARAGRAPH_SELF_CANCEL')),
    paragraph_ref text,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX nav_warning_cancellations_source_idx
    ON public.nav_warning_cancellations(cancelling_warning_id);
CREATE INDEX nav_warning_cancellations_target_idx
    ON public.nav_warning_cancellations(target_canonical_id);
