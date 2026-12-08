-- Z39 review only: read-only history; apply only after validating production schema.
-- Daily value 10.000 follows 20261118080500_dfc_diamond_flashcards_daily.sql.
-- claim_day is the daily reward date, not the timestamp of collection.
begin;
create or replace function public.dfc_z39_opened_diamonds(p_limit integer default 50)
returns table(prize_id uuid,created_on date,amount numeric,origin text,claimed_at timestamptz)
language sql stable security definer set search_path=''
as $$
  select h.prize_id,h.created_on,h.amount,h.origin,h.claimed_at
  from (
    select null::uuid as prize_id,d.claim_day as created_on,10.000::numeric as amount,
           'Recompensa diaria'::text as origin,null::timestamptz as claimed_at
    from public.dfc_diamond_cards_z9 d
    where auth.uid() is not null and d.user_id=auth.uid()
    union all
    select p.id,(p.created_at at time zone 'America/Santo_Domingo')::date,p.amount,p.origin,p.claimed_at
    from public.dfc_z37_points_diamond_cards p
    where auth.uid() is not null and p.user_id=auth.uid() and p.claimed_at is not null
  ) h
  order by h.created_on desc,h.claimed_at desc nulls last,h.prize_id desc nulls last
  limit greatest(1,least(coalesce(p_limit,50),500));
$$;
revoke all on function public.dfc_z39_opened_diamonds(integer) from public,anon,authenticated,service_role;
grant execute on function public.dfc_z39_opened_diamonds(integer) to authenticated;
commit;
-- This function must not be used for credits; all credits remain in the existing RPCs.
