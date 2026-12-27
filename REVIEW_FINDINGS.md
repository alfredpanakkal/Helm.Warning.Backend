# Review Findings — NAVAREA B4 Completion

Findings are recorded with evidence and tracked through the single implementation PR.

| ID | Severity | Location | Problem | Fix | Status |
|---|---|---|---|---|---|
| F-001 | Major | Production RLS policies for `public.nav_warnings` and `public.nav_warning_geometries`; `migrations/20261113_views_security_invoker.sql:11-14` | Both warning views are still default security-definer in the connected Production schema. The base public SELECT policies are permissive (`USING (true)`), and both views grant SELECT to anon/authenticated. A read-only `SET LOCAL ROLE anon` query returned 39 rows from `nav_warnings_review_queue`. Merely setting the views to security-invoker will not hide Tier B while the base policies remain permissive. | Add an additive migration narrowing public warning/geometry read policies to active Tier-A operational data while preserving authenticated-admin access. Keep the already-merged security-invoker migrations. Add disposable PostgreSQL role tests for anon, non-admin authenticated, and authenticated admin. | Open |
| F-002 | Major | `migrations/20261112_triage_contract_alignment.sql:208-217` | The RPC catches each invalid geometry and continues. If at least one replacement geometry succeeds, `v_kept > 0` deletes all previous geometry rows even when another replacement geometry failed. A partial invalid re-parse can therefore replace the previous complete geometry with an incomplete subset. | Track rejected geometry count. If a previous geometry set exists and any incoming geometry is rejected, discard the candidate rows, preserve the previous set, route the warning to Tier B, and set the preservation flag. Verify a later healthy re-parse replaces it and clears the flag. | Open — regression added; execution pending |
| F-003 | Minor | `.github/workflows/tests.yml` | Existing PR CI runs Python unittest discovery but does not run the frontend TypeScript check or production build. | Add a frontend CI job using the repository's existing Bun lockfile and package scripts; no new app dependency. | Open |
| F-004 | Minor | Execution environment | No repository checkout is mounted in this session, so local dependency installation, local shell tests, and local browser checks cannot run. | Use GitHub Actions for code/test/build and document any remaining browser/database limitation. Do not claim unrun checks passed. | Environment limitation |

## Evidence

- Production read-only catalog inspection: RLS is enabled on `nav_warnings`, `nav_warning_geometries`, and the affected audit tables.
- Production read-only privilege inspection: anon/authenticated have SELECT on both views.
- Production role-scoped query: anon saw 39 review-queue rows before any change.
- PR #118 merged `migrations/20261113_views_security_invoker.sql` and static tests, but AGENTS.md and the connected Production catalog both show that migration is not applied to Production.
- PR #109's Python tests cover triage classification and payload construction, but do not execute the geometry-replacement RPC against PostgreSQL. The new disposable PostGIS suite adds the missing database-level assertions.
