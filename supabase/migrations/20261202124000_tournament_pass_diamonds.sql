begin;

-- A player can finish a hand after their balance crosses zero.
alter table public.dfc_z37_tournament_players
  drop constraint dfc_z37_tournament_players_diamonds_remaining_check;

create table dfc_private.tournament_hand_pass_terms (
  hand_id bigint primary key references public.rf_domino_hands(id) on delete cascade,
  tournament_id uuid not null references public.dfc_z37_tournaments(id),
  diamonds bigint not null check (diamonds > 0)
);
alter table dfc_private.tournament_hand_pass_terms enable row level security;
revoke all on dfc_private.tournament_hand_pass_terms from public, anon, authenticated;

insert into dfc_private.tournament_hand_pass_terms (hand_id, tournament_id, diamonds)
select b.engine_hand_id, t.id, t.diamond_pass_cost
from dfc_private.tournament_tables b
join public.dfc_z37_tournaments t on t.id = b.tournament_id
where b.engine_hand_id is not null;

create function dfc_private.tournament_snapshot_pass_terms()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into dfc_private.tournament_hand_pass_terms (hand_id, tournament_id, diamonds)
  select new.id, t.id, t.diamond_pass_cost
  from dfc_private.tournament_tables b
  join public.dfc_z37_tournaments t on t.id = b.tournament_id
  where b.engine_table_id = new.table_id;
  return new;
end;
$$;

create trigger dfc_z39_tournament_snapshot_pass_terms
after insert on public.rf_domino_hands
for each row execute function dfc_private.tournament_snapshot_pass_terms();

create function dfc_private.tournament_record_pass()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  terms dfc_private.tournament_hand_pass_terms%rowtype;
  recipient uuid;
  updated integer;
  event_key text;
begin
  select * into terms from dfc_private.tournament_hand_pass_terms where hand_id = new.hand_id;
  if not found then
    if exists (
      select 1 from public.rf_domino_hands h
      join dfc_private.tournament_tables b on b.engine_table_id = h.table_id
      where h.id = new.hand_id
    ) then raise exception 'Falta la cuota de pase de esta mano de torneo'; end if;
    return new;
  end if;

  select h.last_play_user_id into recipient
  from public.rf_domino_hands h where h.id = new.hand_id and h.status = 'playing'
    and h.turn_user_id = new.user_id;
  if not found then raise exception 'El pase no corresponde al turno de esta mano'; end if;
  if recipient is null or recipient = new.user_id then return new; end if;

  if (select count(*) from public.rf_domino_hand_players p
      where p.hand_id = new.hand_id and p.user_id in (new.user_id, recipient)) <> 2
  then raise exception 'El pase no tiene dos participantes de la mano'; end if;

  event_key := 'z39-torneo-pase:' || new.id;
  insert into public.dfc_z37_financial_events
    (tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata)
  values (terms.tournament_id, new.user_id, md5(event_key || ':debit')::uuid, 'diamond_pass',
    -terms.diamonds, jsonb_build_object('hand_id', new.hand_id, 'move_id', new.id, 'counterparty', recipient))
  on conflict (external_request_id) do nothing;
  if not found then return new; end if;

  perform 1 from public.dfc_z37_tournament_players p
  where p.tournament_id = terms.tournament_id and p.user_id in (new.user_id, recipient)
  order by p.user_id for update;

  update public.dfc_z37_tournament_players p
  set diamonds_remaining = p.diamonds_remaining
    + case when p.user_id = new.user_id then -terms.diamonds else terms.diamonds end
  where p.tournament_id = terms.tournament_id and p.user_id in (new.user_id, recipient)
    and p.status = 'playing' and p.refunded_at is null;
  get diagnostics updated = row_count;
  if updated <> 2 then raise exception 'Falta un saldo de diamantes del torneo'; end if;

  insert into public.dfc_z37_financial_events
    (tournament_id, user_id, external_request_id, event_type, diamond_delta, metadata)
  values (terms.tournament_id, recipient, md5(event_key || ':credit')::uuid, 'diamond_pass',
    terms.diamonds, jsonb_build_object('hand_id', new.hand_id, 'move_id', new.id, 'counterparty', new.user_id));
  return new;
end;
$$;

create trigger dfc_z39_tournament_record_pass
after insert on public.rf_domino_moves
for each row when (new.action in ('PASS', 'AUTO_PASS'))
execute function dfc_private.tournament_record_pass();

revoke all on function dfc_private.tournament_snapshot_pass_terms(),
  dfc_private.tournament_record_pass() from public, anon, authenticated;

-- Timed autoplay goes through the engine tick, with the same pass validation.
revoke execute on function public.rf_domino_auto_action_v11(bigint, uuid) from public, anon, authenticated;

commit;
