-- Executable B4 publication, geometry lifecycle, and caller-RLS assertions.
-- Runs only against the disposable database created by b4_bootstrap.sql.

DO $b4_tests$
DECLARE
  v_id uuid;
  v_old_geom_id uuid;
  v_new_geom_id uuid;
  v_count integer;
  v_failed boolean;
  v_text text;
BEGIN
  -- A: clean operational polygon is Tier A.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST POLYGON 001','navarea','TEST',
      'title','clean polygon','status','active','triage_tier','A',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','moderate','categories',jsonb_build_array('test')
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','polygon','feature_type','POLYGON','buffer_nm',0,
      'geojson',jsonb_build_object('type','Polygon','coordinates',
        jsonb_build_array(jsonb_build_array(
          jsonb_build_array(10,20),jsonb_build_array(11,20),
          jsonb_build_array(11,21),jsonb_build_array(10,21),
          jsonb_build_array(10,20)
        )))
    ))
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'A'
     OR (SELECT count(*) FROM public.nav_warning_geometries WHERE warning_id=v_id) <> 1 THEN
    RAISE EXCEPTION 'A: clean polygon was not published as Tier A';
  END IF;

  -- B: corridor clearance is persisted, not merely present in the Python payload.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST CORRIDOR 001','navarea','TEST',
      'title','clean corridor','status','active','triage_tier','A',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','moderate'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','corridor','feature_type','CORRIDOR','buffer_nm',0,
      'corridor_clearance_nm',2.5,
      'geojson',jsonb_build_object('type','LineString','coordinates',
        jsonb_build_array(jsonb_build_array(30,10),jsonb_build_array(31,11)))
    ))
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'A'
     OR (SELECT corridor_clearance_nm FROM public.nav_warning_geometries WHERE warning_id=v_id) <> 2.5
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warnings_active_spatial
       WHERE canonical_id='B4 TEST CORRIDOR 001' AND corridor_clearance_nm=2.5
     ) THEN
    RAISE EXCEPTION 'B: corridor Tier A or clearance persistence failed';
  END IF;

  -- C: sweep geometry and all sweep metadata are persisted.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST SWEEP 001','navarea','TEST',
      'title','clean sweep','status','active','triage_tier','A',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','moderate'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','sweep','feature_type','SWEEP_ARC','buffer_nm',0,
      'sweep_radius_nm',12.0,'sweep_start_azimuth',270.0,'sweep_end_azimuth',20.0,
      'geojson',jsonb_build_object('type','Polygon','coordinates',
        jsonb_build_array(jsonb_build_array(
          jsonb_build_array(40,10),jsonb_build_array(41,10),
          jsonb_build_array(41,11),jsonb_build_array(40,11),
          jsonb_build_array(40,10)
        )))
    ))
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'A'
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warning_geometries
       WHERE warning_id=v_id AND sweep_radius_nm=12.0
         AND sweep_start_azimuth=270.0 AND sweep_end_azimuth=20.0
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warnings_active_spatial
       WHERE canonical_id='B4 TEST SWEEP 001' AND sweep_radius_nm=12.0
         AND sweep_start_azimuth=270.0 AND sweep_end_azimuth=20.0
     ) THEN
    RAISE EXCEPTION 'C: sweep Tier A or metadata persistence failed';
  END IF;

  -- D: incomplete zone with valid geometry is Tier B, not Tier C.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST INCOMPLETE 001','navarea','TEST',
      'title','incomplete zone','status','active','triage_tier','B',
      'data_quality','AMBIGUOUS','parsing_method','RULE',
      'qa_flags',jsonb_build_array('has_incomplete_zone'),'severity','moderate'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','known sub-zone','feature_type','POLYGON',
      'geojson',jsonb_build_object('type','Polygon','coordinates',
        jsonb_build_array(jsonb_build_array(
          jsonb_build_array(50,10),jsonb_build_array(51,10),
          jsonb_build_array(51,11),jsonb_build_array(50,11),
          jsonb_build_array(50,10)
        )))
    ))
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'B'
     OR (SELECT count(*) FROM public.nav_warning_geometries WHERE warning_id=v_id) <> 1 THEN
    RAISE EXCEPTION 'D: incomplete valid geometry was not retained in Tier B';
  END IF;

  -- E: repaired geometry is routed to Tier B.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST REPAIRED 001','navarea','TEST',
      'title','repaired geometry','status','active','triage_tier','B',
      'data_quality','EXPLICIT','parsing_method','RULE',
      'qa_flags',jsonb_build_array('has_repairs'),'severity','moderate'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','repaired point','feature_type','POINT',
      'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(60,10))
    ))
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'B' THEN
    RAISE EXCEPTION 'E: repaired geometry was not routed to Tier B';
  END IF;

  -- F: a truly geometry-less Tier-A candidate is demoted to Tier C.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST NO GEOMETRY 001','navarea','TEST',
      'title','no geometry','status','active','triage_tier','B',
      'data_quality','AMBIGUOUS','parsing_method','RULE','qa_flags',jsonb_build_array('has_incomplete_zone'),
      'severity','moderate'
    ),
    'geometries',jsonb_build_array()
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'C'
     OR (SELECT unplotted_reason FROM public.nav_warnings WHERE id=v_id) <> 'no_valid_geometry'
     OR (SELECT count(*) FROM public.nav_warning_geometries WHERE warning_id=v_id) <> 0 THEN
    RAISE EXCEPTION 'F: geometry-less warning did not become Tier C';
  END IF;

  -- I: partial invalid input with no prior geometry keeps accepted zones but requires review.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST PARTIAL NO PRIOR 001','navarea','TEST',
      'title','partial geometry without prior set','status','active','triage_tier','A',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','moderate'
    ),
    'geometries',jsonb_build_array(
      jsonb_build_object(
        'zone_label','accepted zone','feature_type','POINT','buffer_nm',1,
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(14,24))
      ),
      jsonb_build_object(
        'zone_label','invalid zone','feature_type','POINT',
        'geojson',jsonb_build_object('type','NotAGeometry','coordinates',jsonb_build_array())
      )
    )
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'B'
     OR (SELECT count(*) FROM public.nav_warning_geometries WHERE warning_id=v_id) <> 1
     OR NOT ((SELECT qa_flags FROM public.nav_warnings WHERE id=v_id) @> '["has_incomplete_zone"]'::jsonb) THEN
    RAISE EXCEPTION 'I: partial geometry without a prior set was not retained for Tier-B review';
  END IF;

  -- J: when every candidate is invalid and no prior geometry exists, quarantine as Tier C.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST ALL INVALID NO PRIOR 001','navarea','TEST',
      'title','all invalid geometry without prior set','status','active','triage_tier','A',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','moderate'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','invalid zone','feature_type','POINT',
      'geojson',jsonb_build_object('type','NotAGeometry','coordinates',jsonb_build_array())
    ))
  ));
  IF (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'C'
     OR (SELECT unplotted_reason FROM public.nav_warnings WHERE id=v_id) <> 'no_valid_geometry'
     OR (SELECT count(*) FROM public.nav_warning_geometries WHERE warning_id=v_id) <> 0 THEN
    RAISE EXCEPTION 'J: all-invalid geometry without a prior set was not quarantined as Tier C';
  END IF;

  -- G: a partially invalid replacement must preserve all previous geometry.
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST PRESERVE 001','navarea','TEST',
      'title','original geometry','status','active','triage_tier','A',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','moderate'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','original','feature_type','POINT','buffer_nm',1,
      'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(10,20))
    ))
  ));
  SELECT geom_id INTO v_old_geom_id FROM public.nav_warning_geometries WHERE warning_id=v_id;

  PERFORM public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST PRESERVE 001','navarea','TEST',
      'title','partially invalid replacement','status','active','triage_tier','B',
      'data_quality','AMBIGUOUS','parsing_method','RULE',
      'qa_flags',jsonb_build_array('has_incomplete_zone'),'severity','moderate'
    ),
    'geometries',jsonb_build_array(
      jsonb_build_object(
        'zone_label','candidate replacement','feature_type','POINT','buffer_nm',2,
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(11,21))
      ),
      jsonb_build_object(
        'zone_label','invalid candidate','feature_type','POINT','buffer_nm',3,
        'geojson',jsonb_build_object('type','NotAGeometry','coordinates',jsonb_build_array())
      )
    )
  ));
  SELECT count(*) INTO v_count FROM public.nav_warning_geometries WHERE warning_id=v_id;
  IF v_count <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warning_geometries
       WHERE warning_id=v_id AND geom_id=v_old_geom_id AND buffer_nm=1
         AND ST_Equals(geom_postgis::geometry, ST_SetSRID(ST_MakePoint(10,20),4326))
     )
     OR (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'B'
     OR NOT ((SELECT qa_flags FROM public.nav_warnings WHERE id=v_id) @> '["geometry_preserved_previous_run"]'::jsonb) THEN
    RAISE EXCEPTION 'G: invalid partial replacement overwrote or partially replaced prior valid geometry';
  END IF;

  -- H: a healthy re-parse atomically replaces old geometry and clears preservation state.
  PERFORM public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST PRESERVE 001','navarea','TEST',
      'title','healthy replacement','status','active','triage_tier','A',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','high'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','healthy replacement','feature_type','POINT','buffer_nm',3,
      'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(12,22))
    ))
  ));
  SELECT geom_id INTO v_new_geom_id FROM public.nav_warning_geometries WHERE warning_id=v_id;
  IF v_new_geom_id IS NULL OR v_new_geom_id=v_old_geom_id
     OR (SELECT count(*) FROM public.nav_warning_geometries WHERE warning_id=v_id) <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warning_geometries
       WHERE warning_id=v_id AND buffer_nm=3
         AND ST_Equals(geom_postgis::geometry, ST_SetSRID(ST_MakePoint(12,22),4326))
     )
     OR (SELECT triage_tier FROM public.nav_warnings WHERE id=v_id) <> 'A'
     OR ((SELECT qa_flags FROM public.nav_warnings WHERE id=v_id) @> '["geometry_preserved_previous_run"]'::jsonb) THEN
    RAISE EXCEPTION 'H: healthy replacement did not atomically replace geometry and clear preservation flag';
  END IF;

  -- Failed master update must roll back without changing the previous valid geometry.
  v_failed := false;
  BEGIN
    PERFORM public.upsert_nav_warning(jsonb_build_object(
      'master', jsonb_build_object(
        'canonical_id','B4 TEST PRESERVE 001','navarea','TEST',
        'title','must roll back','status','not-a-status','triage_tier','A',
        'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
        'severity','moderate'
      ),
      'geometries',jsonb_build_array(jsonb_build_object(
        'zone_label','must not commit','feature_type','POINT',
        'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(13,23))
      ))
    ));
  EXCEPTION WHEN check_violation THEN
    v_failed := true;
  END;
  IF NOT v_failed
     OR (SELECT title FROM public.nav_warnings WHERE id=v_id) <> 'healthy replacement'
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warning_geometries
       WHERE warning_id=v_id AND geom_id=v_new_geom_id
         AND ST_Equals(geom_postgis::geometry, ST_SetSRID(ST_MakePoint(12,22),4326))
     ) THEN
    RAISE EXCEPTION 'RPC failure did not roll back master and geometry state atomically';
  END IF;

  -- A superseded Tier-B warning remains in the operator review queue.
  PERFORM public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 TEST SUPERSEDED 001','navarea','TEST',
      'title','superseded review','status','superseded','triage_tier','B',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'severity','moderate'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','superseded','feature_type','POINT',
      'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(70,10))
    ))
  ));

  IF NOT EXISTS (SELECT 1 FROM public.nav_warnings_active_spatial WHERE canonical_id='B4 TEST POLYGON 001') THEN
    RAISE EXCEPTION 'Active-spatial publication contract failed';
  END IF;

  -- Both views must remain security-invoker after all later CREATE OR REPLACE VIEW migrations.
  IF NOT COALESCE((
       SELECT reloptions @> ARRAY['security_invoker=true']
       FROM pg_class WHERE oid='public.nav_warnings_active_spatial'::regclass
     ), false)
     OR NOT COALESCE((
       SELECT reloptions @> ARRAY['security_invoker=true']
       FROM pg_class WHERE oid='public.nav_warnings_review_queue'::regclass
     ), false)
     OR NOT COALESCE((
       SELECT reloptions @> ARRAY['security_invoker=true']
       FROM pg_class WHERE oid='public.nav_warnings_archive'::regclass
     ), false)
     OR NOT COALESCE((
       SELECT reloptions @> ARRAY['security_invoker=true']
       FROM pg_class WHERE oid='public.nav_warnings_unverified_spatial'::regclass
     ), false) THEN
    RAISE EXCEPTION 'A public warning view is missing security_invoker=true';
  END IF;
