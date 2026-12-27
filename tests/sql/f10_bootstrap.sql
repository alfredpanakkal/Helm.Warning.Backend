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

CREATE TABLE public.nav_warnings (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    canonical_id text NOT NULL UNIQUE,
    navarea text NOT NULL,
    title text NOT NULL,
    area_text text,
    categories text[] NOT NULL DEFAULT '{}',
    severity text,
    status text NOT NULL DEFAULT 'active'
      CHECK (status IN ('active','cancelled','expired','superseded','unverified')),
    status_basis text,
    status_changed_at timestamptz,
    triage_tier text NOT NULL DEFAULT 'C'
      CHECK (triage_tier IN ('A','B','C')),
    data_quality text NOT NULL DEFAULT 'EXPLICIT'
      CHECK (data_quality IN ('EXPLICIT','INFERRED','AMBIGUOUS','INVALID')),
    parsing_method text NOT NULL DEFAULT 'RULE'
      CHECK (parsing_method IN ('RULE','AI')),
    qa_flags jsonb NOT NULL DEFAULT '[]'::jsonb,
    unplotted_reason text,
    valid_from timestamptz,
    valid_to timestamptz,
    raw_text text,
    source_id text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_tier_a_invariants CHECK (
      triage_tier <> 'A' OR (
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
      CHECK (feature_type IN ('POINT','LINE','POLYGON','CORRIDOR','SWEEP_ARC','BOUNDING_BOX')),
    buffer_nm numeric NOT NULL DEFAULT 0,
    corridor_half_width_nm double precision,
    corridor_clearance_nm double precision,
    sweep_start_azimuth double precision,
    sweep_end_azimuth double precision,
    sweep_radius_nm double precision,
    geom_postgis geography(Geometry,4326) NOT NULL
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
