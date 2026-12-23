-- CANDIDATO: al cerrar la mano/partida, marcar humano ausente para salida.
-- No cambia la regla de continuidad de torneo ni acorta partidas por puntos.
-- Umbral de 30s tomado de la detección de ausencia existente en Por puntos.
-- Validar frecuencia real del heartbeat y flujo de replay antes de activar.
begin;
create or replace function public.dfc_z29_mark_exit_after_hand()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if NEW.status<>'settled' or OLD.status not in ('playing','shuffling') then return NEW; end if;
 if exists(select 1 from public.dfc_z39_tournament_tables where engine_table_id=NEW.table_id)
 or exists(select 1 from public.dfc_z37_points_matches m where m.engine_table_id=NEW.table_id and m.state='playing')
 or exists(select 1 from public.rf_domino_012n_matches m where m.table_id=NEW.table_id and m.status='active') then return NEW; end if;
 update public.rf_domino_seats s set state='leave_after_hand',is_ready=false
 where s.table_id=NEW.table_id and s.state='active'
 and exists(select 1 from public.rf_domino_hand_players hp where hp.hand_id=NEW.id and hp.user_id=s.user_id)
 and not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id)
 and (
   exists(select 1 from public.dfc_z29_table_presence p where p.user_id=s.user_id and p.table_id=NEW.table_id
      and p.pending_hand_id=NEW.id and not p.inside_table)
   or coalesce(s.last_seen_at,s.joined_at,'-infinity'::timestamptz)<clock_timestamp()-interval '30 seconds'
 );
 return NEW;
end $$;

create or replace function dfc_private.points_mark_auto_departures()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if OLD.state<>'playing' or NEW.state<>'settled' then return NEW; end if;
 update public.rf_domino_seats s set state='leave_after_hand',is_ready=false
 from dfc_private.points_final_players f
 where f.match_id=NEW.id and f.user_id=s.user_id and s.table_id=NEW.engine_table_id and s.state='active'
 and (f.auto_mode or (
   not exists(select 1 from public.rf_domino_bot_instances_v18 b where b.user_id=s.user_id)
   and coalesce(s.last_seen_at,s.joined_at,'-infinity'::timestamptz)<clock_timestamp()-interval '30 seconds'
 ));
 return NEW;
end $$;
-- Inicio llama esta función al abrir la aplicación, incluso sin entrar a la mesa.
-- Mantener la firma por compatibilidad y NO refrescar presencia física de mesa.
-- La renovación real la siguen haciendo heartbeat y entrada a mesa.
create or replace function public.rf_domino_mark_away_v184()
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then return; end if;
 return;
end $$;
commit;
