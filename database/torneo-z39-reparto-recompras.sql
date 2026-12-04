begin;

create or replace function dfc_private.tournament_rebuy_prizes(p_gross numeric, p_percentages jsonb)
returns jsonb
language sql immutable set search_path = ''
as $function$
  with budget as (
    -- The settlement tables use cent-level FC. Give any odd cent to prizes.
    select ceil(coalesce(p_gross,0) * 50) as cents
  ), weights as (
    select position, value::numeric as weight
    from jsonb_array_elements_text(p_percentages) with ordinality p(value, position)
  ), quotas as (
    select w.position, b.cents, b.cents * w.weight / nullif(sum(w.weight) over (),0) as quota
    from weights w cross join budget b
  ), rounded as (
    select position, floor(quota) as whole,
      cents - sum(floor(quota)) over () as cents_left,
      row_number() over (order by quota - floor(quota) desc, position) as remainder_order
    from quotas
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'position', position,
    'amount_fc', (whole + case when remainder_order <= cents_left then 1 else 0 end) / 100
  ) order by position),'[]'::jsonb)
  from rounded
$function$;

revoke all on function dfc_private.tournament_rebuy_prizes(numeric,jsonb) from public, anon, authenticated;

do $migration$
declare
  v_sql text := pg_get_functiondef('public.dfc_z39_tournament_entry_catalog()'::regprocedure);
  v_fields constant text := $anchor$    'server_now', now()$anchor$;
  v_join constant text := $anchor$  join public.dfc_z37_tournaments t using (id)$anchor$;
begin
  if strpos(v_sql, '''rebuy_prizes''') > 0 then return; end if;
  if (length(v_sql) - length(replace(v_sql,v_fields,''))) <> length(v_fields)
     or (length(v_sql) - length(replace(v_sql,v_join,''))) <> length(v_join) then
    raise exception 'Cambió la definición del catálogo de torneos';
  end if;
  v_sql := replace(v_sql, v_fields, $fields$    'rebuy_prizes', dfc_private.tournament_rebuy_prizes(funds.fc_rebuy_gross,t.prize_pct),
    'rebuy_prizes_total_fc', ceil(coalesce(funds.fc_rebuy_gross,0) * 50) / 100,
    'server_now', now()$fields$);
  execute replace(v_sql, v_join, v_join || E'\n  left join public.dfc_z37_tournament_funds funds on funds.tournament_id = t.id');
end;
$migration$;

commit;
