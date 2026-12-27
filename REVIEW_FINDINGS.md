# Review Findings — NAVAREA B4 Completion

Findings from the repository, consumer, database, security, and integration review. Statuses reflect code in this PR; Production has not been modified.

| ID | Severity | Location | Problem | Fix / disposition | Status |
|---|---|---|---|---|---|
| F-001 | Major | `migrations/20261113_views_security_invoker.sql`, `migrations/20261115_warning_severity_contract.sql`, `migrations/20261227090500_security_invoker_warning_views.sql`, `migrations/20261227091000_restrict_public_warning_reads.sql` | The 20261115 migration recreates active-spatial and review-queue views after the earlier security-invoker migration. Production therefore still had default security-definer views; a read-only anon query returned 39 review-queue rows. | Reassert `security_invoker=true` after all view definitions. Restrict the review-queue view itself to `public.is_admin()`, revoke anon/PUBLIC SELECT on that view, and preserve authenticated-admin/service-role access. Keep the existing public active, unverified-spatial, and archive view contracts and base read policies unchanged. | Fixed in PR; disposable role tests passed in B4 PostGIS run #8. Production application remains blocked pending explicit approval. |
| F-002 | Major | `migrations/20261112_triage_contract_alignment.sql`; additive fix in `migrations/20261227090000_b4_atomic_geometry_replacement.sql` | The RPC caught invalid geometry rows but still deleted the previous geometry set whenever at least one candidate row succeeded. A partial invalid replacement could overwrite a complete prior set. | Count rejected rows. If an existing set is present and any candidate fails, delete only the new candidate rows, preserve the prior set, route the warning to Tier B, and set the preservation flag. With no accepted or prior geometry, persist Tier C with a whitelisted reason. A healthy re-parse replaces the old set and clears the flag. | Fixed; A–H lifecycle, preservation, healthy replacement, and rollback assertions passed in disposable PostGIS run #8. |
| F-003 | Minor | `.github/workflows/tests.yml` | Original PR CI did not run frontend type-check or production build. | Added a Bun install/type-check/build job using the existing lockfile and scripts. No application dependency added. | Fixed; Bun install, lint/type-check, and build passed in Unit Tests run #804. |
| F-004 | Major | `migrations/20261227091000_restrict_public_warning_reads.sql`; frontend consumer `alfredpanakkal/helm.navwarning/src/services/navWarningQueries.ts` | The review-queue view lacked columns and the `id` field expected by `fetchReviewQueueRows()`; the frontend query could fail even after access control was fixed. | Preserve the existing view column order and append `id`, `area_text`, `categories`, `duplicate_of_id`, `valid_from`, `valid_to`, and `updated_at`. The SQL integration test executes the full consumer column contract as admin. | Fixed; view-contract and admin-query assertions passed in B4 PostGIS run #8. |
| F-005 | Major | `migrations/20261020_realtime_and_audit.sql`, `migrations/20261227092000_publish_warning_realtime.sql` | The frontend subscribes to warning and geometry changes, but Production's `supabase_realtime` publication contained only `manual_ingest_queue`. | Add `nav_warnings` and `nav_warning_geometries` idempotently, retaining the existing publication member and excluding audit/admin tables. RLS remains enabled. | Fixed in migration; logical-publication and access-boundary assertions passed in B4 PostGIS run #8. Live Supabase event delivery remains untested because Prototype credentials are unavailable. |
| F-006 | Major | Supabase Production migration ledger | Read-only comparison found repository 14-digit migrations `20261120170000`, `20261120180000`, `20261120190000`, and `20261215150000` absent from the live ledger. The ledger also contains versions requiring manual mapping to legacy 8-digit repository files. | Do not repair or apply ledger entries automatically. Record the exact drift and require manual reconciliation before any Production migration. No ledger writes were made. | Open — requires separate reviewed Production change/approval. |
| F-007 | Minor | Execution / Vercel / browser environment | No local repository checkout is mounted. The Vercel project is connected to `alfredpanakkal/helm.navwarning`, not this backend repository; no preview deployment exists for PR #146. The available browser connector cannot navigate a new preview. | Run repository tests/builds in GitHub Actions. Record preview/browser verification as blocked; do not test Production as a substitute. | Environment limitation. |
| F-008 | Major | Supabase Prototype / live E2E environment | Both connected NAVAREA Prototype projects are inactive. Three live Supabase E2E tests are skipped because no scratch Supabase credentials/environment were provided. | Keep all database tests in the disposable PostGIS service. Do not use Production or create/activate a paid project. Require Prototype validation before Production rollout. | Open — Prototype validation unavailable. |
| F-009 | Minor | Independent review tools | No independent subagent, `/code-review`, or `/security-review` execution capability is available in this session. | Complete a manual chunked review and Supabase advisor review; keep the PR draft until an independent review is available. | Environment limitation. |

