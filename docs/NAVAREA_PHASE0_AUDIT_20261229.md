# NAVAREA Phase 0 — Live Baseline Audit

**Audit date:** 2026-12-29  
**Repository:** [alfredpanakkal/Helm.Warning.Backend](https://github.com/alfredpanakkal/Helm.Warning.Backend)  
**Audited main commit:** `ad9885b82fe1ac3228aae1a87ba08410f6b3289d`  
**Scope:** Read-only GitHub, Production Supabase, Prototype Supabase, CI, and security-advisor review.

## Safety statement

No Production or Prototype SQL writes, migration applications, migration repairs, warning updates, geometry updates, or Realtime changes were performed during this audit. The database queries were read-only. No Production fixture rows were created.

## 1. Repository and CI baseline

- `main` is the default branch at `ad9885b82fe1ac3228aae1a87ba08410f6b3289d`.
- There are **zero open pull requests**.
- PRs #143, #146, #147, #148, #150 and #151 are merged. PR #145 is closed and was not merged.
- Current main-commit CI:
  - [Unit Tests #52462917951](https://github.com/alfredpanakkal/Helm.Warning.Backend/actions/runs/52462917951) — success.
  - [F10 PostGIS regression #52462916107](https://github.com/alfredpanakkal/Helm.Warning.Backend/actions/runs/52462916107) — success.
  - [B4 PostGIS integration #52462916048](https://github.com/alfredpanakkal/Helm.Warning.Backend/actions/runs/52462916048) — success.
- These are disposable CI results. They do not constitute live Supabase lifecycle, Auth/RLS, or Realtime delivery tests.

## 2. Production baseline

**Project:** `ocqpfbkuiomzhbxxvemi` — NAVAREA PRODUCTION  
**Status:** `ACTIVE_HEALTHY`; PostgreSQL 17.6.1.

### Migration ledger

The live ledger contains 11 versions and currently ends at `20261120150000`. It is missing ten repository migration versions whose schema effects were independently verified in Production:

| Version | Migration |
|---|---|
| `20261120170000` | `harden_internal_table_privileges` |
| `20261120180000` | `harden_remaining_public_views` |
| `20261120190000` | `fix_spatial_ref_sys_api_guard_response` |
| `20261215150000` | `route_warning_spatial_search` |
| `20261227070000` | `f10_source_revision_review_queue` |
| `20261227080000` | `f10_protect_admin_managed_warnings` |
| `20261227090000` | `b4_atomic_geometry_replacement` |
| `20261227090500` | `security_invoker_warning_views` |
| `20261227091000` | `restrict_public_warning_reads` |
| `20261227092000` | `publish_warning_realtime` |

### Schema-effect verification

The ten missing migration effects were independently checked against live Production metadata and function/view definitions:

- The private `nav_warning_source_revisions` table exists, has RLS enabled and its pending index; anon/authenticated have no table access, while service_role has the required access.
- All four cancellation-reversal fields exist on `nav_warning_cancellations`.
- `upsert_nav_warning(jsonb)` contains the F10 private revision-queue path, admin/superseded protection, the snapshot-absence reopening condition, and the expired-warning validity-extension condition. The live definition also retains the B4 geometry-preservation path.
- All four public warning views use `security_invoker=true`.
- The review queue denies anon access, retains authenticated/service_role SELECT, and contains the admin predicate.
- Realtime contains `nav_warnings` and `nav_warning_geometries`; it excludes the private revision queue and warning audit table.
- `public.is_admin()` exists; authenticated and service_role can execute it, anon cannot. Its current body checks the server-controlled JWT `app_metadata.role = 'admin'`.
- The `authenticator` role has the PostgREST pre-request hook `private.block_spatial_ref_sys_writes`.

**Current counts (read-only snapshot):** 1,607 warning rows; 3,859 geometry rows; 0 pending source-revision rows.

### Production security-advisor findings

- Critical lint remains for `public.spatial_ref_sys` because RLS is disabled. Its Supabase-managed ownership prevents the ordinary ACL revocation path. The configured PostgREST pre-request hook blocks Data API writes from anon/authenticated roles; it is API-layer protection, not a substitute for PostgreSQL RLS or a guard against privileged direct database connections.
- Warnings remain for exposed SECURITY DEFINER functions, PostGIS installed in `public`, and disabled leaked-password protection. The authenticated `is_admin()` execution finding is an intentional dependency of the protected review-queue view, but its authorization contract should remain reviewed.
- Informational RLS-without-policy findings exist on internal tables; do not add policies or enable/disable RLS mechanically without checking grants and intended service-role access.

No security-advisor remediation was applied.

## 3. Prototype baseline

**Project:** `blvbymxdxibippjitkhh` — NAVAREA PROTOTYPING  
**Status:** `ACTIVE_HEALTHY`; PostgreSQL 17.11.0.

Its ledger contains 12 older migration records through the 2026-11-12 baseline. Current read-only checks show:

- One warning row and one geometry row.
- `nav_warning_source_revisions` is absent.
- All four cancellation-reversal fields are absent.
- `public.is_admin()` is absent.
- The installed `upsert_nav_warning(jsonb)` does not contain the F10 revision queue/admin guard.
- Only three warning views are present; `nav_warnings_unverified_spatial` is absent. The existing active-spatial, archive and review-queue views do not use `security_invoker=true`.
- Realtime already includes `nav_warnings` and `nav_warning_geometries`.
- The PostgREST `spatial_ref_sys` pre-request guard is absent.

At the Phase 0 baseline, Prototype security advisors flagged RLS-disabled `spatial_ref_sys` and three SECURITY DEFINER warning views as critical. The project was active but **not yet a valid F10/B4 live-validation target**. Applying the December F10/B4 migration set directly would have been premature: the missing unverified view and `is_admin()` helper were explicit prerequisites of the later view/access migration. Phase 2 below records the completed alignment.

No Prototype changes were made.

## 4. Scheduled ingestion check

[All NAVAREA Ingestion Pipelines run #52473692170](https://github.com/alfredpanakkal/Helm.Warning.Backend/actions/runs/52473692170) failed on 2026-12-29. The job log identifies the cause:

- NAVAREA IX's Pakistan Hydrographic Department endpoint returned HTTP 503 through its retry attempts.
- The aggregate runner marked NAVAREA IX as blocked and requested manual import.
- Other regions listed in that run completed. Incomplete-feed cancellation safeguards retained missing warnings as active.
- NAVAREA XIX logged two unresolved cancellation targets (`045/26` and `45/26`). The run was in audit-only cross-reference mode: 0 cross-reference cancellations were applied. These are review items, not authorization to cancel records.

This is an upstream availability/manual-ingest issue, not evidence of an F10/B4 regression.

## 5. Phase 1 — Production migration-ledger reconciliation

The current Production schema effects are present, while all ten corresponding history rows are absent. The correct operation is **history-only repair**, not rerunning migration SQL.

The Supabase CLI v3 reference confirms that `migration repair` inserts migration-history records and does not execute the migration SQL: [Supabase CLI — migration repair](https://supabase.com/docs/reference/cli/supabase-migration-repair). CLI v3 requires an explicit `--remote=<project-ref>` for hosted targets and prompts for confirmation by default.

### Human action required

Run from a trusted local checkout after confirming the CLI version is 3.8.0 (the repository's documented version):

```bash
supabase --version

mkdir -p supabase/migrations
cp migrations/20261120170000_harden_internal_table_privileges.sql supabase/migrations/
cp migrations/20261120180000_harden_remaining_public_views.sql supabase/migrations/
cp migrations/20261120190000_fix_spatial_ref_sys_api_guard_response.sql supabase/migrations/
cp migrations/20261215150000_route_warning_spatial_search.sql supabase/migrations/
cp migrations/20261227070000_f10_source_revision_review_queue.sql supabase/migrations/
cp migrations/20261227080000_f10_protect_admin_managed_warnings.sql supabase/migrations/
cp migrations/20261227090000_b4_atomic_geometry_replacement.sql supabase/migrations/
cp migrations/20261227090500_security_invoker_warning_views.sql supabase/migrations/
cp migrations/20261227091000_restrict_public_warning_reads.sql supabase/migrations/
cp migrations/20261227092000_publish_warning_realtime.sql supabase/migrations/

supabase migration list --remote=ocqpfbkuiomzhbxxvemi

supabase migration repair \
  20261120170000 20261120180000 20261120190000 20261215150000 \
  20261227070000 20261227080000 20261227090000 \
  20261227090500 20261227091000 20261227092000 \
  --status applied \
  --remote=ocqpfbkuiomzhbxxvemi

supabase migration list --remote=ocqpfbkuiomzhbxxvemi
```

Review the CLI's confirmation prompt before accepting. Do **not** add `--yes` for this interactive run. Do not run `db push`, `migration up`, or any SQL migration file. The ten copies under `supabase/migrations` are temporary CLI staging files; do not commit duplicate migration files. After the repair and verification, remove those temporary copies if they are not part of the repository's established migration layout.

Expected result: all ten versions appear in the remote history. Existing legacy remote-only versions are not part of this ten-version repair and must not be altered as part of this step.

**Agent work completed for Phase 1:** verified all ten schema effects, verified the ten missing ledger versions, checked the CLI v3 repair semantics against current Supabase documentation, and prepared the exact interactive command.

**Human action to close Phase 1:** execute the history-only repair and send back the before/after `supabase migration list` output. No Production schema or warning data should change.

## 6. Next phase — Prototype alignment (not yet authorized)

Before live F10/B4 tests, the Prototype needs a reviewed baseline-alignment migration set. At minimum, resolve the missing `is_admin()` helper and missing `nav_warnings_unverified_spatial` view before running `20261227091000`. The helper currently exists in Production but is not present in the repository's migration files; it needs to be versioned in a dedicated additive migration rather than assumed to exist.

Then validate migration prerequisites and order in a disposable or approved Prototype environment, including view security, the PostgREST SRID guard, F10, B4, review-queue grants, and Realtime. Do not reset or overwrite the Prototype project, and do not use Production warning rows as test fixtures.

## 7. Definition of done still outstanding

- [ ] Production migration history repaired and re-read (human action above).
- [ ] A reproducible migration for the currently out-of-band `is_admin()` helper is added and reviewed.
- [ ] Prototype baseline aligned without losing its existing data.
- [ ] Live Prototype F10 lifecycle, B4 geometry replacement, Auth/RLS, view access and Realtime tests pass.
- [ ] NAVAREA IX source availability/manual import is resolved and a subsequent successful ingestion is evidenced.
- [ ] NAVAREA XIX unresolved cancellation targets are manually reconciled from authoritative source evidence; no cancellation is applied by inference.
- [ ] PR #143 database dump/isolated restore verification is completed. Its workflow requires the `SUPABASE_DB_URL` GitHub secret; without it, only JSON export runs and restore verification is skipped.
- [ ] Final Production release review is completed under separate explicit approval.

**Phase 0 result:** complete. **Overall release:** not yet complete.


## Phase 2 — Prototype alignment update (2026-12-29)

The earlier Prototype gap list has now been addressed on the connected Prototype project `blvbymxdxibippjitkhh` using additive Supabase migrations. Fifteen migrations were applied and recorded in the Prototype migration ledger. The six F10/B4 migrations were applied in dependency order after adding the missing severity/view and admin-helper prerequisites.

### Applied migration names

`warning_severity_contract`, `audited_severity_backfill`, `route_warning_spatial_search`, `spatial_ref_sys_api_write_guard`, `fix_spatial_ref_sys_api_guard_response`, `harden_remaining_public_views`, `is_admin_helper`, `f10_source_revision_review_queue`, `f10_protect_admin_managed_warnings`, `b4_atomic_geometry_replacement`, `security_invoker_warning_views`, `restrict_public_warning_reads`, `publish_warning_realtime`, `prototype_internal_acl_alignment`, and `align_prototype_rpc_execute_grants`.

The first attempt to apply the repository's general internal-table ACL migration failed because Prototype does not have the optional `public.pipeline_runs` table. Its transaction rolled back. A Prototype-safe additive migration was authored to skip absent optional tables; that migration succeeded. No table was created just to satisfy the old migration.

### Verified live state

- 1 warning and 1 geometry remain; no audit, cancellation, or revision rows were added by the alignment.
- F10 source revision queue exists, is RLS-enabled, and is service-role-only.
- All four reversal columns exist.
- The installed upsert function contains F10 admin/terminal-state protections and the B4 partial-invalid-geometry preservation path.
- All four warning views are security-invoker. Anonymous review-queue access is revoked; authenticated/service-role access remains. Public active/archive/unverified view access remains.
- The existing admin-write trigger remains attached. Direct execution of the upsert RPC and trigger function is restricted to service_role, matching Production's upsert execution boundary.
- Warning and geometry tables remain in Realtime; the existing manual-ingest queue publication remains. Private revision/audit tables are not published.
- The authenticator role has the PostgREST `private.block_spatial_ref_sys_writes` pre-request hook.
- Security advisor still reports the pre-existing RLS-disabled PostGIS `spatial_ref_sys` table. No RLS change was made to this Supabase-managed extension table.

A rollback-only live regression tested F10 admin protection, snapshot-absence reopening, explicit cancellation terminality, genuine validity extension, expired warning without extension, B4 partial replacement preservation, and successful geometry replacement. The transaction rolled back and left no test rows.

The original general internal ACL migration was not applied; the safe Prototype-specific replacement is versioned in this branch. GitHub Unit/F10/B4 checks for the updated draft PR are still running at the time of this update.

**Phase 2 complete on the agent side.** Phase 1 Production ledger reconciliation remains a human gate. Production was not modified.


The 15 Prototype-generated ledger versions are mapped to their source SQL in [`PROTOTYPE_MIGRATION_LEDGER_MAP.md`](PROTOTYPE_MIGRATION_LEDGER_MAP.md). The migration action generated remote timestamps distinct from the original source-file prefixes. The mapping is retained for traceability; do not replay the Prototype set against Production.


### PR #152 CI completion

All four checks passed on PR head `ab690fdbd2d4b7de1cdb6347f10a74864e09cb6c`: Unit Tests, frontend type-check/production build, F10 PostGIS regression, and B4 PostGIS integration. The PR remains draft and unmerged; Production ledger reconciliation is still a human gate.


## Agent continuation — independent live recheck (2026-12-29, 21:32 +04)

This section records the state after the Prototype alignment and live regression work already added to this draft PR. It was rechecked independently through the connected GitHub and Supabase tools. No database writes were performed during this recheck.

### Prototype verification

The live Prototype ledger now contains the 12 historical versions plus 15 additive versions generated on 2026-12-29. The live schema independently confirms:

- `public.is_admin()`, `nav_warning_source_revisions`, the four cancellation-reversal fields and all four warning views exist.
- All four warning views have `security_invoker=true`; anon cannot SELECT the review queue, while authenticated and service_role can.
- The live `upsert_nav_warning(jsonb)` contains the F10 revision queue, admin protection, snapshot-absence reopening, validity-extension logic and B4 geometry guard.
- The upsert RPC and existing write-access trigger function are executable by service_role, not anon/authenticated.
- Realtime retains `nav_warnings`, `nav_warning_geometries` and the pre-existing `manual_ingest_queue`; the private revision queue is not published.
- The PostgREST SRID write guard is installed.
- Counts remain 1 warning, 1 geometry and 0 revision-queue rows. The earlier rollback-only regression left no synthetic rows.

The connected Prototype advisor reports one critical finding: RLS disabled on Supabase-managed `public.spatial_ref_sys`. Warnings remain for `rls_auto_enable()`, PostGIS `st_estimatedextent` overloads, `public.is_admin()`, and PostGIS in `public`. The event-trigger function `rls_auto_enable()` is SECURITY DEFINER and currently executable by anon/authenticated according to the privilege check; do not change this mechanically because it is an event-trigger function. Review whether its grants are necessary and whether the platform supports a safe privilege reduction.

### Production security and migration cross-check

A corrected signature check confirms `public.find_route_warning_candidates(jsonb, double precision)` exists. The five internal audit/cancellation tables checked have no anon/authenticated CRUD grants and retain service_role SELECT. `upsert_nav_warning(jsonb)` is service_role-only. The same SRID pre-request guard remains configured.

The Production migration ledger is still unchanged at 11 entries. All ten verified repository migration versions remain absent. No history repair has been performed. The ten-version interactive repair in Phase 1 remains a human gate.

### CI and operational recheck

- PR #152 is still **draft and unmerged**. The PR-head Unit Tests, F10 PostGIS regression and B4 PostGIS integration runs completed successfully. The documentation-only PR head was subsequently updated after the tested code commit.
- NAVAREA IX's later individual run [#52525334938](https://github.com/alfredpanakkal/Helm.Warning.Backend/actions/runs/52525334938) also failed. Its live scraper log shows the Pakistan Hydrographic Department page returned HTTP 503 repeatedly. The scraper failed closed; this is an upstream availability issue. Do not import or cancel warnings based on this failed fetch.
- The database dump/restore drill remains unverified. The existing backup workflow requires `SUPABASE_DB_URL` and explicitly skips the real dump/restore check when that secret is unavailable. No new Production backup was initiated during this continuation.

### Phase status after agent continuation

| Phase | Status | Owner / remaining action |
|---|---|---|
| 0 — baseline | Complete | Agent |
| 1 — Production ledger | **Open** | Human: execute the ten-version history-only repair and return before/after ledger output |
| 2 — Prototype alignment | Complete | Agent; live schema independently rechecked |
| 3 — F10 lifecycle regression | Complete on the recorded rollback-only live run; CI passed | Agent; no test rows remain |
| 4 — B4 geometry regression | Complete on the recorded rollback-only live run; CI passed | Agent; no test rows remain |
| 5 — security/operations audit | Audit complete; findings remain | Human/platform review for `spatial_ref_sys`, upstream NAVAREA IX and backup/restore |
| 6 — implementation/documentation PR | Draft PR #152; CI passed | Human review; keep draft until release gates are closed |
| 7 — Production release verification | Blocked | Human Phase 1 first; separate explicit Production release approval |

**Safety:** no Production DDL/DML, migration execution, ledger repair, grant changes, Realtime changes, or warning/geometry changes were performed during this continuation.


## Independent continuation — 2026-12-30

This addendum supersedes older point-in-time counts and CI statements above where they differ. Checks were read-only against Production unless explicitly noted.

### Production live recheck

- Project remains `ACTIVE_HEALTHY` on PostgreSQL 17.6.1.
- Remote migration ledger remains at 11 entries, ending at `20261120150000`. All ten versions listed in Phase 1 remain absent. No migration repair or SQL migration was run.
- Current counts: **1,608 warnings**, **3,859 geometries**, **0 pending source-revision rows**. The earlier 1,607 warning count was a prior snapshot.
- `public.is_admin()` exists; `authenticated` and `service_role` can execute it; `anon` cannot.
- `upsert_nav_warning(jsonb)` remains executable only by `service_role`.
- The four live warning views are `nav_warnings_active_spatial`, `nav_warnings_archive`, `nav_warnings_review_queue`, and `nav_warnings_unverified_spatial`; all four have `security_invoker=true`.
- Realtime publication still includes `nav_warnings`, `nav_warning_geometries`, and `manual_ingest_queue`.
- `public.spatial_ref_sys` still has RLS disabled. No change was made.

### Security advisor refresh

Production advisor observations at 2026-12-30 09:11 UTC:

- Critical: RLS disabled on Supabase-managed `public.spatial_ref_sys`.
- Warning: PostGIS extension installed in `public`.
- Warning: leaked-password protection disabled in Supabase Auth.
- Warning: three PostGIS `st_estimatedextent` SECURITY DEFINER overloads are executable by anon/authenticated.
- Warning: `public.rls_auto_enable()` is SECURITY DEFINER and has default PUBLIC execute ACL (`proacl IS NULL)); it is bound to one PostgreSQL event trigger. Any privilege remediation must first prove the event trigger continues to fire in a disposable PostgreSQL/PostGIS test.
- Warning: `public.is_admin()` is executable by authenticated. This is intentional for the protected review-queue predicate and is not to be revoked without redesigning that view.
- Informational RLS-enabled/no-policy findings are present on internal tables. Do not add policies mechanically; verify API grants and service-role usage first.

Prototype advisor refresh shows the same `spatial_ref_sys`, PostGIS-in-public, `rls_auto_enable()`, `st_estimatedextent`, and intentional `is_admin()` findings, plus informational RLS-enabled/no-policy findings on internal tables. No security remediation was applied to either project.

### Current PR CI

The current PR #152 head `d7169f5b77e9352d3a9df5c9a4c37a40c0178e4c` has three completed successful workflows:

- Unit Tests — run `52575985875`
- F10 PostGIS regression — run `52575985843`
- B4 PostGIS integration — run `52575985862`

These runs are on the current documentation head; they supersede the earlier statement that the latest documentation-only head had no CI run.

### NAVAREA IX operations

The individual run `#52525334938` failed before parsing/sync because the official Pakistan NHO index endpoint returned HTTP 503 through the configured retries. No fallback source was substituted and no warning data was changed. The source advertises that web availability does not replace IMO/IHO-approved broadcast reception; manual source confirmation remains a human responsibility.

A separate draft PR #153 adds failure-only job-summary diagnostics and retains the NAVAREA IX unit/ingestion logs as artifacts. Its Unit Tests, frontend build/type-check, F10 PostGIS and B4 PostGIS checks all passed on head `64f5e1380a100627818f7620f76e1ce72bbae806`. PR #153 remains draft and unmerged: https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/153.

### Phase status

- Agent-owned repository review and diagnostic improvement: in progress; PR #153 prepared and CI green.
- Prototype alignment and rollback-only F10/B4 evidence: complete as recorded above.
- Production ledger repair: still human-owned; no repair performed.
- Security remediation, NAVAREA IX authoritative source recovery, and real dump/restore drill: still open; no Production changes made.
- PRs #152 and #153 remain draft and unmerged.


### Security follow-up — RLS event-hook EXECUTE exposure

A targeted security improvement is prepared in draft PR #154: https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/154.

- Production and Prototype catalog checks confirm `public.rls_auto_enable()` is owned by `postgres`, has default PUBLIC execute ACL, and is attached to the enabled `ensure_rls` event trigger.
- A rollback-only Prototype transaction verified that revoking EXECUTE from PUBLIC/anon/authenticated/service_role does not stop the event trigger from enabling RLS on a newly created public table. Follow-up read-only checks confirmed the original ACL was restored and the probe table did not remain.
- PR #154 contains a guarded additive migration and a disposable PostgreSQL/PostGIS integration test for the same behaviour.
- All four PR #154 checks passed on head `d2e88a7c5c284e82aa14a1f3ccc3d2df222f04c2`: Unit Tests, frontend type-check/build, F10 PostGIS and B4 PostGIS.
- No persistent Prototype change and no Production change was made. PR #154 remains draft and unmerged pending review.

This proposal addresses only direct API execution of the DDL event-hook function. It does not resolve the Supabase-managed `spatial_ref_sys` RLS finding, PostGIS extension placement, `st_estimatedextent` function ACLs, or leaked-password protection.


### Performance-advisor refresh — 2026-12-30

Read-only Supabase performance advisor results at approximately 09:15 UTC:

**Production**
- 3 unindexed foreign keys: `nav_warning_cancellations.reversal_audit_id`, `nav_warnings.duplicate_of_id`, and `pipeline_runs.retry_of`.
- 9 RLS initplan findings.
- 6 multiple-permissive-policy findings.
- 2 duplicate-index findings.
- 24 unused-index findings.
- 6 no-primary-key findings, mainly on retained backup/snapshot tables.
- No Supabase health-advisor lints were returned.

**Prototype**
- 3 unindexed foreign keys.
- 3 RLS initplan findings.
- 28 unused-index findings.
- No performance changes were made.

These are optimization candidates, not automatic deletion instructions. In particular, unused-index lints can reflect low traffic or reset usage statistics; duplicate permissive policies may have distinct policy semantics; and unindexed foreign keys need workload-aware review. Any optimization should be a separate migration with before/after query plans and role-based regression tests. No index, policy, table or data changes were made during this audit.


### Backup and restore workflow audit — 2026-12-30

Reviewed `.github/workflows/supabase-backup.yml` and `scripts/backup_supabase.py`:

- The optional `pg_dump` captures the **public schema only**, excluding `public.admin_users` data. It produces a plain schema dump and a custom-format dump.
- The JSON export covers an explicit 14-table allowlist, excludes `admin_users`, and verifies each file against manifest row counts and SHA-256 checksums.
- When `SUPABASE_DB_URL` is absent, the workflow explicitly skips the database dump and isolated restore. JSON exports alone do not prove a database restore.
- When configured, the workflow restores the custom-format public-schema dump into a disposable PostgreSQL 17/PostGIS container and checks core warning/geometry objects, constraints, indexes and the upsert RPC.
- This is not a full Supabase project backup: Auth data, Storage objects and project-level configuration are outside the public-schema dump/JSON allowlist.

No backup workflow was dispatched in this continuation, and no database dump artifact was created. The real restore drill remains unverified until a human runs the workflow with the intended `SUPABASE_DB_URL` secret and inspects the restore step/artifact.
