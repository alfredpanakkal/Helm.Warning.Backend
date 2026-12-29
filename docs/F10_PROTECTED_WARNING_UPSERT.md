# F10 — Protect admin-managed NAVAREA warnings

## Scope

The F10 migration set adds a private `nav_warning_source_revisions` inbox and replaces `public.upsert_nav_warning(jsonb)`. The function is based on the definition read from Production on 2026-12-27, retaining the live B4 partial-invalid-geometry behavior. It adds a conflict guard for existing rows carrying `edited_by_admin`, `verified_by_admin`, or `status = 'superseded'`.

When a conflict is protected, the function writes the incoming payload to `nav_warning_source_revisions`, keyed by warning UUID and an MD5 fingerprint used only for idempotency. The fingerprint is calculated from exactly the two semantic payload fields `master` and `geometries` (the complete JSON values, including all nested fields). Top-level run/envelope metadata such as `run_metadata`, generation IDs, attempt numbers, or sync timestamps is retained in `incoming_payload` but excluded from the fingerprint. Thus a run-only change increments `seen_count` on the existing item; a change to any field within `master` or `geometries` creates a distinct pending revision. Repeated identical revisions increment `seen_count` and refresh `last_seen_at`. The function returns the existing warning UUID and exits before any master-field, geometry, or derived-triage update. New warnings and ordinary existing warnings retain normal upsert behavior.

The revision table has RLS enabled and no `anon`/`authenticated` privileges or policies. It is not exposed through the public client or Realtime. Review pending items in the Supabase SQL Editor (trusted operator access):

```sql
SELECT canonical_id, source_id, incoming_payload, seen_count, first_seen_at, last_seen_at
FROM public.nav_warning_source_revisions
WHERE review_status = 'pending'
ORDER BY last_seen_at DESC;
```

After review, an operator may mark an item `reviewed` or `dismissed` with `reviewed_by`, `reviewed_at`, and `review_note`. This PR does not add automatic approval or application of queued payloads.

## Cancellation and supersession contract

The standard sync engine does not route source cancellation through `upsert_nav_warning`:

- Explicit CANCEL cross-references are resolved in `shared.sync_engine.resolve_cancel_cross_refs`. The status-only update with `status_basis = 'cancelled_by_cross_reference'` is audit-first and is applied only when `SYNC_APPLY_CANCEL_REFS=1`; the repository default is off. If unset, the resolver logs the evidence but leaves the target active. F10 does not change this existing gate.
- Credible complete-snapshot absence uses a status-only update with `status_basis = 'source_absence_verified_snapshot'`.
- Expiry uses a status-only update with `status_basis = 'expired_by_validity'`.
- NAVAREA IV, VIII, and XII source-specific cross-reference passes use direct status updates to `superseded` and demote Tier A to Tier B where required by the database CHECK.

These lifecycle writes remain separate from scraper upserts. F10 does not prevent them. The PostGIS regression test verifies that the database accepts the verified-warning status-only cancellation patch and preserves its admin QA flag and geometry. Before expecting explicit CANCEL cross-references to transition rows in Production, verify the scraper Actions environment has `SYNC_APPLY_CANCEL_REFS=1`. I did not enable it; changing that default is a separate operational decision because it activates source-driven cancellations.

## Other write paths reviewed

- `admin_save_nav_warning`: service-role-only human-admin override; it can update title/area/status/triage/QA/date fields and optionally replace geometry, with a `nav_warning_audits` row in the same transaction. This is an intentional operator write path, not a scraper path.
- `admin_set_nav_warning_severity`: service-role-only severity RPC. The backfill script filters admin-flagged and superseded rows before calling it, but the RPC itself does not repeat that protection check; a direct service-role invocation could change severity on a protected row.
- `scripts/backfill_issue_dtg.py`: fills only `valid_from` where it is still NULL and status is active; it does not replace existing values or geometry.
- `shared.sync_engine` and NAVAREA IV/VIII/XII supersession helpers: direct lifecycle status writes; they do not replace source title/text or geometry.
- `service_role` retains direct table DML privileges. F10 specifically closes the standard atomic scraper RPC path; it is not a blanket database trigger or a revocation of service-role privileges. Direct SQL/service-role writes outside the reviewed application paths remain privileged operations and must stay restricted operationally.
- Production also contains a legacy `archive_old_hydrobharat_warnings` SECURITY DEFINER function that can archive and delete old HydroBharat rows when invoked with `p_dry = false`. It is not part of the standard warning upsert path and is not changed by F10; invocation history/usage must be reviewed separately before any removal or change.