END;
$b4_tests$;

-- F10: the later B4 function must preserve protected records and retain
-- changed source revisions for trusted review without exposing the inbox publicly.
DO $f10_guard$
DECLARE
  v_id uuid;
  v_geom_id uuid;
  v_payload jsonb;
  v_count integer;
BEGIN
  v_id := public.upsert_nav_warning(jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 F10 VERIFIED 001','navarea','TEST',
      'title','Original verified warning','status','active','triage_tier','B',
      'data_quality','EXPLICIT','parsing_method','RULE',
      'qa_flags',jsonb_build_array('verified_by_admin'),
      'severity','high','raw_text','Original source text','source_id','f10-b4-test'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','original','feature_type','POINT','buffer_nm',1,
      'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(15,25))
    ))
  ));
  SELECT geom_id INTO v_geom_id
    FROM public.nav_warning_geometries WHERE warning_id=v_id;

  v_payload := jsonb_build_object(
    'master', jsonb_build_object(
      'canonical_id','B4 F10 VERIFIED 001','navarea','TEST',
      'title','Ignored source revision','status','active','triage_tier','C',
      'data_quality','AMBIGUOUS','parsing_method','AI','qa_flags','[]'::jsonb,
      'severity','moderate','raw_text','Changed source text','source_id','f10-b4-test'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','ignored replacement','feature_type','POINT','buffer_nm',9,
      'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(35,45))
    ))
  );

  PERFORM public.upsert_nav_warning(v_payload);
  PERFORM public.upsert_nav_warning(v_payload);

  -- A run/generation envelope change alone must deduplicate to the same
  -- source revision; it is stored in the payload but excluded from the hash.
  v_payload := v_payload || jsonb_build_object(
    'run_metadata', jsonb_build_object(
      'generation_id', 'b4-run-002',
      'started_at', '2026-12-27T12:00:00Z',
      'attempt', 2
    )
  );
  PERFORM public.upsert_nav_warning(v_payload);

  SELECT count(*) INTO v_count
    FROM public.nav_warning_source_revisions
   WHERE warning_id=v_id;
  IF v_count <> 1
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warning_source_revisions
       WHERE warning_id=v_id
         AND incoming_payload #>> '{master,title}'='Ignored source revision'
         AND seen_count=3 AND review_status='pending'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warnings
       WHERE id=v_id AND title='Original verified warning'
         AND qa_flags @> '["verified_by_admin"]'::jsonb
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.nav_warning_geometries
       WHERE warning_id=v_id AND geom_id=v_geom_id AND buffer_nm=1
         AND ST_Equals(geom_postgis::geometry,ST_SetSRID(ST_MakePoint(15,25),4326))
     ) THEN
    RAISE EXCEPTION 'F10 guard: B4 replacement lost protection or revision inbox behavior';
  END IF;

  -- Lifecycle cancellation remains an independent status-only transition.
  UPDATE public.nav_warnings
     SET status='cancelled',
         status_basis='cancelled_by_cross_reference',
         status_changed_at=now()
   WHERE id=v_id AND status='active';

  IF NOT EXISTS (
    SELECT 1 FROM public.nav_warnings
    WHERE id=v_id AND status='cancelled'
      AND title='Original verified warning'
      AND qa_flags @> '["verified_by_admin"]'::jsonb
  ) OR NOT EXISTS (
    SELECT 1 FROM public.nav_warning_geometries
    WHERE warning_id=v_id AND geom_id=v_geom_id
  ) THEN
    RAISE EXCEPTION 'F10 guard: verified source cancellation did not preserve protected fields';
  END IF;

  IF has_table_privilege('anon','public.nav_warning_source_revisions','SELECT')
     OR has_table_privilege('authenticated','public.nav_warning_source_revisions','SELECT')
     OR NOT has_table_privilege('service_role','public.nav_warning_source_revisions','SELECT') THEN
    RAISE EXCEPTION 'F10 guard: source revision inbox access is not restricted';
  END IF;
