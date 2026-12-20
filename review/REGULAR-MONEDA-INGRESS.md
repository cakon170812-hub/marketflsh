# Regular opted-in table ingress (review only)

Scope: normal/Por gane and paid_pass/Pintintín. Production catalog inspected read-only; isolated synthetic tests. No changes to current tables, production, real balances or draft.

| Existing path | Opted-in regular | Boundary / evidence |
|---|---|---|
| `rf_domino_join_v11`, `rf_domino_spectator_join_v110` | Deny | Existing fixture blocks them at config/exact-table before debit; old Flashcoin routes pass unchanged. |
| New exact join | Allow | Explicit terms revision, exact table, funded provisional seat; transaction-private admission context consumed before ready/start. |
| `rf_domino_resume_v11` | Allow same seat and live roster only | Existing receipt, exact wallet, seat and immutable live hand must agree; repeat resumes active seat without new buy-in, no new seat. Foreign, detached and expired cases must not mint a seat. |
| `rf_domino_012y_rejoin` | Deny | Legacy Points escrow re-entry creates a new seat; this is not normal-mode same-seat resume. Points behavior unchanged. |
| `rf_domino_topup_v012j` | Deny for now | Legacy FC transfer could override new mode or readiness. Dollar/FC/dia updated flows require explicit approved funding and locks. |
| `dfc_z16_table_diamond_deposit/withdraw` | Deny externally | Internal shared move permits only initial admission deposit from private transaction context. Settle/refund remains on canonical close. No generic withdrawal from reserved custody. |
| `rf_domino_bot_manage_v17/v18`, `rf_domino_bot_reconcile_idle_v199` | Skip | Their legacy fund, fee and seat flows are not new-currency-aware. Prevented at the manager before booking. |
| `rf_domino_rebalance_waiting_v189` | Skip dedicated opted-in configs | Rebalance transfers a seat between physical tables; same wallet/terms and receipt are tied to exact table. Older rebalances, tournament and Points seat moves, and raw writes cannot cross into/from an opted-in table because the row trigger blocks new insertion/relocation and unauthorized reactivation. |
| confirm / heartbeat / away / requested exit | Keep same-seat semantics | No new seat. Readiness does not bypass authoritative reserve. Review role grants and prove interactions with timeout/settlement on shared migration. |
| `rf_domino_012z1_recover`, watchdog/autostand and direct payouts | Not released | These can mutate or disburse existing custody rather than insert. Central ingress guard does not prove safe FC/diamond payments on these paths. Must provide exact terms-aware operations or route around with a verified safe recovery replacement; no blind disable leaving real balances stranded. |
| bot admin assignment / server ticks, legacy Points hooks, tournament reshuffles | No cross-mode authority | Existing row guard blocks cross-table writes; early manager skips scoped. Independently audit pre-seat side effects, older aliases, privileges, and admin UI bind paths before live. |

No publication. Preliminary persisted configurable terms and automatic reserve are further exercised here. Uses isolated fixture table/function names, no real accounts or money. Live migration must use complete protected schema & ACL and enforce new-only creations; do not deploy the review fixture.
