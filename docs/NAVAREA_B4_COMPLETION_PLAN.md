# NAVAREA B4 Completion and Production-Readiness Plan

**Status:** In progress — Phase 7A complete; Phase 7B schema effects checked but ledger provenance remains unresolved; Phase 7C requires Prototype restore approval  
**Target:** One implementation pull request  
**Repository:** `alfredpanakkal/Helm.Warning.Backend`  
**Base:** `main`  
**Working branch:** `build/integration` (single implementation branch; PR targets `main`)

## 1. Objective

Complete the remaining B4 validation and production-readiness work without duplicating changes already merged in PR #109. Verify the merged Python/PostgreSQL publication contract against an executable PostgreSQL/PostGIS environment, close any remaining regression and security gaps, and deliver the outstanding work in one implementation PR.

Use ChatGPT and the connected GitHub and Supabase capabilities for repository inspection, code review, SQL/schema inspection, security-advisor review, and PR management. Use GitHub Actions for repeatable repository tests and database execution checks. Do not introduce another AI provider or external agent into this workflow.

## 2. Verified starting point

- PR #109, **feat(triage): align B4 triage and geometry publication contracts**, is closed and merged.
- PR #109 added the B4 triage/publication contract, additive migration work, expanded active-spatial and review-queue metadata, and focused regression coverage.
- PR #109 explicitly states that its migration was reviewed but **not applied**; PostgreSQL execution validation remained outstanding.
- The only currently open PR found during planning is #143, which concerns backup/release reliability and is unrelated. Leave it unchanged.
- Therefore, this plan treats the merged #109 implementation as the baseline and prioritizes validating it, then filling only demonstrable gaps.

## 3. Phased implementation

### Phase 0 — Repository and migration baseline

- Read `AGENTS.md`, current progress/phase documentation, migration conventions, and relevant B4 source/tests.
- Inspect the merge commit and files from PR #109; identify the exact migration and existing test coverage.
- Inspect current `main`, open PRs, workflow configuration, and repository test commands.
- Inspect the Supabase schema and migration ledger in read-only mode.
- Record a baseline of tests, schema state, migration state, and outstanding review findings before editing.

**Exit criteria:** A concise gap list distinguishes already-implemented work from work still required. No production writes or migrations.

### Phase 1 — B4 regression coverage audit

Audit existing coverage before adding tests. Ensure the following behaviours are covered; add only missing cases:

1. Valid operational polygon is eligible for Tier A.
2. Valid corridor is eligible for Tier A and persists corridor clearance metadata.
3. Valid sweep geometry is eligible for Tier A and persists sweep metadata.
4. Incomplete or partial geometry is routed to Tier B.
5. Repaired/inferred/AI-derived geometry is routed to Tier B where required by the publication contract.
6. No valid operational geometry is routed to Tier C with a valid whitelisted `unplotted_reason`.
7. An invalid replacement does not destroy or overwrite the previously valid geometry.
8. A healthy re-parse replaces geometry and metadata atomically and clears stale preservation/review state as specified.

Also verify tier assignment and payload construction agree, and that superseded warnings retain the intended review/audit information.

**Exit criteria:** Every case has a focused automated regression test, or is explicitly documented as already covered by an existing test. No redundant test suite.

### Phase 2 — PostgreSQL/PostGIS execution validation

- Validate the PR #109 migration against a disposable PostgreSQL/PostGIS database configured to match the relevant Supabase schema objects, extensions, roles, and helper functions.
- Execute the migration in that disposable environment; do not apply it to Production.
- Verify the Tier-A QA-flag constraint and allowed reason vocabulary.
- Verify `corridor_clearance_nm` and sweep/geometry metadata are persisted and exposed by the active spatial view.
- Verify Tier-B active/superseded records appear in the review queue with QA and audit metadata.
- Exercise the lifecycle-safe geometry upsert path: successful replacement, invalid replacement, and rollback/error paths.
- Confirm transaction atomicity and preservation of the previous valid geometry on failed replacement.
- Record any differences between the disposable schema and the live Supabase schema.

**Exit criteria:** Migration applies cleanly in the disposable database and executable SQL assertions pass. If Supabase-specific behaviour cannot be reproduced locally, mark that exact check as requiring a Prototype-only validation step; do not claim it passed.

### Phase 3 — Supabase security and access review

Use the connected Supabase capabilities in read-only mode first:

