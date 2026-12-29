-- F10: freeze scraper upserts for admin-managed and superseded warnings.
-- Function body is based on the live Production definition (including B4
-- partial-invalid-geometry preservation), not the older main-branch body.
-- Source lifecycle transitions remain separate status-only writes and are
-- intentionally not blocked by this upsert guard.

-- Reversal is a new audit event, never deletion of cancellation evidence.
-- A ledger row is currently effective only while reversed_at IS NULL.
ALTER TABLE public.nav_warning_cancellations
    ADD COLUMN IF NOT EXISTS reversed_at timestamptz,
    ADD COLUMN IF NOT EXISTS reversed_by text,
    ADD COLUMN IF NOT EXISTS reversal_reason text,
    ADD COLUMN IF NOT EXISTS reversal_audit_id uuid;

DO $reversal_constraint$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.nav_warning_cancellations'::regclass
      AND conname='nav_warning_cancellations_reversal_fields_check'
  ) THEN
    ALTER TABLE public.nav_warning_cancellations
      ADD CONSTRAINT nav_warning_cancellations_reversal_fields_check
      CHECK (
        (reversed_at IS NULL AND reversed_by IS NULL
          AND reversal_reason IS NULL AND reversal_audit_id IS NULL)
        OR
        (reversed_at IS NOT NULL AND NULLIF(btrim(reversed_by),'') IS NOT NULL
          AND NULLIF(btrim(reversal_reason),'') IS NOT NULL
          AND reversal_audit_id IS NOT NULL)
      );
  END IF;
END;
$reversal_constraint$;

DO $reversal_fk$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='public.nav_warning_cancellations'::regclass
      AND conname='nav_warning_cancellations_reversal_audit_id_fkey'
  ) THEN
    ALTER TABLE public.nav_warning_cancellations
      ADD CONSTRAINT nav_warning_cancellations_reversal_audit_id_fkey
      FOREIGN KEY (reversal_audit_id)
      REFERENCES public.nav_warning_audits(audit_id) ON DELETE RESTRICT;
  END IF;
END;
$reversal_fk$;

