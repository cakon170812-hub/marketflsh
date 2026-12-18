-- DFC Z40.45 · Solo lectura de saldos y pases ya contabilizados de la mesa.
set local lock_timeout='3s';
create function dfc_private.table_gems_045(tid bigint,hid bigint) returns jsonb
language sql stable set search_path='' as $$
 select jsonb_build_object('id',t.tournament_id,'table',tid,'hand',hid,
 'balances',(select jsonb_object_agg(s.user_id,p.diamonds_remaining)
  from public.rf_domino_seats s join public.dfc_z37_tournament_players p
   on p.tournament_id=t.tournament_id and p.seat_table_id=t.id and p.user_id=s.user_id
  where s.table_id=tid and s.state='active' and p.signup_cancelled_at is null),
 'passes',(select jsonb_agg(jsonb_build_object('key',m.id::text,'from',m.user_id,
  'to',e.metadata->>'recipient','paid',-e.diamond_delta) order by m.id)
  from public.rf_domino_moves m join public.dfc_z37_financial_events e
  on e.external_request_id=md5('DFC-Z39-TOURNAMENT-PASS:'||m.id||':payer')::uuid
  and e.tournament_id=t.tournament_id and e.user_id=m.user_id
  and e.event_type='diamond_pass' and e.diamond_delta<0
  where m.hand_id=hid and m.action in ('PASS','AUTO_PASS')
  and m.created_at>=statement_timestamp()-interval '20 seconds'
  and exists(select 1 from public.rf_domino_hands h where h.id=hid and h.table_id=tid)))
 from public.dfc_z39_tournament_tables t where t.engine_table_id=tid
$$;
revoke all on function dfc_private.table_gems_045(bigint,bigint) from public,anon,authenticated;
do $patch$
declare src text; f record;
begin
 for f in select * from (values
 ('public.rf_domino_get_state_v160(bigint)','7f434b2f34bcd478b3f9ab18044f3398'),
 ('public.rf_domino_spectate_state_v01(bigint)','dc533cb56e971a61e0598b08a6652b47'),
 ('public.rf_domino_012z8_spectate_state(bigint)','239a9904fcaf6d85602c579c5baf30f7')) as v(fn,h)
 loop
 src:=pg_get_functiondef(f.fn::regprocedure);
 if md5(src)<>f.h then raise exception 'Cambió %', f.fn; end if;
 if strpos(src,$a$'config',v_cfg,$a$)=0 then raise exception 'Falta config'; end if;
 execute replace(src,$a$'config',v_cfg,$a$,replace($b$'config',v_cfg,'tournament_display',case when (v_cfg->>'id')::bigint=30000 then dfc_private.table_gems_045(p_table_id,coalesce(v_hand.id,(v_lastj->>'id')::bigint)) end,$b$,'v_lastj',case when f.fn like '%012z8%' then 'v_resultj' else 'v_lastj' end));
 end loop;
end $patch$;