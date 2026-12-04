alter table public.dfc_z37_tournaments
  add column max_negative_diamonds bigint not null default 0 check (max_negative_diamonds >= 0);

alter table public.dfc_z37_tournament_players
  drop constraint dfc_z37_tournament_players_diamonds_remaining_check;

create function dfc_private.guard_tournament_diamond_balance()
returns trigger
language plpgsql set search_path = ''
as $function$
begin
  if new.diamonds_remaining < 0 and not exists (
    select 1 from public.dfc_z37_tournaments
    where id = new.tournament_id and new.diamonds_remaining >= -max_negative_diamonds
  ) then
    raise exception 'El saldo de diamantes supera el límite negativo del torneo';
  end if;
  return new;
end;
$function$;

create trigger dfc_z39_guard_tournament_diamond_balance
before insert or update of diamonds_remaining, tournament_id on public.dfc_z37_tournament_players
for each row execute function dfc_private.guard_tournament_diamond_balance();

create function dfc_private.charge_tournament_diamond_pass()
returns trigger
language plpgsql set search_path = ''
as $function$
declare
  v_event record;
  v_sender_balance bigint;
  v_paid bigint;
  v_payer_key uuid := md5('DFC-Z39-TOURNAMENT-PASS:' || new.id || ':payer')::uuid;
  v_receiver_key uuid := md5('DFC-Z39-TOURNAMENT-PASS:' || new.id || ':receiver')::uuid;
begin
  -- The dealer has already verified it was a legal pass and locked the hand.
  select event.id, event.diamond_pass_cost, event.max_negative_diamonds, h.last_play_user_id as receiver
    into v_event
  from public.rf_domino_hands h
  join public.dfc_z39_tournament_tables t on t.engine_table_id = h.table_id
  join public.dfc_z37_tournaments event on event.id = t.tournament_id and event.state = 'running'
  join public.rf_domino_hand_players hp on hp.hand_id = h.id and hp.user_id = h.last_play_user_id
  where h.id = new.hand_id and h.status = 'playing' and h.last_play_user_id <> new.user_id;
  if not found then return new; end if;

  -- Lock the two participants consistently, including an auto-passing player
  -- who has left their seat but is still part of this hand.
  perform 1 from public.dfc_z37_tournament_players
   where tournament_id = v_event.id and user_id in (new.user_id, v_event.receiver)
   order by user_id for update;
  select diamonds_remaining into strict v_sender_balance
  from public.dfc_z37_tournament_players
  where tournament_id = v_event.id and user_id = new.user_id;

  v_paid := greatest(0, least(v_event.diamond_pass_cost::numeric,
    v_sender_balance::numeric + v_event.max_negative_diamonds))::bigint;

  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata
  ) values (
    v_event.id, new.user_id, v_payer_key, 'diamond_pass', -v_paid,
    jsonb_build_object('hand_id',new.hand_id,'move_id',new.id,'recipient',v_event.receiver,
      'cost',v_event.diamond_pass_cost,'paid',v_paid)
  ) on conflict (external_request_id) do nothing;
  if not found or v_paid = 0 then return new; end if;

  update public.dfc_z37_tournament_players set diamonds_remaining = diamonds_remaining - v_paid
   where tournament_id = v_event.id and user_id = new.user_id;
  update public.dfc_z37_tournament_players set diamonds_remaining = diamonds_remaining + v_paid
   where tournament_id = v_event.id and user_id = v_event.receiver;
  if not found then raise exception 'Falta el destinatario del pase del torneo'; end if;

  insert into public.dfc_z37_financial_events(
    tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata
  ) values (
    v_event.id, v_event.receiver, v_receiver_key, 'diamond_pass', v_paid,
    jsonb_build_object('hand_id',new.hand_id,'move_id',new.id,'sender',new.user_id)
  );
  return new;
end;
$function$;

create trigger dfc_z39_tournament_diamond_pass
after insert on public.rf_domino_moves for each row
when (new.action in ('PASS', 'AUTO_PASS', 'BOT_PASS'))
execute function dfc_private.charge_tournament_diamond_pass();

revoke all on function dfc_private.guard_tournament_diamond_balance() from public, anon, authenticated;
revoke all on function dfc_private.charge_tournament_diamond_pass() from public, anon, authenticated;

-- Retain the existing admin checks and prize reservation logic.
-- Older clients can omit the new setting without overwriting it.
do $migration$
declare
  patch record;
  v_definition text;
begin
  for patch in select * from (values
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$  v_entry_minutes int := (p_input->>'entry_minutes')::int;$$,
      $$  v_entry_minutes int := (p_input->>'entry_minutes')::int;
  v_negative_limit bigint := (p_input->>'max_negative_diamonds')::bigint;$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$     or coalesce(v_entry_minutes,3) < 1$$,
      $$     or coalesce(v_entry_minutes,3) < 1
     or v_negative_limit < 0$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$      entry_minutes=coalesce(v_entry_minutes,t.entry_minutes),$$,
      $$      entry_minutes=coalesce(v_entry_minutes,t.entry_minutes),
      max_negative_diamonds=coalesce(v_negative_limit,t.max_negative_diamonds),$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$card_expiry_days,visible,entry_minutes$$,
      $$card_expiry_days,visible,entry_minutes,max_negative_diamonds$$),
    ('public.dfc_z37_admin_save_tournament(jsonb)',
      $$coalesce(v_visible,false),coalesce(v_entry_minutes,3)$$,
      $$coalesce(v_visible,false),coalesce(v_entry_minutes,3),coalesce(v_negative_limit,0)$$),
    ('public.dfc_z39_tournament_entry_catalog()',
      $$    'entry_minutes', t.entry_minutes,$$,
      $$    'entry_minutes', t.entry_minutes,
    'max_negative_diamonds', t.max_negative_diamonds,$$)
  ) as patches(signature, anchor, replacement)
  loop
    v_definition := pg_get_functiondef(to_regprocedure(patch.signature));
    if v_definition is null or
       (length(v_definition) - length(replace(v_definition, patch.anchor, ''))) <> length(patch.anchor) then
      raise exception 'El punto de integración cambió: %', patch.signature;
    end if;
    execute replace(v_definition, patch.anchor, patch.replacement);
  end loop;
end;
$migration$;