END;
$f10_guard$;

-- Anonymous users cannot access the private review queue, but public map and
-- archive views retain their existing read contract.
DO $public_grants$
BEGIN
  IF has_table_privilege('anon', 'public.nav_warnings_review_queue', 'SELECT') THEN
    RAISE EXCEPTION 'anon still has SELECT on the private review queue';
  END IF;
  IF NOT has_table_privilege('anon', 'public.nav_warnings_active_spatial', 'SELECT')
     OR NOT has_table_privilege('anon', 'public.nav_warnings_unverified_spatial', 'SELECT')
     OR NOT has_table_privilege('anon', 'public.nav_warnings_archive', 'SELECT') THEN
    RAISE EXCEPTION 'public active/unverified/archive view grants were broken';
  END IF;
END;
$public_grants$;

BEGIN;
SET LOCAL ROLE anon;
DO $anon$
DECLARE
  v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.nav_warnings_active_spatial;
  IF v_count < 1 THEN
    RAISE EXCEPTION 'anon lost access to active Tier-A spatial warnings';
  END IF;
  SELECT count(*) INTO v_count FROM public.nav_warnings_unverified_spatial;
  IF v_count < 1 THEN
    RAISE EXCEPTION 'anon lost the existing unverified-spatial view contract';
  END IF;
  PERFORM count(*) FROM public.nav_warnings_archive;