CREATE OR REPLACE FUNCTION public.upsert_nav_warning(p_payload jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $func$
DECLARE
    v_master      jsonb := p_payload->'master';
    v_geoms       jsonb := p_payload->'geometries';
    v_id          uuid;
    v_valid_from  timestamptz;
    v_valid_to    timestamptz;
    g             jsonb;
    v_ftype       text;
    v_gid         uuid;
    v_kept        int := 0;
    v_failed      int := 0;
    v_existing    int := 0;
    v_unplotted_reason text;
    v_new_ids     uuid[] := '{}';
BEGIN
    -- Tolerant date parsing: guard against unparseable free text
    BEGIN
        v_valid_from := NULLIF(v_master->>'valid_from', '')::timestamptz;
    EXCEPTION WHEN OTHERS THEN
        v_valid_from := NULL;
    END;

    BEGIN
        v_valid_to := NULLIF(v_master->>'valid_to', '')::timestamptz;
    EXCEPTION WHEN OTHERS THEN
        v_valid_to := NULL;
    END;

    INSERT INTO public.nav_warnings AS current_warning (
        canonical_id, navarea, title, area_text, categories, severity, status,
        triage_tier, data_quality, parsing_method, qa_flags,
        unplotted_reason, valid_from, valid_to, raw_text, source_id
    ) VALUES (
        v_master->>'canonical_id',
        v_master->>'navarea',
        v_master->>'title',
        v_master->>'area_text',
        COALESCE(ARRAY(SELECT jsonb_array_elements_text(v_master->'categories')), '{}'),
        COALESCE(v_master->>'severity', 'moderate'),
        COALESCE(v_master->>'status', 'active'),
        COALESCE(v_master->>'triage_tier', 'C'),
        COALESCE(v_master->>'data_quality', 'EXPLICIT'),
        COALESCE(v_master->>'parsing_method', 'RULE'),
        COALESCE(v_master->'qa_flags', '[]'::jsonb),
        v_master->>'unplotted_reason',
        v_valid_from,
        v_valid_to,
        v_master->>'raw_text',
        v_master->>'source_id'
    )
    ON CONFLICT (canonical_id) DO UPDATE SET
        title = EXCLUDED.title,
        area_text = EXCLUDED.area_text,
        categories = EXCLUDED.categories,
        severity = EXCLUDED.severity,
        status = EXCLUDED.status,
        status_basis = CASE
            WHEN current_warning.status = 'cancelled'
             AND current_warning.status_basis = 'source_absence_verified_snapshot'
             AND EXCLUDED.status = 'active' THEN NULL
            WHEN current_warning.status = 'expired'
             AND current_warning.status_basis = 'expired_by_validity'
             AND EXCLUDED.status = 'active'
             AND EXCLUDED.valid_to IS NOT NULL
             AND EXCLUDED.valid_to > now()
             AND (current_warning.valid_to IS NULL OR EXCLUDED.valid_to > current_warning.valid_to)
              THEN NULL
            ELSE current_warning.status_basis
        END,
        status_changed_at = CASE
            WHEN current_warning.status IN ('cancelled', 'expired')
             AND EXCLUDED.status = 'active' THEN now()
            ELSE current_warning.status_changed_at
        END,
        triage_tier = EXCLUDED.triage_tier,
        data_quality = EXCLUDED.data_quality,
        parsing_method = EXCLUDED.parsing_method,
        qa_flags = EXCLUDED.qa_flags,
        unplotted_reason = EXCLUDED.unplotted_reason,
        valid_from = EXCLUDED.valid_from,
        valid_to = EXCLUDED.valid_to,
        raw_text = EXCLUDED.raw_text,
        source_id = EXCLUDED.source_id,
        updated_at = now()
    -- Freeze the complete row (including its child geometry set) once an
    -- operator has edited/verified it, or its lifecycle status is terminal.
    WHERE NOT (
        -- Human-admin ownership always wins, regardless of lifecycle basis.
        COALESCE(current_warning.qa_flags, '[]'::jsonb)
            ?| ARRAY['edited_by_admin', 'verified_by_admin']
        -- Supersession and explicit cross-reference cancellation are terminal.
        OR current_warning.status = 'superseded'
        OR (
            current_warning.status = 'cancelled'
            AND NOT (
                current_warning.status_basis = 'source_absence_verified_snapshot'
                AND EXCLUDED.status = 'active'
            )
        )
        -- Expiry can be reversed only by a strictly later, still-future
        -- validity end supplied by the source (not status='active' alone).
        OR (
            current_warning.status = 'expired'
            AND NOT (
                current_warning.status_basis = 'expired_by_validity'
                AND EXCLUDED.status = 'active'
                AND EXCLUDED.valid_to IS NOT NULL
                AND EXCLUDED.valid_to > now()
                AND (
                    current_warning.valid_to IS NULL
                    OR EXCLUDED.valid_to > current_warning.valid_to
                )
            )
        )
    )
    RETURNING id INTO v_id;

    -- ON CONFLICT DO UPDATE ... WHERE false returns no row. Resolve the
    -- existing ID and exit before touching geometry or derived triage fields.
    IF v_id IS NULL THEN
        SELECT id
          INTO v_id
          FROM public.nav_warnings
         WHERE canonical_id = v_master->>'canonical_id';

        IF v_id IS NULL THEN
            RAISE EXCEPTION 'Warning upsert did not return or resolve an ID';
        END IF;

        -- Preserve the rejected source revision for trusted human review.
        -- MD5 is used only as an idempotency fingerprint, not for security.
        INSERT INTO public.nav_warning_source_revisions AS existing_revision (
            warning_id, canonical_id, source_id, revision_hash, incoming_payload
        ) VALUES (
            v_id,
            v_master->>'canonical_id',
            v_master->>'source_id',
            md5(jsonb_build_object('master', p_payload->'master', 'geometries', p_payload->'geometries')::text),
            p_payload
        )
        ON CONFLICT (warning_id, revision_hash) DO UPDATE
           SET last_seen_at = now(),
               seen_count = existing_revision.seen_count + 1;

        RETURN v_id;
    END IF;

    v_existing := (
        SELECT count(*) FROM public.nav_warning_geometries WHERE warning_id = v_id
    );

    IF v_geoms IS NOT NULL AND jsonb_array_length(v_geoms) > 0 THEN
        FOR g IN SELECT * FROM jsonb_array_elements(v_geoms)
        LOOP
            -- Map payload feature_type into the CHECK-constraint vocabulary
            v_ftype := COALESCE(
                CASE upper(g->>'feature_type')
                    WHEN 'LINESTRING'      THEN 'LINE'
                    WHEN 'MULTILINESTRING' THEN 'LINE'
                    WHEN 'MULTIPOINT'      THEN 'POINT'
                    WHEN 'MULTIPOLYGON'    THEN 'POLYGON'
                    WHEN 'POINT'           THEN 'POINT'
                    WHEN 'POLYGON'         THEN 'POLYGON'
                    WHEN 'CORRIDOR'        THEN 'CORRIDOR'
                    WHEN 'SWEEP_ARC'       THEN 'SWEEP_ARC'
                    WHEN 'BOUNDING_BOX'    THEN 'BOUNDING_BOX'
                    ELSE NULL
                END,
                'POINT'
            );

            -- Tolerant per-geometry insert: skip invalid GeoJSON instead of
            -- aborting the whole warning
            BEGIN
                INSERT INTO public.nav_warning_geometries (
                    warning_id, zone_label, feature_type,
                    buffer_nm, corridor_half_width_nm, corridor_clearance_nm,
                    sweep_start_azimuth, sweep_end_azimuth, sweep_radius_nm,
                    geom_postgis
                ) VALUES (
                    v_id,
                    g->>'zone_label',
                    v_ftype,
                    COALESCE((g->>'buffer_nm')::numeric, 0),
                    NULLIF(g->>'corridor_half_width_nm', '')::double precision,
                    NULLIF(g->>'corridor_clearance_nm', '')::double precision,
                    NULLIF(g->>'sweep_start_azimuth', '')::double precision,
                    NULLIF(g->>'sweep_end_azimuth', '')::double precision,
                    NULLIF(g->>'sweep_radius_nm', '')::double precision,
                    ST_SetSRID(ST_GeomFromGeoJSON(g->'geojson'), 4326)::geography
                )
                RETURNING geom_id INTO v_gid;
                v_kept := v_kept + 1;
                v_new_ids := array_append(v_new_ids, v_gid);
            EXCEPTION WHEN OTHERS THEN
                v_failed := v_failed + 1;
                RAISE WARNING 'upsert_nav_warning: skipped invalid geometry for warning %: %',
                    v_master->>'canonical_id', SQLERRM;
            END;
        END LOOP;

        -- A partially invalid replacement must never replace an existing
        -- complete geometry set with only the subset that happened to parse.
        -- Discard candidate rows and preserve the prior set for human review.
        IF v_existing > 0 AND v_failed > 0 THEN
            DELETE FROM public.nav_warning_geometries
             WHERE warning_id = v_id
               AND geom_id = ANY (v_new_ids);
            v_kept := 0;
            v_new_ids := '{}';
        ELSIF v_failed > 0 THEN
            -- With no prior geometry, keep accepted zones but force review.
            UPDATE public.nav_warnings
               SET triage_tier = 'B',
                   unplotted_reason = NULL,
                   qa_flags = CASE
                     WHEN COALESCE(qa_flags, '[]'::jsonb) @> '["has_incomplete_zone"]'::jsonb
                       THEN COALESCE(qa_flags, '[]'::jsonb)
                     ELSE COALESCE(qa_flags, '[]'::jsonb) || '["has_incomplete_zone"]'::jsonb
                   END
             WHERE id = v_id;
        END IF;

        -- Replace previous geometries only when every candidate was accepted.
        IF v_kept > 0 THEN
            DELETE FROM public.nav_warning_geometries
             WHERE warning_id = v_id
               AND NOT (geom_id = ANY (v_new_ids));
        END IF;
    END IF;

    -- Tier / geometry consistency after the upsert:
    IF v_kept > 0 THEN
        -- Normal path: fresh geometries exist; if a previous parse had flagged
        -- the warning as preserved, drop the stale flag on a healthy re-parse.
        UPDATE public.nav_warnings
           SET qa_flags = qa_flags - 'geometry_preserved_previous_run'
         WHERE id = v_id
           AND qa_flags @> '["geometry_preserved_previous_run"]';
    ELSIF v_existing > 0 THEN
        -- Preservation path: the incoming parse produced no geometry, but a
        -- previous run stored valid geometries. Preserve the old geometry,
        -- but route the failed re-parse to Tier B for human review.
        UPDATE public.nav_warnings
           SET triage_tier = 'B',
               unplotted_reason = NULL,
               qa_flags = COALESCE(qa_flags, '[]'::jsonb)
                          || '["geometry_preserved_previous_run"]'::jsonb
         WHERE id = v_id;
    ELSIF v_existing = 0 THEN
        -- No accepted or previously stored operational geometry: Tier C is
        -- the only valid publication tier. Preserve a whitelisted reason.
        v_unplotted_reason := NULLIF(v_master->>'unplotted_reason', '');
        IF v_unplotted_reason IS NULL OR v_unplotted_reason NOT IN (
            'no_coordinates', 'parse_failure', 'meta_list', 'text_unavailable',
            'empty_stub', 'cancellation_only', 'truncated_clause',
            'missing_hemisphere', 'duplicate_of', 'validation_failed',
            'no_valid_geometry'
        ) THEN
            v_unplotted_reason := 'no_valid_geometry';
        END IF;
        UPDATE public.nav_warnings
           SET triage_tier = 'C',
               unplotted_reason = v_unplotted_reason
         WHERE id = v_id;
    END IF;

    RETURN v_id;
END;
$func$;
