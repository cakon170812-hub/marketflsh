BEGIN;
ALTER TABLE public.dfc_z37_tournament_players ADD COLUMN signup_cycle integer NOT NULL DEFAULT 1 CHECK(signup_cycle>=1), ADD COLUMN signup_voluntary_cancelled boolean NOT NULL DEFAULT false;
ALTER TABLE public.dfc_z31_gift_cards ADD COLUMN refund_signup_cycle integer NOT NULL DEFAULT 1 CHECK(refund_signup_cycle>=1);
ALTER TABLE public.dfc_z31_gift_cards ADD CONSTRAINT dfc_refund_once_per_cycle UNIQUE(refund_tournament_id,recipient_id,refund_signup_cycle);
ALTER TABLE public.dfc_z31_gift_cards DROP CONSTRAINT dfc_refund_once;
-- Backfill only verifiably pre-close cancelled, unassigned, non-bot enrollments without a terms cancellation.
UPDATE public.dfc_z37_tournament_players p SET signup_voluntary_cancelled=true
FROM public.dfc_z37_tournaments t WHERE p.tournament_id=t.id AND t.state='open' AND t.entry_closed_at IS NULL
AND p.signup_cancelled_at IS NOT NULL AND p.signup_cancelled_at<least(t.registration_closes_at,t.starts_at)
AND p.status='registered' AND p.entry_confirmed_at IS NULL AND p.seat_table_id IS NULL
AND NOT EXISTS(select 1 from dfc_private.tournament_bot_instances_candidate i where i.tournament_id=t.id and i.user_id=p.user_id)
AND NOT EXISTS(select 1 from dfc_private.tournament_terms_consent_candidate c where c.tournament_id=t.id and c.user_id=p.user_id and c.decision='cancelled')
AND (p.signup_currency='free' OR ((p.signup_currency not in('fc','both') OR EXISTS(select 1 from public.dfc_z31_gift_cards g where g.refund_tournament_id=t.id and g.recipient_id=p.user_id and g.amount=p.signup_amount))
AND (p.signup_currency not in('diamonds','both') OR EXISTS(select 1 from public.dfc_diamond_moves_z9 d where d.event_key='DFC_TOURNAMENT_SIGNUP:'||t.id||':'||p.user_id||':refund' and d.recipient=p.user_id and d.amount=case when p.signup_currency='both' then p.signup_both_diamonds else p.signup_amount end))));

