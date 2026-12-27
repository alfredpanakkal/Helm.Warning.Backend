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
     count(*) FILTER (WHERE status = 'superseded') AS superseded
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
4. Confirm the migration list contains exactly the two F10 versions as applied. Leave PR #146 unmerged until its later function replacement is reviewed and confirmed to retain this same guard and fingerprint projection.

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


## Follow-up: severity RPC guard

The service-role-only `admin_set_nav_warning_severity` RPC checks optimistic locking but does not itself reject `edited_by_admin`, `verified_by_admin`, or superseded rows. Its current backfill caller filters protected records, but direct service-role invocation can still alter severity. Track a separate follow-up to add the protection predicate at the RPC boundary and a disposable Postgres regression test. It is deliberately not changed in F10.
