#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:=127.0.0.1}"
: "${PGPORT:=5432}"
: "${PGUSER:=postgres}"
: "${PGDATABASE:=postgres}"
: "${PGPASSWORD:=postgres}"
export PGHOST PGPORT PGUSER PGDATABASE PGPASSWORD

psql -X -v ON_ERROR_STOP=1 -f tests/sql/b4_bootstrap.sql

# Apply the exact merged B4 and view-security migrations to a disposable
# PostgreSQL 17/PostGIS database. Never point this script at Supabase.
for migration in \
  migrations/20261112_triage_contract_alignment.sql \
  migrations/20261113_views_security_invoker.sql \
  migrations/20261113_tier_a_qa_flag_parity.sql \
  migrations/20261115_warning_severity_contract.sql \
  migrations/20261227065000_is_admin_helper.sql
do
  echo "Applying disposable migration fixture: $migration"
  psql -X -v ON_ERROR_STOP=1 -f "$migration"
done

# The severity migration creates these views. Their public SELECT grants must
# exist before the later migration validates that compatibility contract.
psql -X -v ON_ERROR_STOP=1 <<'SQL'
GRANT SELECT ON public.nav_warnings_archive, public.nav_warnings_unverified_spatial
TO anon, authenticated;
SQL

psql -X -v ON_ERROR_STOP=1 -f migrations/20261120180000_harden_remaining_public_views.sql
psql -X -v ON_ERROR_STOP=1 -f migrations/20261227070000_f10_source_revision_review_queue.sql
psql -X -v ON_ERROR_STOP=1 -f migrations/20261227090000_b4_atomic_geometry_replacement.sql
psql -X -v ON_ERROR_STOP=1 -f migrations/20261227090500_security_invoker_warning_views.sql
psql -X -v ON_ERROR_STOP=1 -f migrations/20261227091000_restrict_public_warning_reads.sql
psql -X -v ON_ERROR_STOP=1 -f migrations/20261227092000_publish_warning_realtime.sql
psql -X -v ON_ERROR_STOP=1 -f tests/sql/b4_assertions.sql
echo "B4 PostgreSQL/PostGIS integration assertions passed."