END;
$anon$;
ROLLBACK;

-- Authenticated non-admin users must not see the private review queue.
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{}';
DO $authenticated$
DECLARE
  v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.nav_warnings_review_queue;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'non-admin authenticated user can read % review queue rows', v_count;
  END IF;
END;
$authenticated$;
ROLLBACK;

-- An authenticated admin retains the operator review-queue access contract.
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{"app_metadata":{"role":"admin"}}';
DO $admin$
DECLARE
  v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.nav_warnings_review_queue;
  IF v_count < 2 THEN
    RAISE EXCEPTION 'admin review queue lost expected rows; visible=%', v_count;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.nav_warnings_review_queue
    WHERE canonical_id='B4 TEST SUPERSEDED 001' AND status='superseded'
  ) THEN
    RAISE EXCEPTION 'admin review queue omitted a superseded Tier-B warning';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.nav_warnings_review_queue
    WHERE canonical_id='B4 TEST INCOMPLETE 001'
      AND parsing_method='RULE'
      AND qa_flags @> '["has_incomplete_zone"]'::jsonb
      AND id=warning_id
  ) THEN
    RAISE EXCEPTION 'admin review queue lost QA metadata or the expected id alias';
  END IF;
  PERFORM area_text, categories, duplicate_of_id, valid_from, valid_to, updated_at
  FROM public.nav_warnings_review_queue
  WHERE canonical_id='B4 TEST INCOMPLETE 001';
