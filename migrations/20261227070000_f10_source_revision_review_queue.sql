-- F10: private inbox for source revisions rejected by the protected-warning guard.
-- The full incoming payload is retained for operator comparison; it is never
-- applied automatically. Public/anonymous clients receive no table privileges.

CREATE TABLE IF NOT EXISTS public.nav_warning_source_revisions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    warning_id uuid NOT NULL REFERENCES public.nav_warnings(id),
    canonical_id text NOT NULL,
    source_id text,
    revision_hash text NOT NULL,
    incoming_payload jsonb NOT NULL,
    review_status text NOT NULL DEFAULT 'pending'
      CHECK (review_status IN ('pending', 'reviewed', 'dismissed')),
    first_seen_at timestamptz NOT NULL DEFAULT now(),
    last_seen_at timestamptz NOT NULL DEFAULT now(),
    seen_count integer NOT NULL DEFAULT 1 CHECK (seen_count > 0),
    reviewed_by text,
    reviewed_at timestamptz,
    review_note text,
    CONSTRAINT uq_nav_warning_source_revision UNIQUE (warning_id, revision_hash)
);

CREATE INDEX IF NOT EXISTS idx_nav_warning_source_revisions_pending
    ON public.nav_warning_source_revisions (last_seen_at DESC)
    WHERE review_status = 'pending';

ALTER TABLE public.nav_warning_source_revisions ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.nav_warning_source_revisions FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.nav_warning_source_revisions TO service_role;