## Migration ledger and deployment

### Exact migration set and ordering (authoritative)

There are **two migrations required for F10 itself**, plus one later compatibility migration if the B4 branch is subsequently deployed:

| Order | Migration | Purpose | Required for F10? |
|---|---|---|---|
| 1 | `20261227070000_f10_source_revision_review_queue.sql` | Creates the private source-revision inbox, its constraints/indexes, RLS and grants. | Yes |
| 2 | `20261227080000_f10_protect_admin_managed_warnings.sql` | Adds cancellation-reversal audit columns/constraints and installs the guarded, B4-compatible `upsert_nav_warning(jsonb)`. | Yes |
| 3 | `20261227090000_b4_atomic_geometry_replacement.sql` | Later B4 function replacement; preserves the F10 inbox/guard while adding B4 geometry semantics. | No — separate PR #146 deployment dependency |

Apply migrations 1 and 2 together, in that order, as one transaction. Do not apply migration 3 as part of the F10 hotfix. If/when PR #146 is separately approved for deployment, migration 3 must be applied only after migrations 1 and 2, because it replaces the same function. Its guard now uses lifecycle basis and validity-extension conditions identical to F10.

The terminal lifecycle predicate is intentionally basis-aware:
- `cancelled + source_absence_verified_snapshot` may reopen only when the incoming payload is active (the warning has reappeared in source).
- `cancelled + cancelled_by_cross_reference` remains closed.
- `expired + expired_by_validity` may reopen only when incoming `valid_to` is non-NULL, later than the stored `valid_to`, and still in the future.
- `superseded`, all other cancelled/expired bases, and rows carrying admin edit/verification flags remain protected.

The F10 migration filenames and ordering above are the complete F10 SQL deployment set. The third migration is listed to prevent the later B4 replacement from undoing the guard; it is not an F10 migration and must not be included in the F10-only transaction.


Production's ledger currently ends at `20261120150000`; it does not record the live B4-compatible function definition. The live function itself was read directly and includes the B4 partial-invalid-geometry preservation code. F10 carries that live behavior forward and adds the guard plus the private revision inbox. Supabase CLI v3.8.0 is the current stable release as of 2026-12-27. CLI v3 uses `--remote` and requires `--yes` for unattended hosted mutations.