## Review evidence

- PR #109 is merged. Its Python tests covered tier classification and payload construction; the new disposable PostgreSQL/PostGIS suite exercises the actual RPC and SQL view/policy behaviour.
- Production read-only inspection: RLS is enabled on `nav_warnings`, `nav_warning_geometries`, and the audit tables. Anon/authenticated have no SELECT grant on `nav_warning_audits`, `parsing_audit_runs`, or `parsing_correction_proposals`; service_role retains access.
- Before the PR changes, anon could read 39 rows from `nav_warnings_review_queue`.
- The public archive and unverified-spatial views have an explicit existing public SELECT contract. The fix preserves those views and the public base-table policies; only the operator review queue is admin-gated.
- Final CI: Unit Tests run #804 passed 1,054 tests with 3 live Supabase E2E tests skipped for missing scratch credentials. The Bun type-check/build job passed. B4 PostGIS workflow run #8 passed with `wal_level=logical`, all additive migrations, A–H lifecycle tests, review-queue access/column assertions, and Realtime publication checks.
- Production Realtime currently publishes `manual_ingest_queue` only. The migration adds the two operational warning tables and leaves audit/admin tables unpublished.
- Supabase advisors also reported unrelated pre-existing findings (including public-schema extension placement, `spatial_ref_sys` RLS, multiple permissive policies, unindexed foreign keys, and duplicate indexes). These were not changed because they are outside this plan.
- No Production data, schema, RLS policy, migration ledger, or Realtime publication was modified.


## Fresh Production recheck — 2026-12-27

A fresh connected-Supabase read-only query reconfirmed the following live Production state:

1. `nav_warnings_active_spatial` and `nav_warnings_review_queue` both have null `reloptions` (no `security_invoker=true`) and both still grant SELECT to `anon`.
2. `nav_warnings_archive` and `nav_warnings_unverified_spatial` have `security_invoker=true` and anon SELECT grants, consistent with their intended public-view contracts.
3. The `supabase_realtime` publication contains `manual_ingest_queue` only; `nav_warnings` and `nav_warning_geometries` are still absent.
4. The Production project is active/healthy. Both connected NAVAREA Prototype projects are inactive.
5. The live migration ledger remains unchanged from the previously recorded 11 entries; the four repository migration versions listed under F-006 remain absent.

**Interpretation:** F-001 and F-005 are fixed in the PR's migration code and disposable PostGIS tests, but remain open as Production rollout findings. F-006 and F-008 remain open. No Production change was made during this recheck.

### Execution requirements

- F-001: apply and verify the security-invoker and admin-only review queue changes in Prototype first; then Production only after explicit approval.
- F-005: validate actual Realtime delivery in Prototype; then publish warning and geometry tables in Production only after explicit approval.
- F-006: reconcile every repository migration with the live ledger before applying any pending migration. Do not perform speculative ledger inserts or mark migrations applied based only on filename similarity.
- F-008: Prototype remains unavailable until an existing project is restored with approval or another approved scratch environment is provided. No project was restored or created.