END;
$admin$;
ROLLBACK;

-- Trusted service-role backend access is retained.
BEGIN;
SET LOCAL ROLE service_role;
DO $service$
DECLARE
  v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.nav_warnings_review_queue;
  IF v_count < 2 THEN
    RAISE EXCEPTION 'service_role lost trusted review queue access; visible=%', v_count;
  END IF;
END;
$service$;
ROLLBACK;

-- Realtime consumers subscribe to warning and geometry tables; private
-- audit/admin tables must remain outside the public publication.
DO $realtime$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='manual_ingest_queue'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='nav_warnings'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='nav_warning_geometries'
  ) THEN
    RAISE EXCEPTION 'Realtime publication is missing an expected operational table';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname='supabase_realtime' AND schemaname='public'
      AND tablename IN ('nav_warning_audits','parsing_audit_runs','parsing_correction_proposals','admin_users')
  ) THEN
    RAISE EXCEPTION 'Private audit/admin table is exposed through Realtime';
  END IF;
END;
$realtime$;

-- The publication must be usable by a logical-replication consumer, not only
-- present in the catalog.
DO $wal$
BEGIN
  IF current_setting('wal_level') <> 'logical' THEN
    RAISE EXCEPTION 'PostgreSQL wal_level must be logical for Realtime publication';
  END IF;
