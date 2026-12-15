-- Indexed candidate lookup for Voyage Planner route-warning assessment.
-- Exact geometry classification remains in the client assessment engine.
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
BEGIN
  IF p_route_coordinates IS NULL OR jsonb_typeof(p_route_coordinates) <> 'array' THEN
    RAISE EXCEPTION 'p_route_coordinates must be an array';
  END IF;

  v_count := jsonb_array_length(p_route_coordinates);
  IF v_count < 2 OR v_count > 30 THEN
    RAISE EXCEPTION 'Route must contain between 2 and 30 waypoints';
  END IF;

  IF p_range_nm IS NULL OR p_range_nm < 0 OR p_range_nm > 500 THEN
    RAISE EXCEPTION 'p_range_nm must be between 0 and 500 NM';
  END IF;

  FOR v_coordinate IN SELECT value FROM jsonb_array_elements(p_route_coordinates) AS item(value) LOOP
    IF jsonb_typeof(v_coordinate) <> 'array' OR jsonb_array_length(v_coordinate) <> 2
       OR jsonb_typeof(v_coordinate->0) <> 'number'
       OR jsonb_typeof(v_coordinate->1) <> 'number' THEN
      RAISE EXCEPTION 'Route contains an invalid longitude/latitude pair';
    END IF;
    v_lon := (v_coordinate->>0)::double precision;
    v_lat := (v_coordinate->>1)::double precision;
    IF v_lon NOT BETWEEN -180 AND 180 OR v_lat NOT BETWEEN -90 AND 90 THEN
      RAISE EXCEPTION 'Route coordinate is outside valid longitude/latitude bounds';
    END IF;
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
    'severity', w.triage_tier,
    'status', w.status,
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
      (p_range_nm + GREATEST(COALESCE(g.buffer_nm, 0), COALESCE(g.corridor_half_width_nm, 0))) * 1852.0
    )
  GROUP BY w.id, w.canonical_id, w.navarea, w.title, w.triage_tier,
           w.status, w.data_quality, w.qa_flags, w.valid_from, w.valid_to;
END;
$$;

COMMENT ON FUNCTION public.find_route_warning_candidates(jsonb, double precision)
IS 'Returns in-force warning geometries within the requested nautical-mile distance of a route. Uses the geography GiST index; exact route assessment is performed by the client.';

REVOKE ALL ON FUNCTION public.find_route_warning_candidates(jsonb, double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_route_warning_candidates(jsonb, double precision) TO anon, authenticated;
