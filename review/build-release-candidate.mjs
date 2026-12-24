// Builds a review-only atomic SQL package. Does not connect to any database.
import {readFileSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {dirname,resolve} from 'node:path';
const root=resolve(dirname(fileURLToPath(import.meta.url)),'..');
const files=[
  "review/2026-12-23-torneo-cupos.sql",
  "review/2026-12-23-ranking-final.sql",
  "review/2026-12-23-copa-net-ledger.sql",
  "review/2026-12-23-free-hand-signed.sql",
  "review/2026-12-23-copa-personal-receipts.sql",
  "review/2026-12-23-copa-vip-versions.sql",
  "review/2026-12-23-copa-vip-admin-api.sql",
  "review/2026-12-23-tournament-bot-identities.sql",
  "review/2026-12-23-tournament-bot-enrollment.sql",
  "review/2026-12-23-rebuy-insufficient-only.sql",
  "review/2026-12-23-terms-consent-refunds.sql",
  "review/2026-12-23-terms-consent-actions.sql",
  "review/2026-12-23-terms-revision-stage.sql",
  "review/2026-12-23-terms-close-worker.sql",
  "review/2026-12-23-copa-notice-api.sql",
  "review/2026-12-23-copa-hand-scoring.sql",
  "review/2026-12-23-copa-final-engine.sql",
  "review/2026-12-23-copa-prize-settlement.sql",
  "review/2026-12-23-copa-final-visibility.sql",
  "review/2026-12-23-result-barrier.sql",
  "review/2026-12-23-diamond-pass-policy.sql",
  "review/2026-12-23-personal-signed-routing.sql",
  "review/2026-12-23-vip-path-engine.sql",
  "review/2026-12-23-vip-game-routing.sql",
  "review/2026-12-23-vip-game-api.sql",
  "review/2026-12-23-vip-terms-stage.sql",
  "review/2026-12-23-ranking-live.sql",
  "review/2026-12-24-absence-reconciliation.sql",
  "review/2026-12-24-shuffle-continuity.sql",
  "review/2026-12-24-tournament-bot-lifecycle.sql",
  "review/2026-12-24-tournament-bot-turns.sql",
  "review/2026-12-24-tournament-bot-admin.sql",
  "review/2026-12-24-tournament-bot-provision.sql"
];
const digest=s=>createHash('sha256').update(s).digest('hex');
const guardedTables=[
 'public.rf_domino_hands','public.rf_domino_seats','public.dfc_z37_tournaments','public.dfc_z37_tournament_players',
 'public.rf_profiles','public.dfc_diamond_wallet_z9','public.rf_admin_wallet','public.dfc_z15_admin_diamond_vault',
 'public.rf_domino_bot_fund_v17','public.dfc_bot_diamond_vault_z9','public.dfc_z16_table_diamond_wallet',
 'public.dfc_z37_tournament_funds','public.rf_domino_bot_claims_v17','public.rf_domino_bot_instances_v18'
];
const snapshots=[
 ['profiles','SELECT id,balance FROM public.rf_profiles'],
 ['diamonds','SELECT user_id,balance FROM public.dfc_diamond_wallet_z9'],
 ['admin_fc','SELECT id,balance FROM public.rf_admin_wallet'],
 ['admin_diamonds','SELECT id,balance FROM public.dfc_z15_admin_diamond_vault'],
 ['bot_fc','SELECT id,balance FROM public.rf_domino_bot_fund_v17'],
 ['bot_diamonds','SELECT id,balance FROM public.dfc_bot_diamond_vault_z9'],
 ['table_diamonds','SELECT * FROM public.dfc_z16_table_diamond_wallet'],
 ['tournament_funds','SELECT * FROM public.dfc_z37_tournament_funds'],
 ['registrations','SELECT * FROM public.dfc_z37_tournament_players'],
 ['ordinary_claims','SELECT * FROM public.rf_domino_bot_claims_v17'],
 ['ordinary_instances','SELECT * FROM public.rf_domino_bot_instances_v18'],
 ['events','SELECT id,state,starts_at,registration_closes_at,signup_mode,entry_fc,entry_diamonds FROM public.dfc_z37_tournaments']
];
const prefix=`-- RELEASE CANDIDATE ONLY. Manual approved maintenance window, complete backup and rollback plan required.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='90s';
-- Never wait behind live play or a concurrent balance change. All locks release on rollback.
LOCK TABLE ${guardedTables.join(',\n ')} IN SHARE ROW EXCLUSIVE MODE NOWAIT;
DO $release_guard$
BEGIN
 IF to_regclass('dfc_private.tournament_bot_account_pool_candidate') IS NOT NULL THEN
  RAISE EXCEPTION 'BLOCKED: candidate already or partially installed';
 END IF;
 IF EXISTS(SELECT 1 FROM public.rf_domino_hands WHERE status IN ('playing','shuffling'))
 OR EXISTS(SELECT 1 FROM public.rf_domino_seats WHERE state IN ('active','leave_after_hand'))
 OR EXISTS(SELECT 1 FROM public.dfc_z37_tournaments WHERE state IN ('locked','running','settlement_pending')) THEN
  RAISE EXCEPTION 'BLOCKED: active gameplay or pending tournament settlement';
 END IF;
END $release_guard$;
${snapshots.map(([n,q])=>'CREATE TEMP TABLE dfc_release_'+n+' ON COMMIT DROP AS '+q+';').join('\n')}
`;
const bodies=files.map(path=>{
 const raw=readFileSync(resolve(root,path),'utf8');
 const begins=[...raw.matchAll(/^\s*BEGIN\s*;\s*$/gim)],commits=[...raw.matchAll(/^\s*COMMIT\s*;\s*$/gim)];
 if(begins.length!==1||commits.length!==1||begins[0].index>=commits[0].index)
   throw Error('Unexpected transaction boundaries: '+path);
 if(raw.slice(commits[0].index+commits[0][0].length).trim())throw Error('Unexpected content after commit: '+path);
 const body=raw.slice(begins[0].index+begins[0][0].length,commits[0].index);
 return '-- '+path+' sha256='+digest(raw)+'\n'+body.trim();
});
const checks=snapshots.map(([n,q])=>` IF EXISTS((${q}) EXCEPT ALL SELECT * FROM pg_temp.dfc_release_${n})
 OR EXISTS(SELECT * FROM pg_temp.dfc_release_${n} EXCEPT ALL (${q})) THEN
 RAISE EXCEPTION 'BLOCKED: protected snapshot changed (${n})'; END IF;`).join('\n');
const output=prefix+'\n'+bodies.join('\n\n')+'\nDO $release_verify$\nBEGIN\n'+checks+`
 IF to_regclass('dfc_private.tournament_bot_account_pool_candidate') IS NULL THEN
  RAISE EXCEPTION 'BLOCKED: provisioning schema missing';
 END IF;
 IF has_function_privilege('authenticated','public.dfc_service_tournament_bot_provision_begin_candidate(uuid,uuid,integer)','EXECUTE') OR has_function_privilege('anon','public.dfc_service_tournament_bot_provision_finalize_candidate(uuid,uuid,integer,uuid)','EXECUTE') THEN
  RAISE EXCEPTION 'BLOCKED: service provisioning exposed';
 END IF;
END $release_verify$;
COMMIT;
`;
if(!process.argv[2])throw Error('Specify output file; this program generates SQL only');
writeFileSync(process.argv[2],output,{mode:0o600});
console.log('Candidate assembled: '+files.length+' migrations, SHA256 '+digest(output));
