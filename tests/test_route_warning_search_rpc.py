"""Static contract tests for the public route-warning spatial search RPC."""

import re
import unittest
from pathlib import Path


MIGRATION_PATH = (
    Path(__file__).resolve().parents[1]
    / "migrations"
    / "20261215120000_route_warning_spatial_search.sql"
)


def migration_sql() -> str:
    if not MIGRATION_PATH.exists():
        return ""
    return MIGRATION_PATH.read_text(encoding="utf-8")


class TestRouteWarningSpatialSearchMigration(unittest.TestCase):
    def test_migration_file_is_present(self):
        self.assertTrue(MIGRATION_PATH.exists(), "route-warning search migration is missing")

    def test_exposes_a_bounded_read_only_rpc_with_stable_result_identity(self):
        sql = migration_sql().lower()
        self.assertRegex(sql, r"create\s+or\s+replace\s+function\s+public\.navarea_route_warning_candidates\s*\(")
        self.assertIn("p_route_geojson jsonb", sql)
        self.assertIn("p_range_nm double precision", sql)
        self.assertRegex(sql, r"returns\s+table\s*\(\s*warning_id uuid\s*,\s*canonical_id text\s*,\s*geom_id uuid\s*\)")
        self.assertIn("p_range_nm < 1", sql)
        self.assertIn("p_range_nm > 100", sql)
        self.assertIn("1048576", sql)
        self.assertIn("50000", sql)

    def test_accepts_only_line_route_geojson(self):
        sql = migration_sql().lower()
        self.assertIn("st_geomfromgeojson", sql)
        self.assertIn("st_linestring", sql)
        self.assertIn("st_multilinestring", sql)
        self.assertIn("s¶»§q«^