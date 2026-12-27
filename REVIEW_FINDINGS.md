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


## Continuation review — 2026-12-27

### Additional findings

| ID | Severity | Location | Problem | Fix / disposition | Status |
|---|---|---|---|---|---|
| F-010 | Minor | `tests/sql/b4_assertions.sql:150-192` | SQL lifecycle tests did not explicitly cover a partial-invalid candidate set when no prior geometry exists, or an all-invalid candidate set with no prior geometry. These exercise separate branches in the atomic replacement RPC. | Added cases I and J: one valid + one invalid candidate retains the valid geometry and routes Tier B; all-invalid candidates route Tier C with `no_valid_geometry`. | Fixed; B4 PostGIS run #24 passed. |
| F-011 | Minor | `.github/workflows/tests.yml`; `tests/test_supabase_parsing_audit.py:441-530` | Unit CI did not install declared Python requirements. Once requirements were installed, two tests incorrectly mocked only the REST transport while the installed Gemini SDK was preferred; proposal mode also needed a separate mock for model verification. | CI now installs `requirements.txt`; tests mock the SDK generation call and model-verification REST call independently. No production Gemini behavior changed. | Fixed; Unit Tests run #811 passed 1,054 tests with 3 skipped. |

### Fresh live Production state

- `nav_warnings_active_spatial` and `nav_warnings_review_queue` remain security-definer views with anon SELECT grants. F-001 is fixed in PR code but remains a Production rollout blocker.
- `supabase_realtime` still contains `manual_ingest_queue` only; warning/geometry tables remain absent. F-005 is fixed in PR code but remains a Production rollout blocker.
- Migration ledger still has four missing repository versions. Live schema effects for all four were found, but migration provenance is unproven. F-006 remains open.
- Both Prototype projects remain inactive. F-008 remains open.

### Advisor findings triage

The current Supabase security advisor reports:
- Two ERROR security-definer views: `nav_warnings_active_spatial`, `nav_warnings_review_queue` (F-001).
- One ERROR RLS-disabled `spatial_ref_sys` table and one WARN PostGIS extension in public. These are pre-existing extension/schema findings and outside the B4 change.
- WARNs for `public.rls_auto_enable()`, PostGIS `st_estimatedextent` overloads, and `public.is_admin()`. `rls_auto_enable()` is registered as the `ensure_rls` DDL event trigger; it is not a normal B4 application RPC. `is_admin()` is intentionally security-definer, callable by authenticated users, and returns only the server-controlled admin metadata role comparison.
- Performance advisors report two unindexed FKs, nine RLS initplan findings, six multiple-permissive-policy findings, two duplicate indexes, plus unused-index and no-primary-key advisories on existing internal/backup tables.

No unrelated Production security policy, schema, extension, or index was changed.

### Whole-change review and delivery limitations

Reviewed all 12 files changed in PR #146, the relevant triage/payload implementation, existing B4 and migration-contract tests, migration order, CI workflows, and the live Supabase view/RPC/grant/publication contracts. No new Critical or Major code defect was found in the current PR diff during this manual review.

A fresh-context reviewer/subagent and `/code-review` / `/security-review` command are not available in this session. PR #146 currently has no submitted reviews or review threads. No backend Vercel preview is configured for this repository, and the available browser connector cannot navigate to a new preview. Independent review and browser-flow verification therefore remain unverified and are not claimed as passed.

### Current verdict

**Not ready to merge.** The implementation and disposable tests pass, but the PR remains Draft because Prototype validation, migration-ledger provenance reconciliation, explicit Production rollout approval, independent review, and preview/browser verification are outstanding.


| F-012 | Minor | `tests/sql/b4_assertions.sql` (superseded Tier-B review-queue assertion) | The new assertion initially queried the admin-only review view while running as the database owner, so the view correctly returned no rows and the test failed. | Move the assertion into the authenticated-admin transaction with the admin JWT claim. This validates the actual operator access contract rather than bypassing it. | Fixed; B4 PostGIS run #35 passed on current branch head. |

### Final current-head verification

- Current branch head at final B4 run: `1c08401f41c2f65da9169691508b7cea8174bb84`.
- Unit Tests run #816 passed 1,054 tests with 3 skipped; frontend type-check/build passed. The only later code change before B4 run #35 was SQL assertion placement.
- B4 PostGIS run #35 passed, including A–J lifecycle cases, admin-only review queue, explicit superseded Tier-B visibility, public view contracts, and Realtime publication assertions.
- F-010, F-011, and F-012 are fixed. No new Critical or Major code defect was found in the manual review.
- F-001, F-005, F-006, and F-008 remain open as Production/environment rollout gates. F-007 and F-009 remain environment/reviewer limitations.


| F-013 | Minor | `public.sources_registry`; `migrations/20261112_rpc_write_security_and_sources_registry.sql:48-75`; live Production RLS catalog | The legacy migration defines a public SELECT policy, but Production currently has RLS enabled, anon/authenticated SELECT grants, and no policies. The table currently contains zero rows, so API reads return no rows. The same legacy migration grants authenticated EXECUTE on `upsert_nav_warning`, while Production currently limits execution to service_role and platform/admin roles. | Documented as a pre-existing source-registry access/provenance discrepancy outside the B4 scope. Do not broaden policy or RPC grants without a separate reviewed decision; no Production changes made. | Open — out of scope for B4; requires a separate explicit Production security-policy decision. |

### Final verification after source-registry review

- Unit Tests run #820 passed 1,054 tests with 3 skipped; frontend checks passed.
- B4 PostGIS run #42 passed on the same branch head, including the authenticated-admin superseded warning assertion.
- The source-registry finding is a pre-existing access mismatch, not a defect introduced by PR #146. It is not a Critical or Major B4 regression.
- No Production policy/grant/DDL changes were made.


### Latest CI evidence

- Unit Tests run #823: 1,054 passed, 3 skipped.
- Frontend type-check and production build in run #823: passed.
- B4 PostGIS run #47: passed.
- These checks ran on commit `eed1e555ecfe562fd514f6bbc1247b13db8d21e6`; subsequent commits only update review/progress documentation.