CREATE OR REPLACE FUNCTION public.dfc_web_register_tournament_signup_v2(p_tournament uuid, p_currency text, p_fc numeric, p_diamonds numeric, p_expected_cycle integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_t public.dfc_z37_tournaments%rowtype;
  v_signup public.dfc_z37_tournament_players%rowtype;
  v_currency text;
  v_amount numeric;
  v_fc numeric;
  v_diamonds numeric;
  v_balance numeric;
  v_ref text;
  v_cycle integer:=1;
  v_rejoin boolean:=false;
begin
  if v_user is null or not exists(select 1 from public.rf_profiles where id=v_user) then
    raise exception 'Inicia sesión para inscribirte' using errcode = '42501';
  end if;
  select * into v_t from public.dfc_z37_tournaments where id=p_tournament for update;
  if not found then raise exception 'No se encontró el torneo'; end if;

  select * into v_signup from public.dfc_z37_tournament_players
    where tournament_id=p_tournament and user_id=v_user for update;
  if found then
    if v_signup.signup_cancelled_at is null then
      if p_expected_cycle is not null and p_expected_cycle not in (v_signup.signup_cycle-1,v_signup.signup_cycle) then raise exception 'La inscripción cambió; recarga el torneo';end if;
      return jsonb_build_object('status','already_registered','currency',v_signup.signup_currency,'amount',v_signup.signup_amount,'signup_both_diamonds',v_signup.signup_both_diamonds,'signup_cycle',v_signup.signup_cycle);
    end if;
    if not v_signup.signup_voluntary_cancelled or p_expected_cycle is distinct from v_signup.signup_cycle
       or v_signup.status<>'registered' or v_signup.entry_confirmed_at is not null or v_signup.seat_table_id is not null
       or exists(select 1 from dfc_private.tournament_bot_instances_candidate i where i.tournament_id=p_tournament and i.user_id=v_user)
       then raise exception 'La inscripción no está disponible; recarga el torneo';end if;
    v_rejoin:=true;v_cycle:=v_signup.signup_cycle+1;
  elsif p_expected_cycle is not null and p_expected_cycle<>0 then
    raise exception 'La inscripción cambió; recarga el torneo';
  end if;
  if not v_t.visible or v_t.state <> 'open'
     or clock_timestamp() >= least(v_t.registration_closes_at,v_t.starts_at) then
    raise exception 'La inscripción está cerrada';
  end if;

  if v_t.entry_closed_at is not null or exists(select 1 from dfc_private.tournament_terms_revision_candidate where tournament_id=p_tournament and state='pending') then raise exception 'Las inscripciones están en pausa o cerradas';end if;
  if v_t.max_players is not null and (select count(*) from public.dfc_z37_tournament_players where tournament_id=p_tournament and signup_cancelled_at is null)>=v_t.max_players then raise exception 'Torneo lleno: no quedan cupos';end if;
  v_currency := p_currency;
  if p_currency IS NULL OR NOT (p_currency=v_t.signup_mode OR (v_t.signup_mode='either' AND p_currency IN ('fc','diamonds'))) OR p_currency='either' THEN raise exception 'Elige una modalidad de inscripción autorizada'; END IF;
  v_fc:=case when v_currency in ('fc','both') then v_t.entry_fc else 0 end;
  v_diamonds:=case when v_currency in ('diamonds','both') then v_t.entry_diamonds else 0 end;
  if p_fc is distinct from v_fc or p_diamonds is distinct from v_diamonds then raise exception 'Cambió el importe. Vuelve a abrir Torneos'; end if;
  v_amount:=case when v_currency='diamonds' then v_diamonds else v_fc end;
  if v_currency='free' and (v_t.guaranteed_fc<=0 or v_t.funded_fc<v_t.guaranteed_fc) then
    raise exception 'El premio de Administración aún no está reservado';
  end if;

  v_ref := 'DFC_TOURNAMENT_SIGNUP:'||p_tournament::text||':'||v_user::text||case when v_cycle>1 then ':cycle:'||v_cycle::text else '' end;
  if v_fc>0 then
    update public.rf_profiles set balance=balance-v_fc,updated_at=now()
      where id=v_user and balance>=v_fc returning balance into v_balance;
    if not found then raise exception 'Saldo Flash Coin insuficiente'; end if;
    insert into public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference)
      values(v_user,-v_fc,v_balance,'TORNEO_INSCRIPCION',v_ref);
  end if;
  if v_diamonds>0 then
    if not public.dfc_z9_diamond_transfer(v_user,null,v_diamonds,v_ref,'TORNEO_INSCRIPCION',true,
      jsonb_build_object('tournament_id',p_tournament)) then
      raise exception 'No se pudo confirmar el cargo de diamantes';
    end if;
  end if;

  if v_rejoin then
    update public.dfc_z37_tournament_players set signup_currency=v_currency,signup_amount=v_amount,
      signup_both_diamonds=case when v_currency='both' then v_diamonds else 0 end,
      registered_at=clock_timestamp(),signup_cancelled_at=null,signup_voluntary_cancelled=false,signup_cycle=v_cycle
    where tournament_id=p_tournament and user_id=v_user and signup_cancelled_at is not null;
    if not found then raise exception 'La inscripción cambió; recarga el torneo';end if;
  else
    insert into public.dfc_z37_tournament_players(tournament_id,user_id,signup_currency,signup_amount,signup_both_diamonds)
    values(p_tournament,v_user,v_currency,v_amount,case when v_currency='both' then v_diamonds else 0 end);
  end if;
  update public.dfc_z37_tournament_funds set
    fc_signup_gross=fc_signup_gross+v_fc,
    diamond_signup_gross=diamond_signup_gross+v_diamonds,
    updated_at=now()
    where tournament_id=p_tournament;
  if not found then raise exception 'Los fondos del torneo aún no están configurados'; end if;
  return jsonb_build_object('status','registered','currency',v_currency,'amount',v_amount,'signup_both_diamonds',case when v_currency='both' then v_diamonds else 0 end,'signup_cycle',v_cycle);
end
$function$;

