-- CANDIDATO AISLADO. No activa ni modifica los torneos existentes.
-- Las llamadas de liquidación, eventos, VIP y premios siguen pendientes.
begin;
create or replace function dfc_private.tournament_cup_rank_v2(p_players jsonb)
returns table(user_id uuid, provisional_place bigint, needs_tiebreak boolean)
language plpgsql immutable set search_path='' as $$
declare n bigint; unique_users bigint; invalid bigint;
begin
 if jsonb_typeof(p_players) is distinct from 'array' then
   raise exception 'Clasificación incompleta';
 end if;
 select count(*),count(distinct p.id),
   count(*) filter(where p.id is null or p.cup_net is null or p.diamonds is null)
 into n,unique_users,invalid
 from jsonb_to_recordset(p_players) p(id uuid,cup_net bigint,diamonds bigint);
 if n<1 or n<>unique_users or invalid<>0 then
   raise exception 'Clasificación incompleta o duplicada';
 end if;
 return query
 select p.id,rank() over(order by p.cup_net desc,p.diamonds desc),
   count(*) over(partition by p.cup_net,p.diamonds)>1
 from jsonb_to_recordset(p_players) p(id uuid,cup_net bigint,diamonds bigint)
 order by p.cup_net desc,p.diamonds desc,p.id;
end $$;
revoke all on function dfc_private.tournament_cup_rank_v2(jsonb) from public,anon,authenticated;

-- El puntaje neto conserva negativos. Las monedas no se mezclan ni ponderan.
-- Los IDs solo ordenan presentación dentro de un empate, nunca deciden premio.
create or replace function dfc_private.tournament_cup_net_v2(p_initial bigint,p_current bigint)
returns numeric language sql immutable strict set search_path='' as $$
 select p_current::numeric-p_initial::numeric
$$;
revoke all on function dfc_private.tournament_cup_net_v2(bigint,bigint) from public,anon,authenticated;
commit;