- Inspect RLS enablement and policies for affected tables and views.
- Verify anonymous users cannot access private warning, audit, admin, or review-queue data.
- Verify authenticated access follows intended role boundaries.
- Inspect views and RPCs for security-invoker/definer behaviour and unintended privilege escalation.
- Review grants on affected tables, views, functions, and exposed schemas.
- Review Realtime publication exposure for affected tables.
- Run available Supabase security/performance advisors and triage findings relevant to this change.

Do not weaken RLS, expose service-role credentials, or change unrelated policies. Any necessary security migration must be minimal, justified, tested, and included in the single implementation PR.

**Exit criteria:** No unresolved critical/high security issue introduced by the B4 changes; remaining pre-existing findings are documented separately.

### Phase 4 — Integration and compatibility review

- Review PR #109's merged implementation against current `main`; do not reopen or recreate it.
- Confirm current parser, triage, persistence, view, and review-queue consumers remain compatible.
- Check existing warning lifecycle semantics and ensure no valid geometry or warning record is deleted as a side effect.
- Check migration ordering and naming against the repository's current conventions and the live migration ledger.
- Resolve only issues directly required for B4 completion and production readiness.

**Exit criteria:** No duplicate migration, incompatible payload change, or unintended lifecycle behaviour.

### Phase 5 — Full regression and verification

Run the repository's documented checks, including as applicable:

- Full Python unit-test discovery.
- Focused B4 and geometry persistence tests.
- Frontend tests and TypeScript/build checks if affected.
- Migration execution and SQL assertions in the disposable database.
- RLS/access tests and security-advisor review.
- Workflow/YAML validation for any changed automation.

Capture exact commands, results, skipped checks, and workflow run links. Do not describe a skipped or unavailable live-database check as passed.

**Exit criteria:** All required checks pass, or any external prerequisite is explicitly listed with evidence and a safe follow-up.

### Phase 6 — Documentation and single implementation PR

