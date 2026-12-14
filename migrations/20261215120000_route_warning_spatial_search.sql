-- Route-planner candidate prefilter.
-- The route remains client-owned; this RPC returns only active Tier-A warning
-- geometries within the requested distance of the submitted route. Exact
-- warning assessment (intersection, distance and verification state) remains
-- in the planner. ST_DWithin is deliberately applied to the stored geography
-- column so PostgreSQL can use idx_warning_geometries_postgis.

BEGIN;

CREATE OR REPLACE FUNCTION public.navarea_route_warning_candidates(
    p_route_geojson jsonb,
    p_range_nm double precision
)
RETURNS TABLE (
    warning_id uuid,
    canonical_id text,
    geom_id uuid
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_route_geometry public.geometry;
    v_route_geography public.geography;
    v_max_geometry_padding_nm double precision := 0;
BEGIN
    IF p_range_nm IS NULL OR p_range_nm < 1 OR p_range_nm > 100 THEN
        RAISE EXCEPTION 'Route warning search range must be between 1 and 100 nautical miles.'
            USING ERRCODE = '22023';
    END IF;

    IF p_route_geojson IS NULL
       OR octet_length(p_route_geojson::text) > 1048576 THEN
        RAISE EXCEPTION 'Route geometry is missing or exceeds the 1 MiB request limit.'
            USING ERRCODE = '22023';
    END IF;

    v_route_geometry := public.ST_SetSRID(
        public.ST_GeomFromGeoJSON(p_route_geojson::text),
        4326
    );

    IF public.ST_GeometryType(v_route_geometry) NOT IN ('ST_LineStrin¶»§q«^