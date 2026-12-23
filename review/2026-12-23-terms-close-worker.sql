-- REVIEW ONLY: server closure worker resolves the revised terms first. The complete cancellation/refund routing for all bots and humans is still required before deployment.
BEGIN;
CREATE OR REPLACE FUNCTION dfc_private.close_due_tournament_registrations()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  v_errors integer := 0;
begin
  -- Resolve pending revisions before potentially closing registrations.
  for v_id in
    select t.id from public.dfc_z37_tournaments t
    join dfc_private.tournament_terms_revision_candidate r on r.tournament_id=t.id and r.state='pending'
    where t.state='open' and (r.confirm_until<=clock_timestamp() or not exists(
      select 1 from dfc_private.tournament_terms_consent_candidate c where c.revision_id=r.id and c.decision='pending'))
    order by r.confirm_until,t.id for update of t skip locked
  loop
    begin
      perform dfc_private.advance_tournament_terms_candidate(v_id);
    exception when others then
      raise warning 'Revisión de condiciones % falló [%]: %',v_id,sqlstate,sqlerrm;
      v_errors:=v_errors+1;
    end;
  end loop;
  for v_id in
    select id from public.dfc_z37_tournaments
     where state = 'open' and least(registration_closes_at, starts_at) <= now()
       and not exists(select 1 from dfc_private.tournament_terms_revision_candidate r where r.tournament_id=dfc_z37_tournaments.id and r.state='pending')
     order by least(registration_closes_at, starts_at), id
     for update skip locked
  loop
    begin
      perform dfc_private.close_tournament_registration(v_id);
    exception when others then
      -- Roll back that tournament so the next scheduled run can safely retry.
      raise warning 'Cierre de torneo % falló [%]: %', v_id, sqlstate, sqlerrm;
      v_errors := v_errors + 1;
    end;
  end loop;
  return jsonb_build_object('errors', v_errors);
end
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.close_tournament_registration(p_tournament uuid, p_cancel boolean)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_t public.dfc_z37_tournaments%rowtype;
  v_funds public.dfc_z37_tournament_funds%rowtype;
  v_player record;
  v_count bigint;
  v_unknown bigint;
  v_fc numeric;
  v_diamonds numeric;
  v_balance numeric;
begin
  -- The registration RPC locks the same row before charging an entry.
  select * into v_t from public.dfc_z37_tournaments where id = p_tournament for update;
  if not found then return 'unchanged'; end if;
  if exists(select 1 from dfc_private.tournament_terms_revision_candidate r where r.tournament_id=p_tournament and r.state='pending') then
    if p_cancel then
      raise exception 'Resuelve la revisión de condiciones antes de cancelar el torneo';
    end if;
    if not dfc_private.advance_tournament_terms_candidate(p_tournament) then return 'not_due'; end if;
    select * into strict v_t from public.dfc_z37_tournaments where id=p_tournament;
  end if;
  if p_cancel then
    if v_t.state not in ('draft','open','locked') then return 'unchanged'; end if;
  elsif v_t.state <> 'open' and (v_t.state <> 'locked' or v_t.entry_closed_at is null) then
    return 'unchanged';
  end if;
  if not p_cancel and clock_timestamp() < least(v_t.registration_closes_at, v_t.starts_at) then
    return 'not_due';
  end if;

  select count(*), count(*) filter (where signup_currency is null),
         coalesce(sum(signup_amount) filter (where signup_currency IN ('fc','both')), 0),
         coalesce(sum(case when signup_currency='diamonds' then signup_amount when signup_currency='both' then signup_both_diamonds else 0 end),0)
    into v_count, v_unknown, v_fc, v_diamonds
    from public.dfc_z37_tournament_players
   where tournament_id = p_tournament and status = 'registered' and signup_cancelled_at is null;

  if not p_cancel and v_count >= greatest(v_t.min_players,v_t.paid_places) and v_t.state = 'locked' then return 'locked'; end if;
  if not p_cancel and v_count >= greatest(v_t.min_players,v_t.paid_places) then
    update public.dfc_z37_tournaments set state = 'locked', frozen_at = now(), updated_at = now()
     where id = p_tournament;
    return 'locked';
  end if;

  select * into v_funds from public.dfc_z37_tournament_funds
   where tournament_id = p_tournament for update;
  if not found or v_unknown > 0 or v_funds.fc_signup_gross <> v_fc
      or v_funds.diamond_signup_gross <> v_diamonds then
    raise exception 'Los recibos de inscripción no concuerdan con los fondos del torneo %', p_tournament;
  end if;

  -- Pre-lock the FC wallets, including the sponsor, in the same order used by reservation.
  perform 1 from public.rf_profiles w
   where (v_t.funded_fc > 0 and w.id = v_t.prize_sponsor_id)
      or exists (
        select 1 from public.dfc_z37_tournament_players p
         where p.tournament_id = p_tournament and p.status = 'registered' and p.signup_cancelled_at is null
           and p.signup_currency IN ('fc','both') and p.user_id = w.id
      )
   order by w.id for update;

  for v_player in
    select user_id, signup_currency, signup_amount
      from public.dfc_z37_tournament_players
     where tournament_id = p_tournament and status = 'registered' and signup_cancelled_at is null
     order by user_id
  loop
    perform dfc_private.refund_tournament_signup(p_tournament, v_player.user_id, v_player.signup_currency, v_player.signup_amount);
  end loop;

  if v_t.funded_fc > 0 then
    update public.rf_profiles set balance = balance + v_t.funded_fc, updated_at = now()
     where id = v_t.prize_sponsor_id returning balance into v_balance;
    if not found then raise exception 'No se encontró la cartera que reservó el premio del torneo %', p_tournament; end if;
    insert into public.rf_wallet_ledger(user_id, delta, balance_after, movement_type, reference)
    values(v_t.prize_sponsor_id, v_t.funded_fc, v_balance, 'TORNEO_PREMIO_LIBERADO',
      'DFC_TOURNAMENT_GUARANTEE:' || p_tournament || ':cancellation');
  end if;

  update public.dfc_z37_tournament_players set signup_cancelled_at = now()
   where tournament_id = p_tournament and status = 'registered' and signup_cancelled_at is null;
  update public.dfc_z37_tournament_funds set fc_signup_gross = 0, diamond_signup_gross = 0, updated_at = now()
   where tournament_id = p_tournament;
  update public.dfc_z37_tournaments set state = 'cancelled', funded_fc = 0, prize_sponsor_id = null,
    frozen_at = now(), updated_at = now() where id = p_tournament;
  return 'cancelled';
end
$function$
;
COMMIT;