CREATE OR REPLACE FUNCTION public.dfc_web_cancel_tournament_signup_v2(p_tournament uuid,p_expected_cycle integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); t public.dfc_z37_tournaments%rowtype; p public.dfc_z37_tournament_players%rowtype;
begin
 if uid is null then raise exception 'Inicia sesión' using errcode='42501'; end if;
 select * into t from public.dfc_z37_tournaments where id=p_tournament for update;
 if not found then raise exception 'Torneo no disponible'; end if;
 select * into p from public.dfc_z37_tournament_players where tournament_id=t.id and user_id=uid for update;
 if not found then raise exception 'No estás inscrito'; end if;
 if p_expected_cycle is distinct from p.signup_cycle then raise exception 'La inscripción cambió; recarga el torneo';end if;
 if p.signup_cancelled_at is not null then return jsonb_build_object('status','cancelled','signup_cycle',p.signup_cycle); end if;
 if t.state <> 'open' or t.entry_closed_at is not null or p.status<>'registered' or p.entry_confirmed_at is not null
 or t.registration_closes_at is null or clock_timestamp()>=least(t.registration_closes_at,t.starts_at) then
   raise exception 'Las inscripciones ya cerraron';
 end if;
 if exists(select 1 from dfc_private.tournament_bot_instances_candidate i where i.tournament_id=t.id and i.user_id=uid) then raise exception 'Solo Administración puede retirar un bot' using errcode='42501'; end if;
 perform dfc_private.refund_tournament_signup(t.id,uid,p.signup_currency,p.signup_amount);
 update public.dfc_z37_tournament_funds set
   fc_signup_gross=fc_signup_gross-case when p.signup_currency IN ('fc','both') then p.signup_amount else 0 end,
   diamond_signup_gross=diamond_signup_gross-case when p.signup_currency='diamonds' then p.signup_amount when p.signup_currency='both' then p.signup_both_diamonds else 0 end,
   updated_at=now()
 where tournament_id=t.id and fc_signup_gross>=case when p.signup_currency IN ('fc','both') then p.signup_amount else 0 end
 and diamond_signup_gross>=case when p.signup_currency='diamonds' then p.signup_amount when p.signup_currency='both' then p.signup_both_diamonds else 0 end;
 if not found then raise exception 'No se pudo conciliar el fondo de inscripción'; end if;
 update public.dfc_z37_tournament_players set signup_cancelled_at=clock_timestamp(),signup_voluntary_cancelled=true
 where tournament_id=t.id and user_id=uid;
 update dfc_private.tournament_terms_consent_candidate set decision='cancelled',decided_at=clock_timestamp()
 where tournament_id=t.id and user_id=uid and decision='pending';
 return jsonb_build_object('status','cancelled','signup_cycle',p.signup_cycle);
end $function$;