END;
$wal$;


-- F10/B4 compatibility: terminal lifecycle statuses cannot be reopened by
-- an active scraper payload after the later B4 function replaces F10.
DO $terminal_guard$
DECLARE
  v_cancelled uuid;
  v_expired uuid;
  v_payload jsonb;
BEGIN
  v_payload := jsonb_build_object(
    'master',jsonb_build_object(
      'canonical_id','B4 TERMINAL CANCELLED','navarea','TEST',
      'title','Original cancelled','status','active','triage_tier','C',
      'data_quality','EXPLICIT','parsing_method','RULE','qa_flags','[]'::jsonb,
      'raw_text','Original cancelled raw','source_id','b4-terminal-test'
    ),
    'geometries',jsonb_build_array(jsonb_build_object(
      'zone_label','original','feature_type','POINT',
      'geojson',jsonb_build_object('type','Point','coordinates',jsonb_build_array(1,2))
    ))
  );
  v_cancelled := public.upsert_nav_warning(v_payload);
  UPDATE public.nav_warnings
     SET status='cancelled',status_basis='cancelled_by_cross_reference'
   WHERE id=v_cancelled;

  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Scraper replacement cancelled'::text));
  PERFORM public.upsert_nav_warning(v_payload);

  v_payload := jsonb_set(v_payload,'{master,canonical_id}',to_jsonb('B4 TERMINAL EXPIRED'::text));
  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Original expired'::text));
  v_expired := public.upsert_nav_warning(v_payload);
  UPDATE public.nav_warnings
     SET status='expired',status_basis='expired_by_validity'
   WHERE id=v_expired;

  v_payload := jsonb_set(v_payload,'{master,title}',to_jsonb('Scraper replacement expired'::text));
  PERFORM public.upsert_nav_warning(v_payload);

  IF NOT EXISTS (
    SELECT 1 FROM public.nav_warnings
    WHERE id=v_cancelled AND status='cancelled'
      AND status_basis='cancelled_by_cross_reference'
      AND title='Original cancelled'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.nav_warnings
    WHERE id=v_expired AND status='expired'
      AND status_basis='expired_by_validity'
      AND title='Original expired'
  ) OR (
    SELECT count(*) FROM public.nav_warning_source_revisions r
    WHERE r.warning_id IN (v_cancelled,v_expired)
      AND r.review_status='pending'
  ) <> 2 THEN
    RAISE EXCEPTION 'B4/F10 terminal guard failed: cancelled/expired row was reopened or revision not queued';
  END IF;
END;
$terminal_guard$;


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
      'canonical_id','LIFECYCLE SNAPSHOT REOPEN 001','navarea','TEST','source_id','lifecycle-test',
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
