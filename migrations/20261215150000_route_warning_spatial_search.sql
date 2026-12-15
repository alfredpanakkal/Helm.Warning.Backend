-- Indexed candidate lookup for Voyage Planner route-warning assessment.
-- The caller supplies the same <= 0.5 NM rhumb-line samples used by the
-- browser's exact assessment engine. This RPC is candidate retrieval only.
CREATE OR REPLACE FUNCTION public.find_route_warning_candidates(
  p_route_coordinates jsonb,
  p_range_nm double precision DEFAULT 60
)
RETURNS SETOF jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_route geography;
  v_count integer;
  v_coordinate jsonb;
  v_lon double precision;
  v_lat double precision;
  v_previous geography;
  v_current geography;
  v_index integer := 0;
  v_sampling_allowance_m constant double precision := 0.5 * 1852.0;
  v_max_route_points constant integer := 100000;
  v_max_payload_bytes constant integer := 8 * 1024 * 1024;
BEGIN
  IF p_route_coordinates IS NULL OR jsonb_typeof(p_route_coordinates) <> 'array' THEN
    RAISE EXCEPTION 'p_route_coordinates must be an array';
  END IF;

  v_count := jsonb_array_length(p_route_coordinates);
  IF v_count < 2 OR v_count > v_max_route_points THEN
    RAISE EXCEPTION 'Route must contain between 2 and % sampled coordinates', v_max_route_points;
  END IF;

  IF octet_length(p_route_coordinates::text) > v_max_payload_bytes THEN
    RAISE EXCEPTION 'Route coordinate payload exceeds the 8 MiB limit';
  END IF;

  IF p_range_nm IS NULL OR p_range_nm < 0 OR p_range_nm > 500 THEN
    RAISE EXCEPTION 'p_range_nm must be between 0 and 500 NM';
  END IF;

  FOR v_coordinate IN
    SELECT value
    FROM jsonb_array_elements(p_route_coordinates) AS item(value)
  LOOP
    v_index := v_index + 1;
    IF jsonb_typeof(v_coordinate) <> 'array' THEN
      RAISE EXCEPTION 'Route coordinate at index % must be a longitude/latitude pair', v_index;
    END IF;
    IF jsonb_array_length(v_coordinate) <> 2
       OR jsonb_typeof(v_coordinate->0) <> 'number'
       OR jsonb_typeof(v_coordinate->1) <> 'number' THEN
      RAISE EXCEPTION 'Route contains an invalid longitude/latitude pair at index %', v_index;
    END IF;

    v_lon := (v_coordinate->>0)::double precision;
    v_lat := (v_coordinate->>1)::double precision;
    IF v_lon NOT BETWEEN -180 AND 180 OR v_lat NOT BETWEEN -90 AND 90 THEN
      RAISE EXCEPTION 'Route coordinate at index % is outside valid longitude/latitude bounds', v_index;
    END IF;

    v_current := ST_SetSRID(ST_MakePoint(v_lon, v_lat), 4326)::geography;
    IF v_previous IS NOT NULL
       AND ST_Distance(v_previous, v_current) > v_sampling_allowance_m + 0.01 THEN
      RAISE EXCEPTION 'Adjacent route samples must be no more than 0.5 NM apart';
    END IF;
    v_previous := v_current;
  END LOOP;

  SELECT ST_MakeLine(ARRAY(
    SELECT ST_SetSRID(
      ST_MakePoint((item.value->>0)::double precision, (item.value->>1)::double precision),
      4326
    )
    FROM jsonb_array_elements(p_route_coordinates) WITH ORDINALITY AS item(value, ord)
    ORDER BY item.ord
  ))::geography
  INTO v_route;

  RETURN QUERY
  SELECT jsonb_build_object(
    'id', w.id,
    'canonical_id', w.canonical_id,
    'warning_id', w.canonical_id,
    'navarea', w.navarea,
    'title', w.title,
    'severity', w.severity,
    'status', w.status,
    'is_verified', (w.triage_tier = 'A' AND w.data_quality = 'EXPLICIT'),
    'data_quality', w.data_quality,
    'triage_tier', w.triage_tier,
    'qa_flags', w.qa_flags,
    'valid_from', w.valid_from,
    'valid_to', w.valid_to,
    'geometries', jsonb_agg(jsonb_build_object(
      'feature_type', g.feature_type,
      'buffer_nm', g.buffer_nm,
      'corridor_half_width_nm', g.corridor_half_width_nm,
      'zone_label', g.zone_label,
      'geojson_blob', ST_AsGeoJSON(g.geom_postgis::geometry)::jsonb
    ) ORDER BY g.geom_id)
  )
  FROM public.nav_warning_geometries AS g
  JOIN public.nav_warnings AS w ON w.id = g.warning_id
  WHERE w.status IN ('active', 'unverified')
    AND (w.valid_from IS NULL OR w.valid_from <= now())
    AND (w.valid_to IS NULL OR w.valid_to >= now())
    AND ST_DWithin(
      g.geom_postgis,
      v_route,
      (p_range_nm
        + GREATEST(COALESCE(g.buffer_nm, 0), COALESCE(g.corridor_half_width_nm, 0))
        + 0.5) * 1852.0
    )
  GROUP BY w.id, w.canonical_id, w.navarea, w.title, w.triage_tier, w.severity,
           w.status, w.data_quality, w.qa_flags, w.valid_from, w.valid_to;
END;
$$;

COMMENT ON FUNCTION public.find_route_warning_candidates(jsonb, double precision)
IS 'Returns in-force warning geometries near <=0.5 NM rhumb-line route samples. Includes a 0.5 NM candidate-only sampling allowance so no point on a sampled rhumb segment can be omitted; exact assessment remains client-side. Uses the geography GiST index.';

REVOKE ALL ON FUNCTION public.find_route_warning_candidates(jsonb, double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_route_warning_candidates(jsonb, double precision) TO anon, authenticated;