CREATE OR REPLACE FUNCTION dfc_private.refund_tournament_signup_pre_bot_candidate(p_tournament uuid, p_user uuid, p_currency text, p_amount numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_balance numeric;
  v_cycle integer;
  v_reference text;

begin
  select signup_cycle into strict v_cycle from public.dfc_z37_tournament_players where tournament_id=p_tournament and user_id=p_user;
  v_reference:='DFC_TOURNAMENT_SIGNUP:'||p_tournament||':'||p_user||case when v_cycle>1 then ':cycle:'||v_cycle::text else '' end||':refund';
  if p_currency = 'both' then
    perform dfc_private.refund_tournament_signup(p_tournament,p_user,'fc',p_amount);
    perform dfc_private.refund_tournament_signup(p_tournament,p_user,'diamonds',(select signup_both_diamonds from public.dfc_z37_tournament_players where tournament_id=p_tournament and user_id=p_user));
  elsif p_currency = 'fc' then
    if exists(select 1 from public.rf_wallet_ledger where user_id=p_user and reference=v_reference) then raise exception 'Devolución ya acreditada'; end if;
    insert into public.dfc_z31_gift_cards(id,refund_tournament_id,recipient_id,amount,origin_name,origin_detail,refund_signup_cycle)
    values(gen_random_uuid(),p_tournament,p_user,p_amount,'Devolución de torneo',
    'Inscripción devuelta · '||coalesce((select name from public.dfc_z37_tournaments where id=p_tournament),'Torneo')||' · Sin vencimiento. Reclama para acreditar tus Flash Coin.',v_cycle);
  elsif p_currency = 'diamonds' then
    if not public.dfc_z9_diamond_transfer(null, p_user, p_amount, v_reference,
        'TORNEO_INSCRIPCION_DEVUELTA', false, jsonb_build_object('tournament_id', p_tournament)) then
      raise exception 'Ya existe un movimiento para la devolución %', v_reference;
    end if;
  elsif p_currency is distinct from 'free' or p_amount is distinct from 0::numeric then
    raise exception 'Falta un recibo válido para la inscripción %', v_reference;
  end if;
end
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_public_tournament_signups()
 RETURNS TABLE(id uuid, name text, description text, artwork_key text, starts_at timestamp with time zone, registration_closes_at timestamp with time zone, entry_fc numeric, entry_diamonds numeric, guaranteed_fc numeric, prize_funded boolean, diamond_initial bigint, diamond_pass_cost bigint, diamond_minimum bigint, rebuy_fc numeric, rebuy_diamonds bigint, paid_places smallint, state text, registered_count bigint, my_registered boolean, can_register boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select t.id,t.name,t.description,t.artwork_key,t.starts_at,t.registration_closes_at,
    t.entry_fc,t.entry_diamonds,t.guaranteed_fc,
    (t.guaranteed_fc > 0 and t.funded_fc >= t.guaranteed_fc),
    t.diamond_initial,t.diamond_pass_cost,t.diamond_minimum,t.rebuy_fc,t.rebuy_diamonds,t.paid_places,
    case when t.state='draft' then 'scheduled' else t.state end,
    (select count(*) from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.signup_cancelled_at is null),
    exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.user_id=auth.uid() and (p.signup_cancelled_at is null or not p.signup_voluntary_cancelled)),
    (t.visible and t.state='open' and now()<t.registration_closes_at and now()<t.starts_at
     and t.entry_closed_at is null
     and not exists(select 1 from dfc_private.tournament_terms_revision_candidate r where r.tournament_id=t.id and r.state='pending')
     and (t.max_players is null or (select count(*) from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.signup_cancelled_at is null)<t.max_players)
     and not exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null and not p.signup_voluntary_cancelled)
     and (t.signup_mode<>'free' or (t.guaranteed_fc>0 and t.funded_fc>=t.guaranteed_fc)))
  from public.dfc_z37_tournaments t
  where (t.state='settled' and coalesce(dfc_private.result_until(t)>now(),true)) or (t.state<>'settled' and (t.archived_at is null or exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id=t.id and p.user_id=auth.uid()
    )) and ((t.state='draft' and t.visible and t.starts_at>now())
     or (t.state in ('open','locked','running','settlement_pending','settled') and (t.visible or exists(select 1 from public.dfc_z37_tournament_players member where member.tournament_id=t.id and member.user_id=auth.uid())))
     or (t.state='cancelled' and exists (
       select 1 from public.dfc_z37_tournament_players p
        where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null
     )))
  ) order by case when t.state in ('open','locked','running','settlement_pending') then 0 when t.state='draft' then 1 else 2 end,
    case when t.state in ('open','locked','running','settlement_pending','draft') then t.starts_at end,
    case when t.state in ('settled','cancelled') then t.starts_at end desc,t.id
  limit 100
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z39_tournament_entry_catalog()
 RETURNS SETOF jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select to_jsonb(s) || jsonb_build_object('orbit_created',t.created_at,'orbit_design',(select design from public.dfc_orbita_config where tournament_id=t.id)) || jsonb_build_object(
    'signup_mode',t.signup_mode,
    'signup_cycle',coalesce(p.signup_cycle,0),
    'my_voluntary_cancelled',coalesce(p.signup_voluntary_cancelled,false),
    'my_signup_currency',p.signup_currency,
    'my_signup_amount',p.signup_amount,
    'my_signup_both_diamonds',p.signup_both_diamonds,
    'my_prize_diamonds',(select award.diamond_amount from public.dfc_z37_tournament_prizes award where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_minutes', t.entry_minutes,
    'archived_at', t.archived_at,
    'max_negative_diamonds', t.max_negative_diamonds,
    'rebuy_max', t.rebuy_max,
    'entry_deadline', t.starts_at + make_interval(mins => t.entry_minutes),
    'entry_closed_at', t.entry_closed_at,
    'entry_confirmed_at', p.entry_confirmed_at,
    'entry_eliminated_at', p.eliminated_at,
    'final_position', p.final_position,
    'my_prize_fc', (select award.fc_amount from public.dfc_z37_tournament_prizes award
      where award.tournament_id=t.id and award.user_id=p.user_id),
    'entry_missed', p.signup_cancelled_at is not null and not p.signup_voluntary_cancelled and t.state <> 'cancelled',
    'entry_declined', p.signup_cancelled_at is not null and not p.signup_voluntary_cancelled and p.signup_cancelled_at < t.starts_at + make_interval(mins => t.entry_minutes) and t.state <> 'cancelled',
    'entry_table_no', seat.table_no,
    'entry_engine_table_id', live.table_id,
    'playing_auto',coalesce(p.status='playing' and p.entry_confirmed_at is not null and live.table_id is not null and exists(select 1 from public.dfc_z11_seat_control a where a.table_id=live.table_id and a.user_id=p.user_id and a.auto_mode),false),
    'entry_other_table', (t.state in ('open','locked') and t.entry_closed_at is null and now()>=t.starts_at and now()<t.starts_at+make_interval(mins=>t.entry_minutes) OR t.state in ('locked','running') and p.entry_confirmed_at is not null)
      and p.status='registered' and p.signup_cancelled_at is null
      and exists (select 1 from public.rf_domino_seats old_seat where old_seat.user_id = p.user_id),
    'prize_pool', dfc_private.tournament_prize_snapshot(t.id),
    'rebuy_prizes', dfc_private.tournament_allocate_prizes(budget.bonus_fc,dfc_private.tournament_payout_effective_z40(t.id,'fc')->'prize_pct'),
    'rebuy_prizes_total_fc', budget.bonus_fc,
    'server_now', now()
  )
  from public.dfc_z39_public_tournament_signups() s
  join public.dfc_z37_tournaments t using (id)
  left join lateral dfc_private.tournament_prize_budget(t.id) budget on true
  left join public.dfc_z37_tournament_players p on p.tournament_id = t.id and p.user_id = auth.uid()
  left join public.dfc_z39_tournament_tables seat on seat.tournament_id = p.tournament_id
    and seat.id = p.seat_table_id and p.signup_cancelled_at is null
    and p.status in ('registered', 'playing', 'rebuy_window')
  left join public.rf_domino_seats live on t.state = 'running'
    and live.table_id = seat.engine_table_id and live.user_id = p.user_id and live.state = 'active'
  order by case when t.state in ('open','locked','running','settlement_pending') then 0 when t.state='draft' then 1 else 2 end,
    case when t.state in ('open','locked','running','settlement_pending','draft') then t.starts_at end,
    case when t.state in ('settled','cancelled') then t.starts_at end desc,t.id
$function$;

CREATE OR REPLACE FUNCTION public.dfc_web_tournament_signup_cancel_status_v1(p_tournament uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT jsonb_build_object('my_registered',true,'state',t.state,'server_now',statement_timestamp(),
 'cancel_deadline',least(t.registration_closes_at,t.starts_at),'signup_cycle',p.signup_cycle)
 FROM public.dfc_z37_tournaments t
 JOIN public.dfc_z37_tournament_players p ON p.tournament_id=t.id AND p.user_id=auth.uid()
 WHERE t.id=p_tournament AND t.state='open' AND t.entry_closed_at IS NULL
 AND t.registration_closes_at IS NOT NULL AND p.signup_cancelled_at IS NULL AND p.status='registered' AND p.entry_confirmed_at IS NULL
 AND NOT EXISTS(SELECT 1 FROM dfc_private.tournament_bot_instances_candidate i WHERE i.tournament_id=t.id AND i.user_id=p.user_id)
 AND statement_timestamp()<least(t.registration_closes_at,t.starts_at);
$function$;

CREATE OR REPLACE FUNCTION public.dfc_z40_register_tournament_multi(p_tournament uuid,p_currency text,p_fc numeric,p_diamonds numeric) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $$ SELECT public.dfc_web_register_tournament_signup_v2(p_tournament,p_currency,p_fc,p_diamonds,null) $$;

CREATE OR REPLACE FUNCTION public.dfc_web_cancel_tournament_signup_v1(p_tournament uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $$ SELECT public.dfc_web_cancel_tournament_signup_v2(p_tournament,1) $$;

REVOKE ALL ON FUNCTION public.dfc_web_register_tournament_signup_v2(uuid,text,numeric,numeric,integer),public.dfc_web_cancel_tournament_signup_v2(uuid,integer) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.dfc_web_register_tournament_signup_v2(uuid,text,numeric,numeric,integer),public.dfc_web_cancel_tournament_signup_v2(uuid,integer) TO authenticated;
COMMIT;
