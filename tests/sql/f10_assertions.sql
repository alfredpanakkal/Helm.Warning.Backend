-- F10 regression assertions. Run only in the disposable PostGIS database.
DO $f10$
DECLARE
    v_verified_id uuid;
    v_edited_id uuid;
    v_superseded_id uuid;
    v_normal_id uuid;
    v_geom_id uuid;
    v_returned_id uuid;
    v_count integer;
    v_revision_count integer;
    v_payload jsonb;
BEGIN
    -- Verified warning with a real PostGIS geometry.
    v_verified_id := public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 VERIFIED 001','navarea','TEST',
        'title','Original verified title','area_text','Original verified area',
        'categories',jsonb_build_array('original'),'severity','high',
        'status','active','triage_tier','B','data_quality','EXPLICIT',
        'parsing_method','RULE','qa_flags',jsonb_build_array('verified_by_admin'),
        'raw_text','Original verified source text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','verified original','feature_type','POINT','buffer_nm',1,
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(10,20))
      ))
    ));
    SELECT geom_id INTO v_geom_id FROM public.nav_warning_geometries
      WHERE warning_id=v_verified_id;

    -- A later scraper parse tries to replace every protected master field and geometry.
    v_payload := jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 VERIFIED 001','navarea','TEST',
        'title','Scraper replacement title','area_text','Scraper replacement area',
        'categories',jsonb_build_array('replacement'),'severity','moderate',
        'status','active','triage_tier','C','data_quality','AMBIGUOUS',
        'parsing_method','AI','qa_flags','[]'::jsonb,
        'raw_text','Replacement source text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','replacement geometry','feature_type','POINT','buffer_nm',99,
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(30,40))
      ))
    );
    v_returned_id := public.upsert_nav_warning(v_payload);
    -- Identical source re-runs update the observation count, not create duplicates.
    PERFORM public.upsert_nav_warning(v_payload);

    -- Run-specific envelope metadata is not part of the source revision.
    -- A new generation/run ID alone must deduplicate to the same review item.
    v_payload := v_payload || jsonb_build_object(
      'run_metadata', jsonb_build_object(
        'generation_id', 'f10-run-002',
        'started_at', '2026-12-27T12:00:00Z',
        'attempt', 2
      )
    );
    PERFORM public.upsert_nav_warning(v_payload);

    -- A genuinely changed source revision must create a second review item.
    v_payload := jsonb_set(v_payload, '{master,title}', to_jsonb('Second source revision'::text));
    v_payload := jsonb_set(v_payload, '{master,raw_text}', to_jsonb('Second source bulletin text'::text));
    PERFORM public.upsert_nav_warning(v_payload);

    SELECT count(*) INTO v_revision_count
      FROM public.nav_warning_source_revisions
     WHERE warning_id=v_verified_id;
    IF v_revision_count <> 2
       OR NOT EXISTS (
         SELECT 1 FROM public.nav_warning_source_revisions
         WHERE warning_id=v_verified_id
           AND incoming_payload #>> '{master,title}'='Scraper replacement title'
           AND seen_count=3 AND review_status='pending'
       )
       OR NOT EXISTS (
         SELECT 1 FROM public.nav_warning_source_revisions
         WHERE warning_id=v_verified_id
           AND incoming_payload #>> '{master,title}'='Second source revision'
           AND seen_count=1 AND review_status='pending'
       ) THEN
      RAISE EXCEPTION 'F10: ignored source revisions were not retained and deduplicated for review';
    END IF;

    IF v_returned_id IS DISTINCT FROM v_verified_id
       OR NOT EXISTS (
         SELECT 1 FROM public.nav_warnings
         WHERE id=v_verified_id
           AND title='Original verified title'
           AND area_text='Original verified area'
           AND categories=ARRAY['original']::text[]
           AND severity='high'
           AND status='active'
           AND triage_tier='B'
           AND qa_flags @> '["verified_by_admin"]'::jsonb
           AND raw_text='Original verified source text'
       )
       OR NOT EXISTS (
         SELECT 1 FROM public.nav_warning_geometries
         WHERE warning_id=v_verified_id AND geom_id=v_geom_id
           AND buffer_nm=1
           AND ST_Equals(geom_postgis::geometry,ST_SetSRID(ST_MakePoint(10,20),4326))
       )
       OR (SELECT count(*) FROM public.nav_warning_geometries
           WHERE warning_id=v_verified_id) <> 1 THEN
      RAISE EXCEPTION 'F10: scraper upsert overwrote a verified warning or its geometry';
    END IF;

    -- The source CANCEL path is a deliberate status-only lifecycle update.
    -- It must still cancel the verified warning without erasing operator data.
    UPDATE public.nav_warnings
       SET status='cancelled',
           status_basis='cancelled_by_cross_reference',
           status_changed_at=now()
     WHERE id=v_verified_id AND status='active';

    IF NOT EXISTS (
      SELECT 1 FROM public.nav_warnings
      WHERE id=v_verified_id
        AND status='cancelled'
        AND status_basis='cancelled_by_cross_reference'
        AND qa_flags @> '["verified_by_admin"]'::jsonb
        AND title='Original verified title'
    ) OR NOT EXISTS (
      SELECT 1 FROM public.nav_warning_geometries
      WHERE warning_id=v_verified_id AND geom_id=v_geom_id
    ) THEN
      RAISE EXCEPTION 'F10: source cancellation of a verified warning was blocked or damaged its data';
    END IF;

    -- Admin-edited records are frozen too.
    v_edited_id := public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 EDITED 001','navarea','TEST',
        'title','Original edited title','status','active','triage_tier','B',
        'data_quality','EXPLICIT','parsing_method','RULE',
        'qa_flags',jsonb_build_array('edited_by_admin'),
        'raw_text','Original edited text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','edited original','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(11,21))
      ))
    ));
    SELECT geom_id INTO v_geom_id FROM public.nav_warning_geometries
      WHERE warning_id=v_edited_id;
    PERFORM public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 EDITED 001','navarea','TEST',
        'title','Scraper changed edited title','status','active','triage_tier','C',
        'data_quality','AMBIGUOUS','parsing_method','AI','qa_flags','[]'::jsonb,
        'raw_text','Scraper changed edited text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','edited replacement','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(31,41))
      ))
    ));
    IF NOT EXISTS (
      SELECT 1 FROM public.nav_warnings
      WHERE id=v_edited_id AND title='Original edited title'
        AND qa_flags @> '["edited_by_admin"]'::jsonb
    ) OR NOT EXISTS (
      SELECT 1 FROM public.nav_warning_geometries
      WHERE warning_id=v_edited_id AND geom_id=v_geom_id
    ) THEN
      RAISE EXCEPTION 'F10: scraper upsert overwrote an admin-edited warning';
    END IF;

    -- Superseded rows cannot be reactivated by a later source parse.
    v_superseded_id := public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 SUPERSEDED 001','navarea','TEST',
        'title','Original superseded title','status','superseded','triage_tier','B',
        'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
        'raw_text','Original superseded text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','superseded original','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(12,22))
      ))
    ));
    SELECT geom_id INTO v_geom_id FROM public.nav_warning_geometries
      WHERE warning_id=v_superseded_id;
    PERFORM public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 SUPERSEDED 001','navarea','TEST',
        'title','Attempted reactivation','status','active','triage_tier','B',
        'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
        'raw_text','Replacement superseded text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','replacement','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(32,42))
      ))
    ));
    IF NOT EXISTS (
      SELECT 1 FROM public.nav_warnings
      WHERE id=v_superseded_id AND status='superseded'
        AND title='Original superseded title'
    ) OR NOT EXISTS (
      SELECT 1 FROM public.nav_warning_geometries
      WHERE warning_id=v_superseded_id AND geom_id=v_geom_id
    ) THEN
      RAISE EXCEPTION 'F10: superseded warning was reactivated or its geometry replaced';
    END IF;

    -- Ordinary warnings remain updatable.
    v_normal_id := public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 ORDINARY 001','navarea','TEST',
        'title','Original ordinary title','status','active','triage_tier','B',
        'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
        'raw_text','Original ordinary text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','ordinary original','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(13,23))
      ))
    ));
    v_returned_id := public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 ORDINARY 001','navarea','TEST',
        'title','Updated ordinary title','status','active','triage_tier','B',
        'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
        'raw_text','Updated ordinary text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','ordinary updated','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(33,43))
      ))
    ));
    IF v_returned_id IS DISTINCT FROM v_normal_id
       OR NOT EXISTS (
         SELECT 1 FROM public.nav_warnings
         WHERE id=v_normal_id AND title='Updated ordinary title'
       )
       OR NOT EXISTS (
         SELECT 1 FROM public.nav_warning_geometries
         WHERE warning_id=v_normal_id AND zone_label='ordinary updated'
       ) THEN
      RAISE EXCEPTION 'F10: ordinary warning upsert stopped updating';
    END IF;

    -- Terminal lifecycle states must not be reopened by an active scraper payload.
    v_payload := jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','F10 CANCELLED 001','navarea','TEST',
        'title','Original cancelled title','status','active','status_basis','seed',
        'triage_tier','C','data_quality','EXPLICIT','parsing_method','RULE',
        'qa_flags','[]'::jsonb,'raw_text','Original cancelled text','source_id','f10-test'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','original cancelled','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(11,21))
      ))
    );
    v_returned_id := public.upsert_nav_warning(v_payload);
    UPDATE public.nav_warnings
       SET status='cancelled', status_basis='cancelled_by_cross_reference',
           status_changed_at=now()
     WHERE id=v_returned_id;
    v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Scraper reopened cancelled'::text));
    v_payload := jsonb_set(v_payload,'{master,status}',to_jsonb('active'::text));
    PERFORM public.upsert_nav_warning(v_payload);

    v_payload := jsonb_set(v_payload,'{master,canonical_id}',to_jsonb('F10 EXPIRED 001'::text));
    v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Original expired title'::text));
    v_returned_id := public.upsert_nav_warning(v_payload);
    UPDATE public.nav_warnings
       SET status='expired', status_basis='expired_by_validity',
           status_changed_at=now()
     WHERE id=v_returned_id;
    v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Scraper reopened expired'::text));
    v_payload := jsonb_set(v_payload,'{master,status}',to_jsonb('active'::text));
    PERFORM public.upsert_nav_warning(v_payload);

    IF NOT EXISTS (
      SELECT 1 FROM public.nav_warnings
      WHERE canonical_id='F10 CANCELLED 001'
        AND status='cancelled'
        AND status_basis='cancelled_by_cross_reference'
        AND title='Original cancelled title'
    ) OR NOT EXISTS (
      SELECT 1 FROM public.nav_warnings
      WHERE canonical_id='F10 EXPIRED 001'
        AND status='expired'
        AND status_basis='expired_by_validity'
        AND title='Original expired title'
    ) OR (
      SELECT count(*) FROM public.nav_warning_source_revisions r
      JOIN public.nav_warnings w ON w.id=r.warning_id
      WHERE w.canonical_id IN ('F10 CANCELLED 001','F10 EXPIRED 001')
        AND r.review_status='pending'
    ) <> 2 THEN
      RAISE EXCEPTION 'F10: active scraper payload reopened a cancelled or expired warning, or was not queued';
    END IF;