- Update `PROGRESS.md` (or the repository's current progress log) with phase-by-phase evidence.
- Update the relevant plan/technical documentation with migration execution results, schema expectations, security findings, and known limitations.
- Keep `AGENTS.md` aligned only if the workflow or safety rules materially change.
- Open one implementation PR containing all code, tests, and required migration/documentation changes.
- Include a concise summary, test evidence, migration notes, Supabase validation status, and explicit review checklist.
- Keep the implementation PR open until CI, review, and required Prototype validation are complete.

**Exit criteria:** One reviewable implementation PR contains all required work and complete verification evidence.

## 4. Safety constraints

- Never delete warnings, parsed records, or previously valid geometry to make a test pass.
- Invalid replacement must preserve the previous valid geometry and must not partially update metadata.
- No Production migration, write, repair, or schema mutation during planning or local validation.
- Do not apply a Supabase migration until the disposable execution checks pass and explicit approval is given for the target environment.
- Do not weaken RLS or expose service-role credentials.
- Keep fixtures and destructive lifecycle tests isolated from live data.
- Preserve unrelated open PRs, including PR #143.
- Avoid unrelated parser redesign, feature work, and UI changes.

## 5. Definition of done

- [ ] Phase 0 baseline and gap list recorded.
- [ ] All eight B4 regression behaviours covered by existing or newly added tests.
- [ ] PR #109 migration executes successfully in a disposable PostgreSQL/PostGIS environment.
- [ ] Geometry replacement/preservation and metadata assertions pass.
- [ ] Active-spatial and Tier-B review-queue contracts verified.
- [ ] RLS, grants, RPC/view security, and Realtime exposure reviewed.
- [ ] Full applicable test/build suite passes.
- [ ] No unintended production data or schema changes.
- [ ] Progress and technical documentation updated with evidence.
- [ ] One implementation PR opened and ready for review.

## 6. Execution protocol

Work in the order above. Before each phase, state its scope and acceptance checks. Make minimal changes, verify each change, and update the progress log with evidence. If a check depends on unavailable credentials or environment access, report it as blocked rather than simulate success. Do not merge the implementation PR or apply a Production migration without the required review and explicit approval.


## 7. Live Supabase revalidation — next execution scope

This section supersedes any earlier assumption that the Production security and Realtime findings have already been corrected. A fresh read-only Supabase check on 2026-12-27 reconfirmed the live state.

### Phase 7A — Confirm target projects and establish safe baseline

- Reconfirm the linked account/project identity and project health before every operation.
- Production project `ocqpfbkuiomzhbxxvemi` is `ACTIVE_HEALTHY`.
- Both connected NAVAREA Prototype projects (`lkdbnmrzuxarrbgjzesd` under Primary and `blvbymxdxibippjitkhh` under PROTOTYPE) are `INACTIVE`.
- Capture current migration ledger, view options, view grants, RLS policies, publication members, and relevant table/function grants in a timestamped evidence record.
- Keep this phase read-only. Do not restore, create, pause, or otherwise change project state without explicit user approval and a cost check where applicable.

**Exit criteria:** Project identity and current state recorded; no database writes.

### Phase 7B — Reconcile migration history safely

- Compare every repository migration filename with the live Production migration ledger.
- Map legacy 8-digit repository migrations to live 14-digit ledger entries using migration names, SQL fingerprints, and resulting schema state.
- Investigate the four repository migrations absent from the ledger: `20261120170000`, `20261120180000`, `20261120190000`, and `20261215150000`.
- Produce a reviewed mapping table with one of: applied-and-mapped, not-applied, superseded, or ambiguous.
- Inspect SQL effects and dependencies for every not-applied/ambiguous migration before proposing any ledger repair or application.
- Do not insert/delete/update ledger rows or run migrations in Production during this phase.

**Exit criteria:** Every migration is accounted for with evidence; ambiguous entries are isolated; a safe ordered rollout proposal is documented. Any Production ledger repair remains a separate explicitly approved operation.

### Phase 7C — Validate PR #146 changes in Prototype

- Do not use Production as a test environment.
- If an already-approved active Prototype is available, apply the PR migrations there in repository order and run the live auth/RLS/view/Realtime checks.
- If Prototype remains inactive, stop at this gate and request explicit approval before restoring or creating any environment. Check and disclose any cost before proceeding.
- Verify anonymous review-queue denial; authenticated non-admin denial; authenticated admin access; service-role access; public active/archive/unverified view contracts; and the frontend review-queue column contract.
- Verify actual Realtime event delivery for `nav_warnings` and `nav_warning_geometries`, while confirming audit/admin tables are not published.
- Re-run the geometry replacement lifecycle against isolated Prototype fixtures and verify prior geometry is preserved on partial invalid replacement.

**Exit criteria:** Live Supabase auth, view, grants, and Realtime checks pass in Prototype, or the exact blocked checks are recorded with evidence.

### Phase 7D — Production rollout decision and controlled execution

- Complete migration-ledger reconciliation and Prototype validation first.
- Present the exact ordered Production migration list, expected schema/security/publication changes, rollback/mitigation approach, and verification queries.
- Obtain explicit user approval for Production migration/security/Realtime changes before executing any DDL or ledger operation.
- Apply only the approved migrations in order; do not combine ledger repair with application unless separately justified and approved.
- Verify review queue access, public view compatibility, RLS, migration ledger, and Realtime publication after deployment.
- If approval is not given, keep PR #146 open and report Production as not deployed.

**Exit criteria:** Production checks pass after explicitly approved rollout, or Production remains unchanged and the PR remains blocked.

### Phase 7E — Finalize the existing single PR

- Keep all remaining code, SQL tests, documentation, and evidence in existing branch `build/integration` and PR #146. Do not open another PR.
- Update this plan, `PROGRESS.md`, and `REVIEW_FINDINGS.md` after each phase with exact evidence and dates.
- Run current-head CI after the final changes; record skipped live tests accurately.
- Obtain independent review and any available preview/browser verification. Do not claim these gates passed without evidence.
- Keep PR #146 draft until required checks and reviews are complete; mark ready only when the agreed gates are satisfied. Do not merge without user direction.

**Exit criteria:** One PR contains the final implementation and evidence, with all unresolved environment/approval gates explicitly identified.


## 8. Execution evidence — 2026-12-27

### Step 0 refresh

- Current branch head: `30cfff34ec3df66be3098a5e5629c0d8602b3d17`.
- `build/integration` remains 45 commits ahead of `main`, 0 behind at the initial refresh; the subsequent commits are limited to SQL regression tests, CI dependency installation/test isolation, and documentation.
- PR #146 remains the single open Draft implementation PR.
- `AGENTS.md`, `README.md`, `agent.md`, the plan, progress, review findings, migration directory, CI workflows, and relevant triage/test modules were inspected. `CLAUDE.md` is absent.
- Current-head Unit Tests run #811 passed: 1,054 tests, 3 skipped. The 3 skips are live Supabase E2E tests without scratch credentials.
- Current-head B4 PostGIS integration run #24 passed with PostgreSQL 17/PostGIS and `wal_level=logical`.
- Current-head frontend CI in run #811 passed: Bun install, TypeScript check, and production build.
- Python CI now installs `requirements.txt`. This exposed tests that mocked only the REST Gemini transport while the installed SDK was now the primary transport. The tests were updated to mock the SDK and model-verification request separately; final run #811 passed.

### Additional B4 regression coverage

Added two disposable SQL cases to `tests/sql/b4_assertions.sql`:
- I — no previous geometry + one valid and one invalid candidate: retain the valid candidate, route to Tier B, and set `has_incomplete_zone`.
- J — no previous geometry + all invalid candidates: route to Tier C with `no_valid_geometry` and persist no geometry.

Both passed in B4 PostGIS integration run #24. A further explicit assertion now verifies that a superseded Tier-B warning remains visible to an authenticated admin in the review queue; it passed in B4 PostGIS run #35. The first placement of that assertion under the database owner correctly returned no rows because the view is admin-gated; the assertion was moved into the authenticated-admin test transaction. The existing Python suite already covers inferred and AI-parsed geometry routing to Tier B.

### Phase 7A — project identity and state

Fresh Supabase project checks confirm:
- Primary / NAVAREA PRODUCTION: `ocqpfbkuiomzhbxxvemi`, `ACTIVE_HEALTHY`.
- Primary / NAVAREA PROTOTYPING: `lkdbnmrzuxarrbgjzesd`, `INACTIVE`.
- PROTOTYPE account / NAVAREA PROTOTYPING: `blvbymxdxibippjitkhh`, `INACTIVE`.
- Both Prototype organizations report the Free plan.
- No project was restored, created, or otherwise modified.

**Phase 7A complete.**

### Phase 7B — migration-ledger reconciliation

The live ledger still contains 11 versions. The eight September/early-October entries are historical ledger entries whose corresponding source files are absent from the current repository migration directory. They cannot be fingerprint-mapped from this checkout alone.

| Live ledger version | Ledger name | Repository mapping / evidence |
|---|---|---|
| `20260918161559` | `create_navarea_tables` | Historical ledger-only entry; source file absent |
| `20260918161651` | `add_missing_columns` | Historical ledger-only entry; source file absent |
| `20260918182006` | `nav_warnings_map_view` | Historical ledger-only entry; source file absent |
| `20260918182020` | `archive_nav_warnings` | Historical ledger-only entry; source file absent |
| `20260918182100` | `harden_archive_fn_permissions` | Historical ledger-only entry; source file absent |
| `20260918184510` | `grant_service_role_dml` | Historical ledger-only entry; source file absent |
| `20260918184609` | `harden_internal_table_rls` | Historical ledger-only entry; source file absent |
| `20261005113949` | `create_nav_warnings_admin_view` | Historical ledger-only entry; source file absent |
| `20261115051416` | `audited_severity_backfill` | Maps by migration name to `20261115_audited_severity_backfill.sql` |
| `20261120085120` | `block_spatial_ref_sys_api_writes` | Maps by name and live function to `20261120_spatial_ref_sys_api_write_guard.sql` |
| `20261120150000` | `sync_spatial_ref_sys_api_guard` | Exact repository version match |

The following repository migrations remain absent from the ledger, but their intended schema effects were found in Production:

| Missing version | Live schema evidence | Assessment |
|---|---|---|
| `20261120170000` | Internal audit/operations tables deny anon/authenticated SELECT while service_role retains SELECT; admin tables deny anon SELECT while authenticated SELECT remains; tested non-CRUD privileges are absent | Effect present; migration provenance unknown |
| `20261120180000` | Archive and unverified-spatial views have `security_invoker=true` | Effect present; migration provenance unknown |
| `20261120190000` | `private.block_spatial_ref_sys_writes()` exists and its live definition contains the PostgREST error-header detail | Effect present; migration provenance unknown |
| `20261215150000` | `public.find_route_warning_candidates(jsonb, double precision)` exists and its definition uses `ST_DWithin` and GeoJSON | Effect present; migration provenance unknown |

The `authenticator` role's `pgrst.db_pre_request` setting points to `private.block_spatial_ref_sys_writes`, consistent with the recorded 20261120150000 guard migration.

**Phase 7B remains Partial:** schema effects are present for all four missing versions, but the ledger does not record them and the original application provenance cannot be proven from live schema alone. Do not reapply or mark them applied automatically. Manual migration-history reconciliation remains required before Production rollout.

### Fresh security/advisor review

The current Production advisor results include:
- ERROR: `nav_warnings_active_spatial` and `nav_warnings_review_queue` are still flagged as security-definer views.
- ERROR: `spatial_ref_sys` has RLS disabled (pre-existing PostGIS extension/schema issue).
- WARN: PostGIS extension remains in `public`.
- WARN: `public.rls_auto_enable()` and PostGIS `st_estimatedextent` overloads are reported as security-definer functions executable by API roles. `rls_auto_enable()` is registered as the `ensure_rls` `ddl_command_end` event trigger; it is not part of the B4 application RPC surface. `public.is_admin()` is intentionally security-definer and returns only the caller's server-controlled `app_metadata.role = admin` boolean.
- Performance INFO/WARN: two unindexed foreign keys, nine RLS initplan findings, six multiple-permissive-policy findings, two duplicate-index findings, and unused-index/no-primary-key advisories on existing backup/internal tables.

These findings are documented as pre-existing and outside this B4 plan unless they directly affect the new review-queue/publication changes. No unrelated Production policy, extension, index, or schema changes were made.

### Remaining gated phases

- Phase 7C: blocked because both Prototype projects are inactive. Restoring either project is an environment change and requires explicit approval. No project was restored.
- Phase 7D: Production migration/security/Realtime rollout remains blocked pending completed ledger reconciliation, Prototype validation, and explicit Production approval.
- Phase 7E: manual review of all PR-changed files and relevant B4 code/tests completed. No independent reviewer/subagent or `/code-review` / `/security-review` command is available. PR #146 has no submitted reviews or review threads. No backend Vercel preview exists and the available browser connector cannot navigate to a new preview, so browser-flow verification is blocked.

No Production DDL/DML, grants/revokes, RLS policy changes, publication changes, ledger writes, project restores, or new project/branch creation were performed.


### Final current-head verification — 2026-12-27

- Current branch head: `1c08401f41c2f65da9169691508b7cea8174bb84`.
- Unit Tests run #816 on the immediately preceding code head passed: 1,054 tests, 3 skipped. The subsequent commit changed only SQL assertions.
- B4 PostGIS integration run #35 passed on current head and confirmed the added superseded Tier-B review-queue assertion under the authenticated-admin role.
- The initial B4 run #34 failed because the new assertion was executed as the database owner, which correctly does not satisfy the admin-only review predicate. The test was corrected to run under the authenticated admin role; no production migration change was required.


### Additional read-only compatibility finding

A final cross-check of the legacy source-registry migration and live Production catalog found:
- `20261112_rpc_write_security_and_sources_registry.sql` defines a public SELECT policy on `sources_registry` and grants authenticated/service-role execution on `upsert_nav_warning`.
- Production currently has RLS enabled on `sources_registry`, SELECT grants for anon/authenticated, but no RLS policies; its row count is zero, so API reads currently return no rows.
- Production `upsert_nav_warning(jsonb)` is SECURITY DEFINER and executable by `service_role`, `postgres`, and `supabase_admin`, but not `authenticated`. This is more restrictive than the older migration's authenticated grant and may reflect later hardening.
- `20261120170000_harden_internal_table_privileges.sql` explicitly says the source registry public-read contract is left unchanged, but the live no-policy state does not implement that contract.

This is a pre-existing source-registry compatibility/access discrepancy outside the B4 scope. It is recorded in `REVIEW_FINDINGS.md`; no policy or function grant was changed. A fix would need its own reviewed scope and explicit approval before any Production security change.

### Final current-head checks

- Current branch head: `a67d07ec5beed0dc75597b1d084491597a19d279`.
- Unit Tests run #820 passed: 1,054 tests, 3 skipped; frontend type-check and production build passed.
- B4 PostGIS run #42 passed on the current branch head, including the authenticated-admin superseded review-queue assertion.
- PR #146 remains open, Draft, unmerged. No Vercel project is connected to this backend repository; no preview/browser verification is available.


### Final CI after review-document updates

- Unit Tests run #823 on branch head `eed1e555ecfe562fd514f6bbc1247b13db8d21e6`: 1,054 passed, 3 skipped.
- Frontend type-check and production build in run #823 passed.
- B4 PostGIS integration run #47 on the same branch head passed.
- The only changes after the previously recorded run #820/#42 were documentation and PR metadata updates; no SQL or application behavior changed.


---

## 8. Implementation merge status — 2026-12-29

The implementation PR sequence is complete. This section supersedes earlier plan text that says PR #146 is still Draft/open or that PR #143 remains untouched/open.

| Order | PR | Implementation | Merge commit |
|---:|---|---|---|
| 1 | [#143](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/143) | Backup reliability and read-only release-drift audit | `5b14e184d23694e572b8827b4e5a2b641ea76cf3` |
| 2 | [#148](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/148) | NAVAREA cancellation shorthand parser fix | `df0660a0ac63ec116a730a88618b83dfd3c78a46` |
| 3 | [#147](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/147) | F10 admin-managed warning protection | `d2255deda6f7537b61ec45443f47c9e17255121b` |
| 4 | [#146](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/146) | B4 completion and additive security/view/Realtime migrations | `e339b7a046bf43120e0651f8d696e79cabbd6a2d` |

All four PRs were merged serially using squash merges. Their PR-head unit/PostGIS workflows passed as recorded in `PROGRESS.md`. This establishes implementation integration only; it does not establish live Supabase deployment or Production readiness.

### Updated completion assessment

- **Implementation and disposable regression coverage:** merged; the recorded PR-head Unit Tests, F10 PostGIS and B4 PostGIS workflows passed.
- **Parser correction:** merged separately in #148, keeping parser changes isolated from B4.
- **F10/B4 migration ordering:** preserved in the merged code. Apply the two F10 migrations first, followed by the B4 replacement migration and then its additive security/view/Realtime migrations, subject to the migration-ledger review and approved rollout.
- **Prototype validation:** remains gated until an active, explicitly approved Prototype environment and credentials are available. Do not restore/create a project without explicit approval and cost review.
- **Production migration-ledger reconciliation:** remains incomplete. Map legacy filenames and investigate repository versions absent from the live ledger; schema presence alone is insufficient evidence to repair history.
- **Production rollout:** not performed. No Production SQL, DDL/DML, grants, RLS, Realtime publication, warning/geometry data, or migration-ledger writes were made during PR merging.
- **Backup restore:** #143's actual database dump/restore test remains unverified because the PR notes that the `SUPABASE_DB_URL`-gated step had not run.
- **Post-merge CI/deployment:** must be checked on the resulting `main` commit before release readiness is declared.

### Remaining execution sequence

1. Inspect the current merged `main` migration directory and live Production migration ledger read-only.
2. Produce an evidence-backed mapping for legacy 8-digit migrations and the previously identified missing 14-digit versions. Do not mark a version applied solely because its schema objects exist.
3. Validate the complete F10 → B4 migration sequence in an approved active Prototype, including auth, RLS, view grants, Realtime and lifecycle behavior.
4. Run the #143 database dump/restore workflow with the required secret configured, confirming that the disposable restore is actually executed.
5. Review the final Production rollout SQL and rollback/verification steps. Request explicit approval before any Production mutation.
6. After an approved rollout, verify migration history, installed function definitions, access contracts, Realtime membership and warning/geometry invariants. Keep Production release status separate from GitHub merge status.

**Current plan state:** implementation PRs merged; validation and rollout phases remain gated. Do not mark the overall plan or Production release complete until the outstanding gates above have evidence.

## Current live-state addendum — 2026-12-29

This addendum supersedes earlier references in this plan to Production being unchanged and the connected Prototype being inactive.

- Production ocqpfbkuiomzhbxxvemi is ACTIVE_HEALTHY. Read-only structural verification confirms the six F10/B4 migration effects are present.
- The six corresponding versions (20261227070000, 20261227080000, 20261227090000, 20261227090500, 20261227091000, 20261227092000) are absent from the remote migration ledger. Reconcile the ledger with the supported Supabase CLI history-repair command only; do not reapply SQL.
- Prototype blvbymxdxibippjitkhh is ACTIVE_HEALTHY, but it is not aligned with the Production baseline: public.is_admin(), F10 source-revision/reversal objects, and the F10/B4 upsert changes are absent. No Prototype writes were made during this recheck.
- Disposable Unit Tests #906, F10 PostGIS #61, and B4 PostGIS #122 passed. Live Prototype auth/RLS/view/Realtime and lifecycle tests remain outstanding.
- PR #150 merged the corrected 91000 preflight (merge commit 54bf9d7102994b17f0133adef5c70e69031f36c7).

Current sequence: (1) reconcile the six Production ledger versions without executing migration SQL; (2) align Prototype baseline and verify its admin authorization contract; (3) apply/validate F10 then B4 in Prototype; (4) run live auth/RLS/view/Realtime and F10/B4 lifecycle tests; (5) perform any further Production action only with separate explicit approval.