Apply F10 alone using the exact file below. Do not use `supabase db push` or `supabase migration up` for this hotfix: those commands apply all migrations absent from the remote history, which could also run unrelated pending repository migrations. Supabase documents that `db push` applies all migrations not yet in the remote ledger, while `migration repair` changes only the history record and does not execute SQL ([CLI reference](https://supabase.com/docs/reference/cli/supabase-status), [deployment guide](https://supabase.com/docs/guides/deployment/database-migrations)).

Exact operator sequence, after explicit Production approval. Neither F10 SQL file contains its own `BEGIN`/`COMMIT`; apply both together in one psql transaction:

```bash
# 1. Confirm the pinned/current CLI version and target migration history.
supabase --version  # expected: 3.8.0
supabase migration list --remote=ocqpfbkuiomzhbxxvemi

# 2. Apply only the two F10 migrations, atomically.
psql "$PRODUCTION_DB_URL" -X --single-transaction -v ON_ERROR_STOP=1 \
  -f migrations/20261227070000_f10_source_revision_review_queue.sql \
  -f migrations/20261227080000_f10_protect_admin_managed_warnings.sql

# 3. Stage only these F10 files for the CLI history-repair command.
# supabase/config.toml is committed in this branch and contains only a local project_id.
mkdir -p supabase/migrations
cp migrations/20261227070000_f10_source_revision_review_queue.sql \
  supabase/migrations/20261227070000_f10_source_revision_review_queue.sql
cp migrations/20261227080000_f10_protect_admin_managed_warnings.sql \
  supabase/migrations/20261227080000_f10_protect_admin_managed_warnings.sql

# 4. Record only the two F10 versions as applied (CLI v3 unattended confirmation).
supabase migration repair 20261227070000 20261227080000 \
  --status applied --remote=ocqpfbkuiomzhbxxvemi --yes

# 5. Confirm the exact F10 versions are recorded.
supabase migration list --remote=ocqpfbkuiomzhbxxvemi
```

Do not mark the missing B4 version as applied, do not insert a synthetic B4 ledger row, and do not repair any other version during this rollout. If step 2 succeeds but the ledger repair fails, stop and repair only the two F10 history entries; do not run a full migration batch. After the F10 migration succeeds, verify the installed function definition and run read-only assertions against existing protected records.

The F10 versions `20261227070000` and `20261227080000` precede PR #146's `20261227090000`. PR #146's later `CREATE OR REPLACE FUNCTION` migration must carry the same guard and revision-inbox write; otherwise it would replace the protected function with an unguarded one. PR #146 is not changed by this F10 branch.

## Evidence of prior overwrites

The Production audit table contains human verification and correction events for flagged rows, but it does not record scraper-upsert before/after values. The four verified warnings with recorded source-absence cancellations retain their `verified_by_admin` flags and stored geometry; the cancellation timestamps are later than the corresponding verification events. The four AI-corrected rows still hold the category values recorded in their correction audit patches. This is evidence that those sampled corrections remain present, not proof that no transient overwrite occurred. Available recent Postgres logs showed dashboard migration/query-editor statements, not historical scraper DML. No available history/log evidence conclusively proves a prior overwrite of admin-edited fields. The current unguarded Production function does prove that such overwrites were possible.

## Rollout checklist (F10 only — controlled pause, snapshot, verify, resume)

This is an operator procedure for a separately approved Production window. Nothing in this PR or this document performs these steps. Do not change `SYNC_APPLY_CANCEL_REFS` as part of this rollout; its code default remains off, so explicit CANCEL cross-references remain audit-only unless separately enabled by an approved operational change.

### 1. Pause ingestion

1. Confirm the Production project reference `ocqpfbkuiomzhbxxvemi` and obtain explicit approval for the maintenance window.
2. Pause scheduled scraper workflows and prevent manual dispatches for the affected NAVAREA sync jobs. Do not change workflow configuration as part of this PR.
3. Wait for in-flight scraper jobs to finish. Confirm there are no active ingestion runs before taking the snapshot.
4. Record the pause time (UTC), latest successful generation per source, and the current migration list.

### 2. Snapshot before applying SQL

1. Capture the current function definition and protected-row counts:
   ```sql
   SELECT pg_get_functiondef('public.upsert_nav_warning(jsonb)'::regprocedure);
   SELECT
     count(*) FILTER (WHERE qa_flags ? 'edited_by_admin') AS admin_edited,
     count(*) FILTER (WHERE qa_flags ? 'verified_by_admin') AS admin_verified,
     count(*) FILTER (WHERE status = 'superseded') AS superseded,
     count(*) FILTER (WHERE status = 'cancelled' AND status_basis = 'source_absence_verified_snapshot') AS snapshot_absence_cancelled,
     count(*) FILTER (WHERE status = 'cancelled' AND status_basis = 'cancelled_by_cross_reference') AS explicit_cancelled,
     count(*) FILTER (WHERE status = 'expired' AND status_basis = 'expired_by_validity') AS validity_expired
   FROM public.nav_warnings;
   ```
2. Take a restorable pre-change snapshot of the warning master and geometry tables. Store it outside the repository in the approved restricted backup location:
   ```bash
   SNAPSHOT_FILE="navarea-f10-prechange-$(date -u +%Y%m%dT%H%M%SZ).dump"
   pg_dump "$PRODUCTION_DB_URL" --format=custom \
     --table=public.nav_warnings \
     --table=public.nav_warning_geometries \
     --file="$SNAPSHOT_FILE"
   sha256sum "$SNAPSHOT_FILE"
   ```
3. Verify the dump exists, is non-empty, and its checksum is recorded. Retain the captured function definition and counts alongside the snapshot. Do not put the dump or database credentials in Git.

### 3. Apply only the F10 SQL

1. Confirm the CLI version and migration history:
   ```bash
   supabase --version  # expected: 3.8.0
   supabase migration list --remote=ocqpfbkuiomzhbxxvemi
   ```
2. Apply only migrations `20261227070000` and `20261227080000` together in one transaction:
   ```bash
   psql "$PRODUCTION_DB_URL" -X --single-transaction -v ON_ERROR_STOP=1 \
     -f migrations/20261227070000_f10_source_revision_review_queue.sql \
     -f migrations/20261227080000_f10_protect_admin_managed_warnings.sql
   ```
3. Stage only those two F10 files under `supabase/migrations`, then record only those two versions:
   ```bash
   mkdir -p supabase/migrations
   cp migrations/20261227070000_f10_source_revision_review_queue.sql \
     supabase/migrations/20261227070000_f10_source_revision_review_queue.sql
   cp migrations/20261227080000_f10_protect_admin_managed_warnings.sql \
     supabase/migrations/20261227080000_f10_protect_admin_managed_warnings.sql
   supabase migration repair 20261227070000 20261227080000 \
     --status applied --remote=ocqpfbkuiomzhbxxvemi --yes
   supabase migration list --remote=ocqpfbkuiomzhbxxvemi
   ```
4. Do not run `supabase db push`, `supabase migration up`, or any PR #146 migration. Do not fabricate or repair the missing B4 ledger entry. If SQL application succeeds but ledger repair fails, stop and reconcile only the two F10 history entries.

### 4. Verify before any scraper resumes

1. Read back `pg_get_functiondef('public.upsert_nav_warning(jsonb)'::regprocedure)`. Confirm the protection predicate, early return before geometry/triage writes, B4 partial-invalid-geometry branch, and semantic fingerprint projection are present.
2. Confirm the private inbox exists, RLS is enabled, anon/authenticated have no table privileges, service_role has the required access, and the inbox is not in Realtime.
3. Re-run the protected-row counts and compare them with the pre-change snapshot. Verify protected warning master fields and geometry counts/identities have not changed during the window.
4. Confirm the migration list contains exactly the two F10 versions as applied. Confirm snapshot-absence cancellations, explicit cross-reference cancellations, and validity expiries retain their pre-window counts and bases except for lifecycle transitions independently evidenced during the window. Leave PR #146 unmerged until its later function replacement is reviewed and confirmed to retain this same guard and fingerprint projection.

### 5. Resume in a controlled sequence

1. Resume one low-risk source workflow only; keep the remaining scraper workflows paused.
2. Allow that one sync to complete, then make the **first review-queue check before resuming the remaining sources**:
   ```sql
   SELECT id, canonical_id, source_id, revision_hash, seen_count,
          first_seen_at, last_seen_at, incoming_payload
   FROM public.nav_warning_source_revisions
   WHERE review_status = 'pending'
   ORDER BY last_seen_at DESC
   LIMIT 100;
   ```
3. Check that every pending item corresponds to a protected warning and a source revision actually rejected by the guard. Confirm repeat observations increment `seen_count`, while a changed `master` or `geometries` value creates a separate item. Run-only metadata must not create a separate item. Do not approve or apply queued payloads automatically.
4. If the queue contents and warning/geometry invariants are correct, resume the remaining scraper workflows in a controlled sequence and monitor their first completed generations. If anything is unexpected, keep the remaining workflows paused and investigate from the snapshot and source evidence.
5. Keep `SYNC_APPLY_CANCEL_REFS` unchanged. Explicit CANCEL references remain audit-only under the current default; do not treat a successful F10 rollout as enabling cancellation writes.

No Production changes are performed by this PR or its CI. The workflow uses a disposable PostgreSQL 17/PostGIS container and synthetic fixtures only.

No Production changes are performed by this PR or its CI. The workflow uses a disposable PostgreSQL 17/PostGIS container and synthetic fixtures only.



## Terminal lifecycle states and cancellation reversal contract

The upsert conflict predicate also treats `cancelled` and `expired` as terminal, using the existing-row alias `current_warning.status`. An incoming scraper payload with `status = 'active'` therefore cannot reopen either state. The rejected payload is recorded in the private source-revision inbox and the function returns before changing master fields, geometry, or triage. Intentional reactivation must be a separate audited operator action.

Cancellation ledger rows are append-only evidence. Reversal does not delete a row or change its original cancellation type. The F10 migration adds:

- `reversed_at`
- `reversed_by`
- `reversal_reason`
- `reversal_audit_id` (foreign key to the reversal audit event)

A cancellation is effective only while `reversed_at IS NULL`. Consumers calculating effective cancellations must filter on that predicate. Reversal sets all four reversal fields; the row remains available for audit and history.

The apply batch must capture the exact previous values in the cancellation audit patch, including `previous_status` and `previous_status_basis`, plus the exact applied values, `applied_status` and `applied_status_basis`. Reversal restores both previous fields from that audit patch. It must not infer a basis from the cancellation type or set it to NULL unless the recorded previous basis was NULL. It must abort if the warning no longer has the exact status and basis applied by that batch, or if the batch already has a reversal event.

### Reviewer identity is mandatory

The batch must reject an empty, placeholder, or generic reviewer identity before inserting ledger or audit rows. Set a transaction-local identity and fail closed:

~~~sql
BEGIN;
SET LOCAL app.navarea_cancel_reviewer_id = 'REPLACE_WITH_REAL_REVIEWER_ID';

DO $reviewer_guard$
DECLARE
  v_reviewer text := NULLIF(btrim(
    current_setting('app.navarea_cancel_reviewer_id', true)
  ), '');
BEGIN
  IF v_reviewer IS NULL
     OR upper(v_reviewer) IN (
       'REPLACE_WITH_REAL_REVIEWER_ID', 'TODO', 'UNKNOWN', 'PLACEHOLDER'
     )
     OR length(v_reviewer) < 3
     OR length(v_reviewer) > 128 THEN
    RAISE EXCEPTION 'A real reviewer ID is required; cancellation batch aborted';
  END IF;
END;
$reviewer_guard$;

-- Every apply/reversal audit insert must use:
-- current_setting('app.navarea_cancel_reviewer_id', true)
-- Never hard-code a placeholder operator ID.
~~~

### Reversal write ordering

Within one transaction:
1. Lock the 23 target warning rows and corresponding cancellation ledger rows.
2. Verify all current status/status_basis values still match the batch's recorded applied values.
3. Insert one `REVERSE_CANCEL` audit event per target, with the original cancellation ID.
4. Restore `status = diff_patch->>'previous_status'` and `status_basis = diff_patch->>'previous_status_basis'` from the original apply audit.
5. Set the matching ledger row's `reversed_at`, `reversed_by`, `reversal_reason`, and `reversal_audit_id`.
6. Assert exactly 23 warning rows, 23 ledger rows, and 23 reversal audit rows changed; otherwise raise and roll back.

Example effective-ledger query:

```sql
SELECT *
FROM public.nav_warning_cancellations
WHERE reversed_at IS NULL;
```

Production has no user-defined triggers on `nav_warnings`, `nav_warning_geometries`, `nav_warning_cancellations`, or `nav_warning_audits` in the read-only schema inspection. The disposable test schema includes the relevant foreign keys and CHECK constraints; the separate Prototype-only write-protection trigger is not a Production trigger and must not be bypassed.

## Follow-up: severity RPC guard

The service-role-only `admin_set_nav_warning_severity` RPC checks optimistic locking but does not itself reject `edited_by_admin`, `verified_by_admin`, or superseded rows. Its current backfill caller filters protected records, but direct service-role invocation can still alter severity. Track a separate follow-up to add the protection predicate at the RPC boundary and a disposable Postgres regression test. It is deliberately not changed in F10.


## 2026-12-28 lifecycle correction

The rollout verification must explicitly exercise the lifecycle contract on the disposable database before any Production approval: snapshot-absence cancellation reopens on source reappearance; explicit cross-reference cancellation stays closed; expiry reopens only on a strictly later future `valid_to`; and an unchanged/past `valid_to` leaves the warning expired. These assertions call the actual installed `upsert_nav_warning(jsonb)` function in both F10 and B4 PostGIS workflows. The Production rollout remains gated; this correction does not authorize any Production operation.


Disposable fixture note: the production-shaped warning schema requires both `source_id` and `raw_text`. Lifecycle regression fixtures supply these fields explicitly so the test exercises the actual Production NOT NULL contract rather than a relaxed test schema.


---

## Implementation merge status — 2026-12-29

The F10 implementation is merged to backend `main` through [PR #147](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/147), squash merge commit `d2255deda6f7537b61ec45443f47c9e17255121b`. The later B4 replacement migration was merged through [PR #146](https://github.com/alfredpanakkal/Helm.Warning.Backend/pull/146), squash merge commit `e339b7a046bf43120e0651f8d696e79cabbd6a2d`.

The F10 PostGIS regression workflow #56 and Unit Tests workflow #898 passed on the F10 PR head. The B4 PostGIS integration workflow #118 and Unit Tests workflow #899 passed on the B4 PR head. These are disposable CI validations, not live Supabase deployment evidence.

**Production status remains unchanged:** no F10 or B4 SQL was applied to Production, no migration-history entries were repaired, and no warning/geometry data, grants, RLS policies or Realtime publication settings were changed during the merge.

The deployment order in this document remains authoritative: apply F10 migrations `20261227070000` and `20261227080000` together in one transaction; only after that, and after the separate migration-ledger and Prototype gates are cleared, consider B4 migration `20261227090000` and its additive migrations. Do not use `supabase db push` or `supabase migration up` for the F10 hotfix. Explicit Production approval is still required.

Outstanding validation includes the live Prototype access/Realtime checks, evidence-backed migration-ledger reconciliation, and #143's optional real database dump/restore test. Merged implementation must not be described as deployed or production-ready until those checks are complete.

## Live-state addendum — 2026-12-29

The earlier Production-status statement above is a historical snapshot and is superseded by this read-only recheck:

- Production project ocqpfbkuiomzhbxxvemi is ACTIVE_HEALTHY.
- The six migration effects (F10 source-revision queue, protected upsert/reversal behavior, B4 atomic geometry preservation, security-invoker views, review-queue access, and Realtime publication) are structurally present in Production.
- The six corresponding versions (20261227070000, 20261227080000, 20261227090000, 20261227090500, 20261227091000, 20261227092000) are still absent from the remote migration ledger. Reconcile them with supabase migration repair; do not rerun their SQL.
- No live Production lifecycle regression test was run. The F10 and B4 PostGIS CI workflows passed against disposable fixtures only.
- The connected Prototype project is now active, but read-only checks show it lacks public.is_admin(), the F10 source-revision/reversal objects, and the updated F10/B4 upsert implementation. Prototype validation remains blocked pending baseline alignment.

PR #150 corrected the 91000 preflight in GitHub and is merged. This addendum records verification only; it does not authorize further Production changes.


## Superseding ledger-reconciliation addendum — 2026-12-29

The earlier F10-only rollout instructions above describe the original staged deployment. A fresh read-only audit now confirms that the schema effects of **all six** December F10/B4 migrations are already present in Production, while all six corresponding versions are absent from the remote migration ledger. Therefore, do not execute the SQL files again. After reviewing the evidence in [NAVAREA Phase 0 Live Audit](NAVAREA_PHASE0_AUDIT_20261229.md), reconcile only these six history entries with the interactive Supabase CLI v3 command:

```bash
supabase migration repair \
  20261227070000 20261227080000 20261227090000 \
  20261227090500 20261227091000 20261227092000 \
  --status applied --remote=ocqpfbkuiomzhbxxvemi
```

This is a migration-history-only operation; it does not execute SQL. Use the repository's documented CLI v3.8.0, review the confirmation prompt, and verify the result with `supabase migration list --remote=ocqpfbkuiomzhbxxvemi`. Do not run `db push`, `migration up`, or any of the six SQL files against Production. No other legacy migration versions are included in this repair.