END;
$f10$;


-- Reversal restores the exact prior status basis and marks (does not delete)
-- the cancellation ledger row. Consumers must treat reversed_at IS NOT NULL
-- as a reversed/inactive ledger event.
DO $reversal$
DECLARE
  v_target uuid;
  v_source uuid;
  v_cancel_id uuid;
  v_cancel_audit uuid;
  v_reverse_audit uuid;
BEGIN
  v_target := public.upsert_nav_warning(jsonb_build_object(
    'master',jsonb_build_object(
      'canonical_id','F10 REVERSAL TARGET','navarea','TEST',
      'title','Reversal target','status','active','triage_tier','C',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'raw_text','Target source','source_id','f10-test'
    ),'geometries','[]'::jsonb
  ));
  v_source := public.upsert_nav_warning(jsonb_build_object(
    'master',jsonb_build_object(
      'canonical_id','F10 REVERSAL SOURCE','navarea','TEST',
      'title','Reversal source','status','active','triage_tier','C',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'raw_text','CANCEL NAVAREA TEST 001/26','source_id','f10-test'
    ),'geometries','[]'::jsonb
  ));
  UPDATE public.nav_warnings
     SET status_basis='pre-existing_manual_basis'
   WHERE id=v_target;

  INSERT INTO public.nav_warning_cancellations
    (cancelling_warning_id,target_canonical_id,target_warning_id,
     cancellation_type,paragraph_ref)
  VALUES (v_source,'F10 REVERSAL TARGET',v_target,'EXPLICIT_NOTICE','2')
  RETURNING id INTO v_cancel_id;

  INSERT INTO public.nav_warning_audits
    (warning_id,operator_id,previous_tier,new_tier,action,reason,signature_hash,diff_patch)
  SELECT v_target,'f10-test-reviewer',triage_tier,triage_tier,'CANCEL',
    'Disposable reversal test',md5(v_target::text||v_cancel_id::text),
    jsonb_build_object(
      'batch_id','F10_REVERSAL_TEST',
      'cancellation_id',v_cancel_id,
      'previous_status',status,
      'previous_status_basis',status_basis,
      'applied_status','cancelled',
      'applied_status_basis','cancelled_by_cross_reference'
    )
  FROM public.nav_warnings WHERE id=v_target
  RETURNING audit_id INTO v_cancel_audit;

  UPDATE public.nav_warnings
     SET status='cancelled',status_basis='cancelled_by_cross_reference',
         status_changed_at=now()
   WHERE id=v_target AND status='active';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reversal test: cancellation transition failed';
  END IF;

  -- Reverse only if the row still has this batch's exact applied state.
  INSERT INTO public.nav_warning_audits
    (warning_id,operator_id,previous_tier,new_tier,action,reason,signature_hash,diff_patch)
  SELECT v_target,'f10-test-reviewer',w.triage_tier,w.triage_tier,'REVERSE_CANCEL',
    'Disposable reversal test',md5(v_target::text||v_cancel_audit::text||'reverse'),
    jsonb_build_object('batch_id','F10_REVERSAL_TEST',
      'reversed_cancellation_id',v_cancel_id,
      'restored_status',a.diff_patch->>'previous_status',
      'restored_status_basis',a.diff_patch->>'previous_status_basis')
  FROM public.nav_warning_audits a
  JOIN public.nav_warnings w ON w.id=v_target
  WHERE a.audit_id=v_cancel_audit
  RETURNING audit_id INTO v_reverse_audit;

  UPDATE public.nav_warnings w
     SET status=a.diff_patch->>'previous_status',
         status_basis=a.diff_patch->>'previous_status_basis',
         status_changed_at=now(),updated_at=now()
    FROM public.nav_warning_audits a
   WHERE a.audit_id=v_cancel_audit
     AND w.id=a.warning_id
     AND w.status=a.diff_patch->>'applied_status'
     AND w.status_basis=a.diff_patch->>'applied_status_basis';

  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM public.nav_warnings
    WHERE id=v_target AND status='active'
      AND status_basis='pre-existing_manual_basis'
  ) THEN
    RAISE EXCEPTION 'Reversal test: previous status/basis not restored exactly';
  END IF;

  UPDATE public.nav_warning_cancellations
     SET reversed_at=now(),reversed_by='f10-test-reviewer',
         reversal_reason='Test reversal',
         reversal_audit_id=v_reverse_audit
   WHERE id=v_cancel_id AND reversed_at IS NULL;

  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM public.nav_warning_cancellations
    WHERE id=v_cancel_id AND reversed_at IS NOT NULL
      AND reversed_by='f10-test-reviewer'
      AND reversal_audit_id=v_reverse_audit
  ) OR EXISTS (
    SELECT 1 FROM public.nav_warning_cancellations
    WHERE id=v_cancel_id AND reversed_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Reversal test: cancellation ledger row was not marked reversed';
  END IF;
END;
$reversal$;


-- Apply/reverse a 23-row batch on the Production-shaped disposable schema.
-- This exercises the actual constraints, FKs, upsert function, and ledger
-- reversal columns. The database is synthetic and disposable.
CREATE TEMP TABLE _f10_cancel_batch (
  target_canonical_id text PRIMARY KEY,
  source_canonical_id text NOT NULL,
  previous_basis text NOT NULL
);

INSERT INTO _f10_cancel_batch
SELECT 'F10 BATCH TARGET '||n,
       'F10 BATCH SOURCE '||n,
       'previous_basis_'||n
FROM generate_series(1,23) AS n;

INSERT INTO public.nav_warnings
  (canonical_id,navarea,source_id,title,raw_text,status,status_basis)
SELECT target_canonical_id,'TEST','f10-batch-test','Batch target','Synthetic target','active',previous_basis
FROM _f10_cancel_batch
UNION ALL
SELECT source_canonical_id,'TEST','f10-batch-test','Batch source',
       'CANCEL '||target_canonical_id,'active',NULL
FROM _f10_cancel_batch;

DO $batch_apply_reverse$
DECLARE
  v_reviewer text;
  v_placeholder_rejected boolean := false;
  v_count integer;
BEGIN
  PERFORM set_config('app.navarea_cancel_reviewer_id','REPLACE_WITH_REAL_REVIEWER_ID',true);
  v_reviewer := NULLIF(btrim(current_setting('app.navarea_cancel_reviewer_id',true)),'');
  IF v_reviewer IS NULL
     OR upper(v_reviewer) IN ('REPLACE_WITH_REAL_REVIEWER_ID','TODO','UNKNOWN','PLACEHOLDER')
     OR length(v_reviewer) < 3
     OR length(v_reviewer) > 128 THEN
    v_placeholder_rejected := true;
  END IF;
  IF NOT v_placeholder_rejected THEN
    RAISE EXCEPTION 'Cancellation batch accepted a placeholder reviewer ID';
  END IF;

  PERFORM set_config('app.navarea_cancel_reviewer_id','f10-test-reviewer',true);
  v_reviewer := current_setting('app.navarea_cancel_reviewer_id',true);

  WITH ins AS (
    INSERT INTO public.nav_warning_cancellations
      (cancelling_warning_id,target_canonical_id,target_warning_id,
       cancellation_type,paragraph_ref)
    SELECT s.id,t.canonical_id,t.id,'EXPLICIT_NOTICE','2'
    FROM _f10_cancel_batch m
    JOIN public.nav_warnings t ON t.canonical_id=m.target_canonical_id
    JOIN public.nav_warnings s ON s.canonical_id=m.source_canonical_id
    RETURNING id,target_warning_id,target_canonical_id
  )
  INSERT INTO public.nav_warning_audits
    (warning_id,operator_id,previous_tier,new_tier,action,reason,signature_hash,diff_patch)
  SELECT t.id,v_reviewer,t.triage_tier,t.triage_tier,'CANCEL',
    '23-row disposable batch test',md5(t.id::text||ins.id::text),
    jsonb_build_object(
      'batch_id','F10_23_ROW_TEST',
      'cancellation_id',ins.id,
      'previous_status',t.status,
      'previous_status_basis',t.status_basis,
      'applied_status','cancelled',
      'applied_status_basis','cancelled_by_cross_reference',
      'source_canonical_id',s.canonical_id,
      'source_hash',md5(s.raw_text)
    )
  FROM ins
  JOIN public.nav_warnings t ON t.id=ins.target_warning_id
  JOIN _f10_cancel_batch m ON m.target_canonical_id=ins.target_canonical_id
  JOIN public.nav_warnings s ON s.canonical_id=m.source_canonical_id;

  UPDATE public.nav_warnings t
     SET status='cancelled',status_basis='cancelled_by_cross_reference',
         status_changed_at=now(),updated_at=now()
    FROM _f10_cancel_batch m
   WHERE t.canonical_id=m.target_canonical_id AND t.status='active';
  GET DIAGNOSTICS v_count=ROW_COUNT;
  IF v_count<>23 THEN
    RAISE EXCEPTION '23-row apply expected 23 status changes, got %',v_count;
  END IF;

  SELECT count(*) INTO v_count
  FROM public.nav_warning_cancellations nc
  JOIN _f10_cancel_batch m ON m.target_canonical_id=nc.target_canonical_id
  WHERE nc.reversed_at IS NULL;
  IF v_count<>23 THEN
    RAISE EXCEPTION '23-row apply expected 23 effective ledger rows, got %',v_count;
  END IF;

  -- Restore the exact previous status AND status_basis from each apply audit.
  UPDATE public.nav_warnings t
     SET status=a.diff_patch->>'previous_status',
         status_basis=a.diff_patch->>'previous_status_basis',
         status_changed_at=now(),updated_at=now()
    FROM public.nav_warning_audits a
   WHERE a.warning_id=t.id
     AND a.action='CANCEL'
     AND a.diff_patch->>'batch_id'='F10_23_ROW_TEST'
     AND t.status=a.diff_patch->>'applied_status'
     AND t.status_basis=a.diff_patch->>'applied_status_basis';
  GET DIAGNOSTICS v_count=ROW_COUNT;
  IF v_count<>23 THEN
    RAISE EXCEPTION '23-row reversal expected 23 status restorations, got %',v_count;
  END IF;

  -- Append reversal audit events and link each event to its original ledger row.
  WITH rev AS (
    INSERT INTO public.nav_warning_audits
      (warning_id,operator_id,previous_tier,new_tier,action,reason,signature_hash,diff_patch)
    SELECT t.id,v_reviewer,t.triage_tier,t.triage_tier,'REVERSE_CANCEL',
      '23-row disposable batch reversal',md5(t.id::text||a.audit_id::text||'reverse'),
      jsonb_build_object(
        'batch_id','F10_23_ROW_TEST',
        'reversed_cancellation_id',a.diff_patch->'cancellation_id',
        'restored_status',t.status,
        'restored_status_basis',t.status_basis
      )
    FROM public.nav_warning_audits a
    JOIN public.nav_warnings t ON t.id=a.warning_id
    WHERE a.action='CANCEL'
      AND a.diff_patch->>'batch_id'='F10_23_ROW_TEST'
    RETURNING audit_id,(diff_patch->>'reversed_cancellation_id')::uuid AS cancellation_id
  )
  UPDATE public.nav_warning_cancellations nc
     SET reversed_at=now(),reversed_by=v_reviewer,
         reversal_reason='23-row disposable batch reversal',
         reversal_audit_id=rev.audit_id
    FROM rev
   WHERE nc.id=rev.cancellation_id AND nc.reversed_at IS NULL;
  GET DIAGNOSTICS v_count=ROW_COUNT;
  IF v_count<>23 THEN
    RAISE EXCEPTION '23-row reversal expected 23 ledger markers, got %',v_count;
  END IF;

  SELECT count(*) INTO v_count
  FROM public.nav_warnings t
  JOIN _f10_cancel_batch m ON m.target_canonical_id=t.canonical_id
  WHERE t.status='active' AND t.status_basis=m.previous_basis;
  IF v_count<>23 THEN
    RAISE EXCEPTION '23-row reversal failed to restore exact previous status_basis: %',v_count;
  END IF;

  SELECT count(*) INTO v_count
  FROM public.nav_warning_cancellations nc
  JOIN _f10_cancel_batch m ON m.target_canonical_id=nc.target_canonical_id
  WHERE nc.reversed_at IS NOT NULL
    AND nc.reversed_by=v_reviewer
    AND nc.reversal_audit_id IS NOT NULL;
  IF v_count<>23 THEN
    RAISE EXCEPTION '23-row reversal expected 23 marked ledger rows, got %',v_count;
  END IF;
END;
$batch_apply_reverse$;

SELECT 'F10 PostGIS assertions passed' AS result;


-- Lifecycle reopening contract: snapshot absence is reversible when the
-- source lists the warning again; explicit cancellation remains terminal;
-- expiry requires a strictly later, future valid_to from the source.
DO $lifecycle_reopen$
DECLARE
  v_snapshot uuid;
  v_explicit uuid;
  v_expired_extend uuid;
  v_expired_same uuid;
  v_payload jsonb;
BEGIN
  v_payload := jsonb_build_object(
    'master',jsonb_build_object(
      'canonical_id','LIFECYCLE SNAPSHOT REOPEN 001','navarea','TEST','source_id','lifecycle-test','raw_text','Lifecycle test source notice',
      'title','Before snapshot absence','status','active','triage_tier','C',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'valid_to',(now() + interval '2 days')::text
    ), 'geometries','[]'::jsonb
  );
  v_snapshot := public.upsert_nav_warning(v_payload);
  UPDATE public.nav_warnings SET status='cancelled',
    status_basis='source_absence_verified_snapshot' WHERE id=v_snapshot;
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Reappeared in source'::text));
  PERFORM public.upsert_nav_warning(v_payload);
  IF NOT EXISTS (SELECT 1 FROM public.nav_warnings WHERE id=v_snapshot
      AND status='active' AND status_basis IS NULL AND title='Reappeared in source') THEN
    RAISE EXCEPTION 'snapshot-absence cancellation did not reopen on source reappearance';
  END IF;

  v_payload := jsonb_set(v_payload,'{master,canonical_id}',to_jsonb('LIFECYCLE EXPLICIT CLOSED 001'::text));
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Before explicit cancellation'::text));
  v_explicit := public.upsert_nav_warning(v_payload);
  UPDATE public.nav_warnings SET status='cancelled',
    status_basis='cancelled_by_cross_reference' WHERE id=v_explicit;
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Must stay explicitly cancelled'::text));
  PERFORM public.upsert_nav_warning(v_payload);
  IF NOT EXISTS (SELECT 1 FROM public.nav_warnings WHERE id=v_explicit
      AND status='cancelled' AND status_basis='cancelled_by_cross_reference'
      AND title='Before explicit cancellation') THEN
    RAISE EXCEPTION 'explicit cross-reference cancellation was reopened';
  END IF;

  v_payload := jsonb_set(v_payload,'{master,canonical_id}',to_jsonb('LIFECYCLE EXPIRED EXTENSION 001'::text));
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Before expiry'::text));
  v_payload := jsonb_set(v_payload,'{master,valid_to}',to_jsonb((now() - interval '1 day')::text));
  v_expired_extend := public.upsert_nav_warning(v_payload);
  UPDATE public.nav_warnings SET status='expired', status_basis='expired_by_validity'
    WHERE id=v_expired_extend;
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Validity genuinely extended'::text));
  v_payload := jsonb_set(v_payload,'{master,valid_to}',to_jsonb((now() + interval '7 days')::text));
  PERFORM public.upsert_nav_warning(v_payload);
  IF NOT EXISTS (SELECT 1 FROM public.nav_warnings WHERE id=v_expired_extend
      AND status='active' AND status_basis IS NULL AND title='Validity genuinely extended'
      AND valid_to > now()) THEN
    RAISE EXCEPTION 'genuine future validity extension did not reopen expired warning';
  END IF;

  v_payload := jsonb_set(v_payload,'{master,canonical_id}',to_jsonb('LIFECYCLE EXPIRED NO EXTENSION 001'::text));
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Before non-extension'::text));
  v_payload := jsonb_set(v_payload,'{master,valid_to}',to_jsonb((now() - interval '1 day')::text));
  v_expired_same := public.upsert_nav_warning(v_payload);
  UPDATE public.nav_warnings SET status='expired', status_basis='expired_by_validity'
    WHERE id=v_expired_same;
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Must remain expired'::text));
  PERFORM public.upsert_nav_warning(v_payload);
  IF NOT EXISTS (SELECT 1 FROM public.nav_warnings WHERE id=v_expired_same
      AND status='expired' AND title='Before non-extension') THEN
    RAISE EXCEPTION 'expired warning reopened without a genuine validity extension';
  END IF;
END;
$lifecycle_reopen$;
