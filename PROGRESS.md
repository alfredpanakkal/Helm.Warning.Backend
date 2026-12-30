# NAVAREA B4 Completion — Progress Log

**Plan authority:** `docs/NAVAREA_B4_COMPLETION_PLAN.md`  
**Repository:** `alfredpanakkal/Helm.Warning.Backend`  
**Working branch:** `build/integration`  
**Implementation PR:** [#146 — Complete B4 validation and production readiness](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/146)  
**Base commit:** `fb7b4a4c8a4aab352b5ba82f7cc8c062e30dc3b8`  
**Last updated:** 2026-12-27

## Phase status

| Phase | Status | Evidence / remaining work |
|---|---|---|
| 0 — Repository and migration baseline | Done | Read plan, README, AGENTS.md, agent.md, git log, branches/PRs, migrations and CI. CLAUDE.md is absent. Baseline Python tests and frontend checks run through GitHub Actions. No local checkout is mounted. |
| 1 — B4 regression coverage audit | Done | Existing Python coverage verified for A–F. Added executable SQL tests for A–H, including persistence, invalid partial replacement, preservation, healthy re-parse, and rollback. |
| 2 — PostgreSQL/PostGIS execution validation | Partial | Merged B4 and additive migrations executed successfully in disposable PostgreSQL 17/PostGIS. Supabase-specific validation with real auth/Realtime services remains blocked because both Prototype projects are inactive and scratch credentials were not provided. |
| 3 — Supabase security and access review | Partial | Production schema, RLS, grants, views, RPCs, advisors and Realtime reviewed read-only. Code fixes and disposable role/publication assertions pass. Production security/Realtime migrations remain unapplied pending explicit approval. |
| 4 — Integration and compatibility review | Done | Reviewed frontend review-queue consumer; fixed missing view columns and `id` alias. Added and verified warning/geometry publication while preserving public archive/unverified views. |
| 5 — Full regression and verification | Partial | Unit tests, Bun install/type-check/build, and final logical-replication PostGIS suite passed. Three live Supabase E2E tests are skipped because no scratch Supabase credentials/environment were provided. |
| 6 — Documentation and single implementation PR | Partial | Plan, PROGRESS.md, REVIEW_FINDINGS.md and all implementation changes are in one draft PR (#146). Independent review and preview/browser verification are unavailable; Production ledger/Prototype blockers remain. |

## Step 0 — Baseline

- Main/base SHA at PR creation: `fb7b4a4c8a4aab352b5ba82f7cc8c062e30dc3b8`.
- Read `docs/NAVAREA_B4_COMPLETION_PLAN.md`, `README.md`, `AGENTS.md`, `agent.md`, migration files, tests, package scripts, CI workflows, and recent Git history.
- `CLAUDE.md` is absent.
- Main baseline Unit Tests run #777 / run ID `49526628693`: success; 1,054 tests, 3 skipped.
- PR Unit Tests run #804 / run ID `52062693865`: success; 1,054 tests, 3 skipped. The three skipped cases are live Supabase E2E tests requiring scratch Supabase credentials.
- Frontend job in run #804: Bun install, `bun run lint` (TypeScript check), and `bun run build` all passed.
- B4 PostGIS workflow run #8 / run ID `52062693823`: success on final code commit `2e69748798fb2c3e043c681766bf77fbc1184fdc`. It ran PostgreSQL 17/PostGIS with `wal_level=logical`, applied the merged B4 and all four additive migrations, and passed A–H lifecycle, rollback, metadata, view, role-access, and Realtime publication assertions.
- The expected invalid-GeoJSON warning is emitted by the negative test case; it is not a test failure.
- No repository checkout is mounted in the execution container (`git rev-parse --is-inside-work-tree` returned “not a git repository”). Dependency installation and all executable checks therefore ran through GitHub Actions.
- The standalone B4 workflow was separated from the Unit Tests workflow to avoid its concurrency queue being held by a superseded run. Both final workflows completed successfully.

## Phase 1 — B4 regression audit

Existing Python tests in `tests/test_triage_contract_alignment.py` and related modules covered tier classification and payload construction for clean polygon, corridor, sweep, incomplete-zone, repaired geometry, and no-geometry cases. They did not execute the actual database RPC for invalid replacement/preservation and healthy replacement.

Added:
- `tests/sql/b4_bootstrap.sql` — isolated Supabase-like schema, roles, policies, views and publication fixture.
- `tests/sql/b4_assertions.sql` — executable A–H lifecycle, metadata, rollback, review-queue, RLS and Realtime assertions.
- `tests/sql/run_b4_postgis.sh` — applies relevant merged and additive migrations to a disposable database.
- `.github/workflows/b4-postgis-integration.yml` — independent PostGIS integration workflow.
- Frontend Bun type-check/build job in `.github/workflows/tests.yml`.

**Phase 1 complete.** All A–H database assertions passed in B4 PostGIS workflow run #8.

## Phase 2 — PostgreSQL/PostGIS execution

Additive migrations:
- `20261227090000_b4_atomic_geometry_replacement.sql`
- `20261227090500_security_invoker_warning_views.sql`
- `20261227091000_restrict_public_warning_reads.sql`
- `20261227092000_publish_warning_realtime.sql`

The disposable suite verified:
- Invalid partial replacement discards candidate rows and preserves the previous complete geometry set.
- The warning is routed to Tier B with the preservation flag.
- A healthy re-parse atomically replaces the old geometry and clears preservation state.
- No accepted/prior geometry results in Tier C with a whitelisted reason.
- Failed master update rolls back without changing master/geometry state.
- Corridor/sweep metadata persists in tables and active-spatial view.
- Review queue and view security/role contracts hold.
- Realtime publication includes warning/geometry tables with logical replication enabled, and excludes audit/admin tables.

The connected Supabase projects report Production as ACTIVE_HEALTHY and both Prototype projects as INACTIVE. No Production writes or migration applications were performed. The SQL fixture stubs Supabase auth helpers and is not a substitute for a Prototype validation run.

## Phase 3 — Security and Realtime review

Read-only Production evidence:
- RLS is enabled on `nav_warnings`, `nav_warning_geometries`, and audit tables.
- Before this PR, `nav_warnings_active_spatial` and `nav_warnings_review_queue` did not have `security_invoker=true`; the review queue was exposed through a default security-definer view. An anon-role query returned 39 rows.
- `20261115_warning_severity_contract.sql` recreates active-spatial and review-queue views after the earlier `20261113_views_security_invoker.sql` migration. The new additive migration reasserts invoker semantics for all four public warning views.
- The review queue is admin-gated; anon/PUBLIC SELECT is revoked only on that view. Authenticated-admin and trusted service-role access are retained.
- Public active, unverified-spatial and archive view contracts and base-table read policies are preserved.
- `nav_warning_audits`, `parsing_audit_runs`, and `parsing_correction_proposals` have RLS enabled and no anon/authenticated SELECT grants; service_role retains access.
- Production `supabase_realtime` currently includes `manual_ingest_queue` only. The additive migration adds `nav_warnings` and `nav_warning_geometries`, while audit/admin tables remain unpublished. Disposable publication and `wal_level=logical` assertions passed.
- Supabase advisors report other pre-existing issues (including `spatial_ref_sys` RLS/extension placement, multiple permissive policies, unindexed foreign keys, and duplicate indexes). These are recorded as out-of-scope baseline findings; no unrelated policy was changed.

Live Supabase auth/Realtime delivery remains untested because no active Prototype or scratch credentials are available. Production security and Realtime migrations remain unapplied pending explicit approval.

## Phase 4 — Consumer compatibility

Read-only review of `alfredpanakkal/helm.navwarning` found that `fetchReviewQueueRows()` selects `id`, `area_text`, `categories`, `duplicate_of_id`, `valid_from`, `valid_to`, and `updated_at`, while the database view exposed none of those columns. The additive review-queue migration preserves existing column order and appends the missing fields plus `id`. The disposable admin-role assertion executed the complete column contract successfully.

The public frontend also subscribes to `nav_warnings` and `nav_warning_geometries`; the Production publication did not include those tables. The additive Realtime migration now adds them idempotently and is covered by the final logical-replication PostGIS run.

No changes were made to the external frontend repository.

## Migration ledger and Production state

A read-only comparison of the live `supabase_migrations.schema_migrations` ledger with repository migration filenames found:
- Repository 14-digit versions absent from the live ledger: `20261120170000`, `20261120180000`, `20261120190000`, `20261215150000`.
- The live ledger also contains earlier versions that require manual mapping to legacy 8-digit migration filenames.
- No ledger rows were inserted, deleted, or repaired. The read-only audit in unrelated PR #143 remains untouched.

This drift must be reconciled manually before any Production migration. Do not apply the new migrations to Production without explicit approval.

## Vercel, browser and independent review

- Vercel's `helm.warning` project is connected to `alfredpanakkal/helm.navwarning`, not `alfredpanakkal/Helm.Warning.Backend`. A project lookup for the backend repository returned no connected Vercel project; PR #146 therefore has no Vercel preview deployment.
- The available Browser connector can inspect existing tabs but cannot navigate to a new preview in this session. No browser-flow test is claimed.
- No independent subagent or `/code-review` / `/security-review` command is available. A manual chunked review and Supabase advisor review were performed; an independent review remains outstanding.

## Contradictions and rulings

- The plan says PR #109's migration was not applied, while `AGENTS.md` / rollout documentation says it was applied. Plan authority was followed for implementation sequencing. Read-only Production schema inspection confirms the B4 objects exist; no migration was reapplied.
- PR #109 is already merged. It is not reopened.
- PR #145 was the planning PR. Its plan branch is retained; the plan commit was merged into `build/integration` with a merge commit. The only implementation PR is #146.
- PR #143 remains open and untouched because it concerns backup/release reliability.

## Decisions and safety

- One branch only: `build/integration`; one implementation PR only: #146.
- No phase branches, rebases, force pushes, or deletion of existing branches/PRs.
- No Production writes, migrations, security-policy changes, Realtime publication changes, or migration-ledger repairs.
- No secrets or credentials not explicitly provided were used.
- No inactive Prototype project was activated and no paid project/branch was created.
- PR #146 remains a draft until Prototype validation, Production ledger reconciliation, independent review, and preview/browser requirements are resolved.

## Current blockers

1. Supabase Prototype validation requires an active Prototype and scratch credentials.
2. Production migration-ledger drift requires manual reconciliation.
3. Production security/Realtime migrations require explicit approval before application.
4. No Vercel preview exists for this backend repository; browser verification is unavailable.
5. Independent fresh-context reviewer is unavailable; PR remains draft.


## Fresh Supabase recheck — 2026-12-27 11:30 +05:00

A new read-only check was run through the connected Supabase integration after the initial PR #146 status report.

### Project health

| Account / project | Project ref | Live status |
|---|---|---|
| Primary — NAVAREA PRODUCTION | `ocqpfbkuiomzhbxxvemi` | `ACTIVE_HEALTHY` |
| Primary — NAVAREA PROTOTYPING | `lkdbnmrzuxarrbgjzesd` | `INACTIVE` |
| PROTOTYPE — NAVAREA PROTOTYPING | `blvbymxdxibippjitkhh` | `INACTIVE` |

No inactive project was restored, no new project/branch was created, and no project cost was incurred.

### Fresh live SQL results

- `nav_warnings_active_spatial`: no `security_invoker=true`; anon SELECT remains granted.
- `nav_warnings_review_queue`: no `security_invoker=true`; anon SELECT remains granted.
- `nav_warnings_archive`: `security_invoker=true`; anon SELECT remains granted.
- `nav_warnings_unverified_spatial`: `security_invoker=true`; anon SELECT remains granted.
- `supabase_realtime` contains `manual_ingest_queue` only. It does not yet contain `nav_warnings` or `nav_warning_geometries`.

This independently reconfirms that the review-queue exposure and missing warning/geometry Realtime publication are still present in Production. The fixes in PR #146 are proposed changes only; they are not live until approved and applied.

### Migration ledger recheck

The connected `list_migrations` result returned the same 11 Production ledger versions previously recorded. Repository versions `20261120170000`, `20261120180000`, `20261120190000`, and `20261215150000` remain absent from the live ledger. Earlier live versions still need mapping to legacy 8-digit migration filenames.

### Scope and safety

- All calls in this recheck were project listing/health reads, migration listing, and SELECT catalog queries.
- No DDL, DML, grant/revoke, policy change, migration application, publication change, or ledger repair was executed.
- PR #146 remains the only implementation PR for this work and remains draft/unmerged.
- The new next-execution sequence is documented in Section 7 of `docs/NAVAREA_B4_COMPLETION_PLAN.md`: read-only baseline → migration reconciliation → Prototype validation → explicitly approved Production rollout → final checks in PR #146.

### Updated gate status

| Gate | Status |
|---|---|
| Production project health | Verified active |
| Review queue anon access removed in Production | **Not done — still exposed** |
| Active-spatial view security-invoker option | **Not done — absent** |
| Warning/geometry Realtime publication in Production | **Not done — tables absent** |
| Migration ledger fully reconciled | **Not done** |
| Prototype live auth/Realtime validation | **Blocked — both Prototype projects inactive** |
| Production migration/security approval | **Not yet requested/granted** |
| PR #146 | Open, draft, unmerged |



## Autonomous execution continuation — 2026-12-27

### Step 0 refreshed

- Inspected plan authority, progress, README, AGENTS.md, agent.md, migrations, CI, branches, PRs, relevant B4 source/tests, and current PR state. CLAUDE.md is absent.
- PR #146 remains the only implementation PR, Draft/open/unmerged, from `build/integration` to `main`.
- Branch compare initially reported 45 commits ahead and 0 behind; no main changes needed merging.
- The local execution container still has no repository checkout. All current code/test verification therefore ran in GitHub Actions.
- Added `python -m pip install -r requirements.txt` to Unit Tests CI so the declared Python environment is actually installed before discovery.
- Current-head Unit Tests run #811 succeeded: 1,054 tests, 3 skipped. Frontend checks in the same run passed.
- Current-head B4 PostGIS integration run #24 succeeded with logical replication enabled.

### Test-first review additions and fixes

- Added SQL assertions I and J to `tests/sql/b4_assertions.sql` for partial invalid geometry with no prior geometry, and all-invalid geometry with no prior geometry.
- B4 PostGIS run #24 passed the expanded A–J SQL suite.
- Installing declared Python dependencies surfaced an existing test isolation defect: tests mocked only `urllib.request.urlopen`, but the installed `google-genai` SDK is the primary transport. First CI attempt #809 failed two Gemini audit tests with an invalid fake API key; the test harness was changed to mock the SDK client.
- The next run still exposed the separate model-verification REST call in the proposal-mode test. That test now mocks both model verification and SDK generation.
- Final Unit Tests run #811 passed all 1,054 tests with 3 live Supabase E2E tests skipped. No production parser behavior was changed.

### Phase 7A — project identity and environment baseline

- Production `ocqpfbkuiomzhbxxvemi` is `ACTIVE_HEALTHY`.
- Primary Prototype `lkdbnmrzuxarrbgjzesd` is `INACTIVE`.
- PROTOTYPE-account project `blvbymxdxibippjitkhh` is `INACTIVE`.
- Both Prototype organizations are on the Free plan.
- No project restore/create or other environment change was performed.

**Phase 7A complete.**

### Phase 7B — migration ledger and schema-effect reconciliation

The live Production ledger still contains 11 versions. Eight older ledger entries (September 18 and October 5) have no matching source file in the current repository migration directory and cannot be fingerprint-mapped from this checkout alone.

Two repository migrations map to ledger entries:
- `20261115_audited_severity_backfill.sql` ↔ ledger `20261115051416 audited_severity_backfill`.
- `20261120_spatial_ref_sys_api_write_guard.sql` ↔ ledger `20261120085120 block_spatial_ref_sys_api_writes`.
- `20261120150000_sync_spatial_ref_sys_api_guard.sql` is an exact version match to ledger `20261120150000 sync_spatial_ref_sys_api_guard`.

Four repository versions remain absent from the ledger, but their schema effects are present in live Production:
- `20261120170000_harden_internal_table_privileges.sql`: internal tables deny anon/authenticated SELECT and retain service_role SELECT; admin tables deny anon SELECT but retain authenticated SELECT; sampled non-CRUD privileges are absent.
- `20261120180000_harden_remaining_public_views.sql`: archive and unverified-spatial views have `security_invoker=true`.
- `20261120190000_fix_spatial_ref_sys_api_guard_response.sql`: live `private.block_spatial_ref_sys_writes()` definition contains the expected response-header detail.
- `20261215150000_route_warning_spatial_search.sql`: live `public.find_route_warning_candidates(jsonb, double precision)` exists and uses `ST_DWithin` and GeoJSON.

The authenticator `pgrst.db_pre_request` setting points to `private.block_spatial_ref_sys_writes`. These are schema-effect matches, not proof of migration provenance. The four versions remain absent from the ledger; do not reapply or insert ledger rows automatically.

**Phase 7B Partial:** all available schema-effect checks were completed; exact provenance and legacy ledger source mapping remain unresolved. No ledger writes were made.

### Supabase advisor triage

Fresh Production advisor results:
- Two ERROR `security_definer_view` findings: active-spatial and review-queue. Confirmed still present in Production and fixed only in PR migrations/disposable tests.
- One ERROR `rls_disabled_in_public`: `spatial_ref_sys`; pre-existing PostGIS schema/extension issue.
- One WARN `extension_in_public`: PostGIS in public.
- Security WARNs for `rls_auto_enable()`, PostGIS `st_estimatedextent` overloads, and `is_admin()`. The `rls_auto_enable()` function is registered as a DDL event trigger; `is_admin()` is intentionally SECURITY DEFINER and only returns the server-controlled admin claim.
- Performance findings: two unindexed foreign keys, nine RLS initplan warnings, six multiple-permissive-policy warnings, two duplicate-index warnings, and existing unused-index/no-primary-key findings on backup/internal tables.
- These findings are documented as baseline/out-of-scope; no unrelated Production policy/schema/index/extension changes were made.

### Phase 7C–7E status

| Phase | Status | Evidence / blocker |
|---|---|---|
| 7A — Project identity and safe baseline | Done | Project IDs and statuses rechecked; no writes |
| 7B — Migration history reconciliation | Partial | Four missing ledger versions have schema effects present but provenance unknown; older ledger source files absent |
| 7C — Prototype validation | Blocked | Both Prototype projects inactive; restoring either requires explicit approval |
| 7D — Production rollout | Blocked | Requires ledger reconciliation, Prototype validation, and explicit Production approval |
| 7E — Final review and PR | Partial | Manual full changed-file/B4 code review complete; no independent reviewer tool, no Vercel preview, no browser navigation; no PR review comments/threads |

No Production DDL/DML, grants/revokes, RLS policies, Realtime publication changes, migration ledger writes, project restores, project creation, or hosting changes occurred.


### Final current-head regression verification — 2026-12-27

- Added an explicit SQL assertion that a superseded Tier-B warning appears in the private review queue for an authenticated admin.
- First attempt failed in B4 run #34 because the assertion ran as the database owner, which is correctly denied by the admin-only view predicate. Root cause was test context, not the migration.
- Moved the assertion into the authenticated-admin transaction, where `request.jwt.claims` contains `app_metadata.role=admin`.
- B4 PostGIS run #35 passed on current head `1c08401f41c2f65da9169691508b7cea8174bb84`.
- Unit Tests run #816 passed 1,054 tests with 3 skipped on the immediately preceding code head. The only subsequent change was SQL assertion placement; frontend CI passed in run #816.
- README badge remains 1,054 passed / 3 skipped.
- The test warning for intentionally invalid GeoJSON is expected from negative lifecycle cases.

**Phase 1 regression additions complete. Phase 5 verification complete for current code; Phase 7B remains partial, Phase 7C–7D remain gated, and Phase 7E remains partial due independent-review/preview limitations.**


### Final review — source-registry discrepancy

Read-only catalog inspection found a separate pre-existing compatibility issue outside the B4 plan:
- `public.sources_registry` has RLS enabled and anon/authenticated SELECT grants but no RLS policies; its current row count is zero, so API reads return no rows.
- The legacy `20261112_rpc_write_security_and_sources_registry.sql` migration defines a public SELECT policy for that table, but the live policy is absent.
- The live `upsert_nav_warning(jsonb)` RPC is executable only by service_role/postgres/supabase_admin; the legacy migration grants authenticated as well. Current service-role-only access is more restrictive, and no grant was broadened.
- `raw_messages` and `in_force_snapshots` retain explicit public-read policies; these are not the same issue.

This is recorded as F-013 in `REVIEW_FINDINGS.md`. It is outside the B4 scope and would require a separately reviewed security-policy decision; no Production change was made.

### Final current-head CI

- Unit Tests run #820 on head `a67d07ec5beed0dc75597b1d084491597a19d279`: success, 1,054 tests, 3 skipped.
- Frontend type-check/build in run #820: success.
- B4 PostGIS run #42 on the same head: success.
- Final docs-only commit after those checks is being verified by CI; no application or SQL changes are included in that docs-only commit.


### Final CI after review-document updates

- Unit Tests run #823 on `eed1e555ecfe562fd514f6bbc1247b13db8d21e6`: 1,054 passed, 3 skipped.
- Frontend type-check and production build in run #823 passed.
- B4 PostGIS integration run #47 on the same branch head passed.
- Subsequent commit `c9b16ad` changes only the completion-plan verification record; no application or SQL code changed.


### Final branch-head verification — 2026-12-27

- Branch head: `42b607298f3e96d88c1ff63369d0da9a6edd2a90`.
- Unit Tests run #825 passed: 1,054 tests, 3 skipped.
- Frontend type-check and production build in run #825 passed.
- B4 PostGIS integration run #52 passed on the same head.
- PR #146 is still Draft/open/unmerged and mergeable/clean. It is the only PR from `build/integration`; unrelated PR #143 remains open and untouched.
- No Vercel project is connected to this backend repository; no preview/browser verification is claimed.


## Follow-up — terminal statuses and shorthand CANCEL references (2026-12-28)

### Terminal upsert guard

- PR #146's later B4 upsert_nav_warning replacement now preserves cancelled, expired, and superseded using current_warning.status in the ON CONFLICT ... DO UPDATE WHERE guard.
- The same terminal-state predicate is present in PR #147's earlier F10 function migration. The two function definitions therefore remain compatible in migration order.
- Disposable SQL assertions call the real function with incoming status='active' against existing cancelled and expired rows. The expected behaviour is no master/geometry/status overwrite and one pending source-revision item per rejected payload.

### All-area shorthand reference rescan

A read-only Production scan of raw_messages.full_raw_text searched every NAVAREA region for a fully qualified CANCEL NAVAREA ... n/yy followed by comma- or AND-separated shorthand references.

- 12 source notices contained multi-reference shorthand.
- 12 shorthand target IDs followed the first fully-qualified reference.
- Affected sources: NAVAREA IV 1157/26, 917/26; NAVAREA IX 451/26, 448/26, 418/26, 415/26, 570/25, 410/26.
- Existing comma-list handling in the NGA IV/XII memo parser already captured comma-separated siblings, but it did not capture an AND n/yy sibling. The universal parser captured only the first fully-qualified reference and missed subsequent comma/AND siblings.
- Updated scripts/navarea_universal_parser.py to collect immediately continued comma/AND references, including line breaks and an optional repeated NAVAREA prefix.
- Updated shared/nga_memo_text.py to collect both comma- and AND-separated siblings. The shared sync resolver already consumes every structured cross_refs entry, so no sync-engine resolver change or environment-setting change was required.

### Status of newly discovered targets

| Target | Current Production status |
|---|---|
| NAVAREA IX 445/26 | active |
| NAVAREA IX 420/26 | active |
| NAVAREA IX 032/26 | active |
| NAVAREA IX 246/25 | active |
| NAVAREA IX 375/25 | active |
| NAVAREA IX 439/25 | active |
| NAVAREA IV 1127/26 | cancelled by verified-snapshot absence |
| NAVAREA IV 161/26 | cancelled by verified-snapshot absence |
| NAVAREA IX 403/26 | no matching DB row, including zero-padded ID |
| NAVAREA IX 404/26 | no matching DB row, including zero-padded ID |
| NAVAREA IX 280/25 | no matching DB row, including zero-padded ID |
| NAVAREA IX 332/25 | no matching DB row, including zero-padded ID |

These are discovery results only. They do not establish that every active target should now be cancelled; the relevant source notices still require coordinator-source review and exact cancellation checks. SYNC_APPLY_CANCEL_REFS remains unchanged/off.

### Reversal ledger contract

PR #147's F10 migration adds reversed_at, reversed_by, reversal_reason, and reversal_audit_id to nav_warning_cancellations. A row is effective only when reversed_at IS NULL. Reversal restores the exact recorded previous status and status_basis, appends a REVERSE_CANCEL audit event, and marks the original ledger row rather than deleting it.

The F10 disposable SQL suite now exercises a 23-row apply/reverse batch, exact basis restoration, reviewer-placeholder rejection, ledger reversal markers, and the Production foreign-key/CHECK constraints. Read-only Production catalog inspection found no user-defined triggers on the four warning/audit/geometry/cancellation tables. No Production data or schema was changed.



### Verification follow-up

- B4 PostGIS workflow #86 passed after the terminal-status guard and B4 regression assertion were added.
- Unit workflow #868 exposed six parser-test failures: the universal continuation regex was anchored to the start of the entire tail, preventing second/third shorthand siblings from matching, and two test fixtures contained literal backslash-n text instead of actual line breaks.
- Fixed the universal continuation matcher to continue from the current cursor, and corrected the fixtures to contain real line breaks. The corrected regex was also checked against all five observed NAVAREA IX shorthand shapes; all expected references were extracted. The NGA IV/XII regex was checked against the observed AND and comma-list shapes.
- A successful rerun of the updated Python unit suite is still required; do not treat the parser changes as fully CI-verified yet.


### 2026-12-28 follow-up correction — lifecycle-aware reopening and parser PR split

- The terminal guard is now basis-aware in both F10 migration `20261227080000` and the later B4 migration `20261227090000`.
- `cancelled + source_absence_verified_snapshot` reopens only when the incoming payload is active; explicit `cancelled_by_cross_reference` remains terminal. `expired + expired_by_validity` reopens only when the incoming active payload carries a strictly later, future `valid_to`. Admin-edited/verified and superseded rows remain protected.
- Added real-function SQL regression cases in both F10 and B4 disposable PostGIS assertions for snapshot reappearance, explicit cancellation staying closed, genuine validity extension, and expiry without extension staying closed.
- The shorthand cancellation parser implementation and its five test files have been moved to Draft PR #148: https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/148. PR #146 no longer carries those parser changes; the parser source/test files were restored to their main-branch versions there.
- F10 migration set: `20261227070000_f10_source_revision_review_queue.sql`, then `20261227080000_f10_protect_admin_managed_warnings.sql`. Later B4 migration `20261227090000_b4_atomic_geometry_replacement.sql` is not part of the F10-only transaction; if separately deployed, it must follow both and retain the same guard.
- CI is running on the updated heads. Report results by exact run/commit; the earlier F10 run failed because the new lifecycle fixture omitted the required `source_id`. That fixture has since been corrected and requires a passing rerun.
- No Production SQL, migration, warning data, settings, or cancellation environment variables were changed. PRs #146, #147 and #148 remain Draft/unmerged.


---

## Merge completion update — 2026-12-29

**This section supersedes earlier statements in this log that PRs #143, #146, #147 and #148 remain open or Draft.** The four backend PRs have now been merged to `main` in dependency-aware order using squash merges.

### Merged implementation PRs

| Order | PR | Scope | Merge commit | Result |
|---:|---|---|---|---|
| 1 | [#143](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/143) | Backup reliability, checksum/row-count verification, migration-ledger audit | `5b14e184d23694e572b8827b4e5a2b641ea76cf3` | Merged |
| 2 | [#148](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/148) | NAVAREA cancellation shorthand parser and regression tests | `df0660a0ac63ec116a730a88618b83dfd3c78a46` | Merged |
| 3 | [#147](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/147) | F10 admin-managed warning protection and private source-revision inbox | `d2255deda6f7537b61ec45443f47c9e17255121b` | Merged |
| 4 | [#146](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/146) | B4 atomic geometry replacement, view security and Realtime integration | `e339b7a046bf43120e0651f8d696e79cabbd6a2d` | Merged |

GitHub was queried after each merge and confirmed all four PRs are closed with `merged=true`. The final merge commit for #146 is the latest recorded implementation merge on `main` at the time of this update.

### Verification evidence on PR heads

| PR | Workflow evidence | Result |
|---|---|---|
| #143 | Unit Tests run #769 | Passed; 1,062 tests, 3 skipped (as reported by the PR workflow) |
| #148 | Unit Tests run #888 | Passed |
| #147 | F10 PostGIS regression run #56; Unit Tests run #898 | Both passed |
| #146 | B4 PostGIS integration run #118; Unit Tests run #899 | Both passed |

The PostGIS workflows use disposable PostgreSQL/PostGIS fixtures. These results do not constitute live Supabase Prototype or Production validation.

### Merge and migration ordering

The merge sequence was deliberately serial: #143 → #148 → #147 → #146. PR #147 introduced the F10 migration pair, and #146's later B4 function replacement retains the F10 guard and inbox write. The shared migration `20261227070000_f10_source_revision_review_queue.sql` was verified to have identical content on the F10 and B4 branches before #146 was merged.

Required database migration order remains:

1. F10: `20261227070000_f10_source_revision_review_queue.sql`
2. F10: `20261227080000_f10_protect_admin_managed_warnings.sql`
3. B4: `20261227090000_b4_atomic_geometry_replacement.sql`
4. B4 additive security/view/Realtime migrations: `20261227090500`, `20261227091000`, and `20261227092000`, following the approved migration-ledger reconciliation and rollout plan.

**Git merge is complete; database rollout is not.** No Production SQL, schema, migration-history, warning, geometry, grant, RLS, Realtime publication, or workflow-setting changes were performed by these merges. Do not infer deployment from the merged PR state.

### Remaining release gates

- Complete the read-only Production migration-ledger reconciliation. The earlier audit found missing 14-digit repository versions and legacy 8-digit filename mappings; schema presence alone does not prove migration provenance. Do not fabricate ledger entries or repair versions without evidence and explicit approval.
- Validate the merged migration set in an active, approved Prototype. The two known Prototype projects were previously reported inactive; no project was restored or created during this merge.
- Obtain explicit approval before any Production migration or security/Realtime change.
- Run the optional Supabase database dump/restore verification for #143 with `SUPABASE_DB_URL` configured. The PR explicitly records that this restore test had not run; passing JSON backup tests must not be described as a verified database restore.
- Verify the post-merge `main` workflows and production deployment state independently before declaring release readiness. The connector check immediately after the final merge did not return associated push workflow runs or commit status entries; this is not evidence that post-merge CI passed.

### Current status

- Implementation PRs #143, #148, #147 and #146: **merged**.
- Parser correction is integrated independently of B4.
- F10 and B4 code/migrations are present on `main`.
- Production database rollout: **not performed**.
- Prototype validation: **still gated**.
- Backup database restore verification: **outstanding**.
- Production readiness: **not yet declared**.

## Live Supabase recheck — 2026-12-29

This section supersedes earlier status snapshots in this file where they describe Production as unchanged or the connected Prototype as inactive.

- Production (ocqpfbkuiomzhbxxvemi) is ACTIVE_HEALTHY.
- The six migration effects from 20261227070000 through 20261227092000 were verified structurally in Production. Checks covered the F10 source-revision queue and reversal metadata, protected upsert logic, B4 partial-geometry preservation, security-invoker views, review-queue grants, and Realtime publication membership.
- Migration history is not reconciled: the remote migration list does not contain any of those six versions. No SQL was rerun and no migration-ledger repair was performed during this recheck.
- Prototype (blvbymxdxibippjitkhh) is now ACTIVE_HEALTHY, but is not yet a valid F10/B4 validation target. Read-only checks found public.is_admin() and the F10 source-revision/reversal objects are absent, and the installed upsert function lacks the F10/B4 changes. No Prototype schema changes were made.
- Disposable CI is green: Unit Tests #906, F10 PostGIS regression #61, and B4 PostGIS integration #122. These are not live Supabase auth/Realtime or Prototype regression results.
- The 91000 preflight correction is merged in PR #150 (merge commit 54bf9d7102994b17f0133adef5c70e69031f36c7).

Next gates: reconcile the six Production migration-history entries with the Supabase CLI (history-only repair; do not rerun SQL), then resolve Prototype baseline drift before applying the migration set and running live F10/B4 tests. Keep Production data/schema unchanged during validation.


## Phase 0 live audit — 2026-12-29

- Completed a fresh read-only audit against main commit `ad9885b82fe1ac3228aae1a87ba08410f6b3289d`, Production `ocqpfbkuiomzhbxxvemi`, and Prototype `blvbymxdxibippjitkhh`. No database writes were made.
- Production contains the structural effects of all six December F10/B4 migrations, but none of their versions is present in its 11-entry remote migration ledger. The correct next step is a six-version **history-only** CLI repair; do not rerun SQL. Exact interactive instructions and evidence are in [NAVAREA Phase 0 Live Audit](docs/NAVAREA_PHASE0_AUDIT_20261229.md).
- Prototype is ACTIVE_HEALTHY but not aligned: no `is_admin()`, F10 revision queue or reversal fields; F10 guard absent; unverified-spatial view absent; three existing warning views are not security-invoker. Do not run the December migrations directly until the prerequisites are addressed.
- Current main Unit Tests, F10 PostGIS regression and B4 PostGIS integration runs passed. These are disposable CI results, not live Supabase E2E tests.
- Scheduled all-region run #52473692170 failed because the NAVAREA IX source returned HTTP 503; its feed was blocked and the cancellation guard retained existing warnings. NAVAREA XIX had two unresolved cancellation targets in audit-only mode; no cross-reference cancellations were applied.
- Production and Prototype Supabase advisor findings, current row counts, backup-restore prerequisite, and the Phase 1 human action are recorded in the audit report.

**Phase 0:** Agent read-only baseline complete. **Phase 1:** awaiting human execution of the six-version Production migration-history repair.


## Phase 2 — Prototype alignment and live schema validation (2026-12-29)

**Project:** NAVAREA PROTOTYPING `blvbymxdxibippjitkhh`, ACTIVE_HEALTHY, PostgreSQL 17.11.

Applied 15 additive migrations through the connected Prototype account. The changes were limited to schema/functions/views/privileges and did not update existing warning or geometry records:

- Added the severity contract and unverified-spatial view; installed the audited severity RPC and route-warning candidate RPC.
- Installed the PostgREST `spatial_ref_sys` write guard and corrected its response envelope.
- Hardened the remaining public views and added a versioned `public.is_admin()` helper based only on the server-controlled JWT `app_metadata.role` claim.
- Applied F10 source-revision inbox and protected-upsert migrations, followed by B4 atomic geometry replacement.
- Applied all four security-invoker view settings, restricted anonymous review-queue access, and verified warning/geometry Realtime publication.
- Applied a Prototype-safe internal ACL migration that skips absent optional tables, and restricted `upsert_nav_warning(jsonb)` and its existing SECURITY DEFINER trigger function to service_role execution.

**One migration was deliberately not applied:** the repository's original `20261120170000_harden_internal_table_privileges.sql` failed its preflight because the historical Prototype schema has no `public.pipeline_runs` table. The failed migration ran transactionally and rolled back. It was replaced by `20261229001000_prototype_internal_acl_alignment.sql`, which checks optional tables before changing their grants and passed its assertions.

### Live verification

- F10 source-revision table exists, RLS enabled, anon/authenticated have no access, service_role retains access.
- All four cancellation-reversal fields exist.
- Live upsert contains admin protection, source-revision queueing, snapshot-absence reopening, validity-extension reopening, and B4 partial-geometry preservation.
- All four public warning views use `security_invoker=true`.
- Review queue: anon denied; authenticated/service_role SELECT retained. Active/archive/unverified public views remain readable by anon.
- `upsert_nav_warning(jsonb)`: service_role only. Existing admin-write trigger remains attached; its trigger function is no longer directly executable by anon/authenticated.
- Realtime still includes `nav_warnings`, `nav_warning_geometries`, and the pre-existing `manual_ingest_queue`; private revision/audit tables are not published.
- PostgREST SRID write guard is installed on `authenticator`.
- Warning/geometry/audit/cancellation/revision counts remain 1 / 1 / 0 / 0 / 0. No synthetic test rows remain.

A rollback-only live SQL regression exercised admin-managed source revision rejection, snapshot-absence reopening, explicit cancellation remaining terminal, genuine validity extension, no-extension expiry protection, partial-invalid B4 geometry preservation, and healthy replacement. The test transaction was rolled back. The first attempt hit the existing Tier-A QA trigger because the test fixture tried to assign an admin-review flag while retaining Tier A; the fixture was corrected to move the synthetic row to Tier B before applying the flag. The corrected run returned without SQL errors.

The Supabase security advisor now reports only the existing critical `spatial_ref_sys` RLS finding. Warnings remain for `rls_auto_enable()`, PostGIS `st_estimatedextent` overloads, the intentionally callable `is_admin()` helper, and PostGIS in `public`. No unrelated extension move or RLS policy changes were attempted.

**Phase 2:** Prototype schema alignment and rollback-only live lifecycle/geometry validation complete. The GitHub Unit, F10 and B4 workflows for the updated draft PR are still running; record their final conclusions before closing the code-verification gate.

**Phase 1 remains open:** Production migration ledger still has the six December schema-effect versions absent. No Production repair or DDL/DML has been executed. The six-version history-only repair remains a human action documented above.

- Added `docs/PROTOTYPE_MIGRATION_LEDGER_MAP.md` to map the 15 Prototype-generated ledger versions to their exact source SQL. Prototype-specific RPC grant migration is explicitly excluded from Production execution.


### Production migration-ledger correction — 2026-12-29

A further read-only Production check confirms **ten**, not six, 14-digit repository migration versions are absent from the 11-entry remote ledger. The four additional versions are `20261120170000`, `20261120180000`, `20261120190000`, and `20261215150000`. Their live effects were verified: internal-table API grants, archive/unverified view invoker options, the final PostgREST SRID guard response definition, and the route-warning RPC. The six F10/B4 versions were also verified.

The Phase 1 human repair command in `docs/NAVAREA_PHASE0_AUDIT_20261229.md` now stages and repairs all ten verified versions as history-only. Do not run their SQL files against Production. The earlier six-version command in this log is superseded by the ten-version command in that audit report.

**Production remains untouched.** Legacy ledger entries from September/October remain mapped to historical migrations and are not part of this ten-version repair.


### PR #152 CI completion — 2026-12-29

All checks completed successfully on head commit `ab690fdbd2d4b7de1cdb6347f10a74864e09cb6c`: Unit Tests, frontend type-check/production build, F10 PostGIS regression, and B4 PostGIS integration. PR #152 remains draft and unmerged pending the human Production ledger repair.


## Agent continuation — live recheck and phase status (2026-12-29)

- Independently rechecked the live Prototype after its additive alignment. F10/B4 functions, source-revision queue, reversal fields, four security-invoker views, review-queue grants, service-only upsert/trigger execution, Realtime membership and PostgREST SRID write guard are present. Prototype remains at 1 warning / 1 geometry / 0 revision-queue rows.
- The rollback-only live F10/B4 regression evidence recorded in the PR was checked against the current live schema and unchanged row counts. Unit, F10 and B4 PR workflows passed. No new test writes were performed during this recheck.
- Rechecked Production: route-warning candidate RPC exists; internal audit/cancellation tables have no anon/authenticated CRUD grants; upsert is service_role-only. The ten missing ledger versions remain unrecorded. No Production changes were made.
- Both Production and Prototype Supabase security advisors still flag RLS-disabled `public.spatial_ref_sys`. Do not enable RLS or move PostGIS without a tested platform-compatible plan. Review remaining SECURITY DEFINER warnings, especially the event-trigger function `rls_auto_enable()`, without mechanically changing its privileges.
- NAVAREA IX individual run #52525334938 failed again because the Pakistan Hydrographic Department page returned HTTP 503 repeatedly. Scraper failed closed; manual source recovery is still required.
- Real database dump/restore remains outstanding; the backup workflow depends on `SUPABASE_DB_URL` and skips the restore drill if it is absent.
- PR #152 remains draft and unmerged. Phase 0, Prototype alignment, F10/B4 regression evidence, and the security/operations audit are complete on the agent side. Phase 1 Production migration-history repair remains the human gate; Production release verification remains blocked.

**Next human action:** perform the ten-version history-only Production ledger repair in `docs/NAVAREA_PHASE0_AUDIT_20261229.md`, then provide the before/after `supabase migration list` output. Do not run any migration SQL against Production.


### 2026-12-30 agent continuation

- Rechecked Production read-only: 1,608 warnings, 3,859 geometries, 0 source-revision queue rows; ten verified repository migration versions remain absent from the 11-entry remote ledger.
- Rechecked the four warning views, service-role-only upsert, Realtime publication membership, and current Supabase security-advisor findings. No Production or Prototype writes were made.
- PR #152 current head CI passed: Unit Tests #52575985875, F10 PostGIS #52575985843, B4 PostGIS #52575985862.
- NAVAREA IX run #52525334938 failed at the official NHO index fetch (HTTP 503). No parse/sync or warning changes followed.
- Draft PR #153 adds failure-only NAVAREA IX log summaries and preserves test/ingestion logs as artifacts. All four PR checks passed on commit `64f5e1380a100627818f7620f76e1ce72bbae806`.
- Remaining human gates are unchanged: ten-version Production history-only repair, authoritative NAVAREA IX source confirmation, real database dump/restore approval/configuration, and review/merge approval.


- Security follow-up: draft PR #154 proposes revoking direct API EXECUTE on the ensure_rls event-trigger function while preserving its DDL event-trigger behaviour. A rollback-only Prototype test passed and restored the original ACL/table state. All four CI checks passed on the PR head; no persistent Prototype or Production changes were made.


- Refreshed Production/Prototype performance advisors. Production: 3 unindexed FKs, 9 RLS initplan findings, 6 multiple-permissive-policy findings, 2 duplicate indexes, 24 unused indexes, 6 no-primary-key findings; health advisor returned no lints. Prototype: 3 unindexed FKs, 3 RLS initplan findings, 28 unused indexes. Recorded as review candidates only; no indexes/policies/tables were changed.


- Backup workflow review complete: optional pg_dump covers public schema only and excludes admin_users data; JSON export is a 14-table allowlist with row-count/SHA-256 verification. The isolated PostgreSQL/PostGIS restore runs only when SUPABASE_DB_URL is configured. No backup workflow was dispatched and no dump artifact was created; a full Supabase project backup is not claimed.
