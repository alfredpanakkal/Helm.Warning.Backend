# Prototype migration ledger mapping

**Project:** NAVAREA PROTOTYPING `blvbymxdxibippjitkhh`  
**Applied:** 2026-12-29 through the connected Supabase migration action.

The Supabase migration action generated the remote ledger versions below at application time. These are not the original timestamp prefixes in the source files under `migrations/`. Keep this mapping with the Prototype audit so future operators can identify the exact source SQL without copying Prototype-only migrations into the Production CLI migration directory.

| Prototype ledger version | Ledger name | Source SQL |
|---|---|---|
| `20261229154207` | `warning_severity_contract` | `migrations/20261115_warning_severity_contract.sql` |
| `20261229154212` | `audited_severity_backfill` | `migrations/20261115_audited_severity_backfill.sql` |
| `20261229154217` | `route_warning_spatial_search` | `migrations/20261215150000_route_warning_spatial_search.sql` |
| `20261229154236` | `spatial_ref_sys_api_write_guard` | `migrations/20261120_spatial_ref_sys_api_write_guard.sql` |
| `20261229154242` | `fix_spatial_ref_sys_api_guard_response` | `migrations/20261120190000_fix_spatial_ref_sys_api_guard_response.sql` |
| `20261229154247` | `harden_remaining_public_views` | `migrations/20261120180000_harden_remaining_public_views.sql` |
| `20261229154252` | `is_admin_helper` | `migrations/20261227065000_is_admin_helper.sql` |
| `20261229154257` | `f10_source_revision_review_queue` | `migrations/20261227070000_f10_source_revision_review_queue.sql` |
| `20261229154302` | `f10_protect_admin_managed_warnings` | `migrations/20261227080000_f10_protect_admin_managed_warnings.sql` |
| `20261229154310` | `b4_atomic_geometry_replacement` | `migrations/20261227090000_b4_atomic_geometry_replacement.sql` |
| `20261229154316` | `security_invoker_warning_views` | `migrations/20261227090500_security_invoker_warning_views.sql` |
| `20261229154321` | `restrict_public_warning_reads` | `migrations/20261227091000_restrict_public_warning_reads.sql` |
| `20261229154326` | `publish_warning_realtime` | `migrations/20261227092000_publish_warning_realtime.sql` |
| `20261229154402` | `prototype_internal_acl_alignment` | `migrations/20261229001000_prototype_internal_acl_alignment.sql` |
| `20261229154452` | `align_prototype_rpc_execute_grants` | `migrations/20261229002000_align_prototype_rpc_execute_grants.sql` |

## Important separation

- These migrations were applied only to the Prototype project.
- The Prototype-only RPC grant migration assumes `public.enforce_nav_warning_write_access()` exists. Do not apply that file to Production; Production does not have that trigger function.
- Do not run `supabase db push` against Production to replay this Prototype migration set. Production already has the relevant schema effects, and the older severity-contract function replacement would overwrite the later F10/B4 upsert function if replayed in the wrong order.
- Production migration history reconciliation remains a separate six-version history-only repair, documented in `NAVAREA_PHASE0_AUDIT_20261229.md`.
