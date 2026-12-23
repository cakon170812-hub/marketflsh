-- Read-only cases. No production rows, functions, users, or balances are changed.
with cases(id,label,state,age,tournament,reason,humans,acked,botcount,expected) as (values
 (1,'antes de finalizar','playing',99,false,'DOMINO',2,2,0,false),
 (2,'todos listos demasiado pronto','settled',17,false,'DOMINO',2,2,0,false),
 (3,'todos listos tras el importe','settled',18,false,'DOMINO',2,2,0,true),
 (4,'un usuario desconectado','settled',21,false,'DOMINO',2,1,0,false),
 (5,'respaldo normal','settled',25,false,'DOMINO',2,1,0,true),
 (6,'tranque espera respaldo','settled',25,false,'TRANQUE',2,1,0,false),
 (7,'tranque respaldo','settled',30,false,'TRANQUE',2,1,0,true),
 (8,'torneo tras importe','settled',19,true,'DOMINO',2,2,0,true),
 (9,'torneo sin todos listos','settled',29,true,'DOMINO',2,1,0,false),
 (10,'torneo respaldo','settled',30,true,'DOMINO',2,1,0,true),
 (11,'bots no impiden siguiente mano','settled',18,true,'DOMINO',1,1,3,true),
 (12,'solo bots conservan ventana','settled',18,true,'DOMINO',0,0,4,false),
 (13,'solo bots respaldo','settled',30,true,'DOMINO',0,0,4,true),
 (14,'espectador no reemplaza jugador','settled',18,false,'DOMINO',2,1,0,false)),
 hands as (select id,id table_id,state status,statement_timestamp()-make_interval(secs=>age) settled_at,reason winner_reason from cases),
 tournament_tables as (select id engine_table_id from cases where tournament),
 players as (select c.id hand_id,c.id*10+g user_id from cases c cross join lateral generate_series(1,humans+botcount) g),
 bots as (select c.id*10+g user_id from cases c cross join lateral generate_series(humans+1,humans+botcount) g),
 receipts as (select c.id hand_id,c.id*10+g user_id from cases c cross join lateral generate_series(1,acked) g union all select 14,999),
 checks as (select c.label,c.expected,(
  select coalesce((select
     h.status='settled' and h.settled_at is not null and (
       h.settled_at <= statement_timestamp()-case when exists(select 1 from tournament_tables t where t.engine_table_id=h.table_id)
           or coalesce(h.winner_reason,'') ilike '%TRANQUE%' then interval '30 seconds' else interval '25 seconds' end
       or (h.settled_at <= statement_timestamp()-interval '18 seconds'
       and exists(select 1 from players hp
          where hp.hand_id=h.id and not exists(select 1 from bots b where b.user_id=hp.user_id))
       and not exists(select 1 from players hp
          where hp.hand_id=h.id and not exists(select 1 from bots b where b.user_id=hp.user_id)
          and not exists(select 1 from receipts r where r.hand_id=h.id and r.user_id=hp.user_id)))
     ) from hands h where h.id=c.id),false)
) actual from cases c)
select label,expected,actual,actual=expected as passed from checks order by label;
with cases(id,label,kind,snapshot,configured,expected,fc,diamond,fee) as (values
(1,'por gane activo','regular',true,true,true,0.00,1.000,0.010),(2,'por gane apagado','regular',false,false,false,0.00,1.000,0.010),
(3,'pintintín activo','regular',true,true,true,0.05,1.000,0.010),(4,'pintintín apagado','regular',false,false,false,0.05,1.000,0.010),
(5,'individual apagado','points',false,false,false,0.04,1.000,0.010),(6,'unidos apagado','points',false,false,false,0.04,1.000,0.010),
(7,'torneo activo','tournament',true,true,true,0.00,5.000,0.000),(8,'torneo apagado','tournament',false,false,false,0.00,5.000,0.000),
(9,'cambio durante mano: conserva cobro','regular',true,false,true,0.05,1.000,0.010),(10,'cambio durante mano: conserva apagado','points',false,true,false,0.04,1.000,0.010),
(11,'mano siguiente toma nuevo ajuste','regular',false,false,false,0.05,1.000,0.010),(12,'mano anterior al despliegue conserva regla','regular',null::boolean,false,true,0.05,1.000,0.010)),
 hand_rules as (select id hand_id,snapshot enabled from cases where snapshot is not null),
 evaluated as (select c.*,coalesce((select enabled from hand_rules where hand_id=c.id),true) actual from cases c),
 amounts as (select *,case when actual then -diamond else 0 end debit,case when actual then diamond-fee else 0 end credit,case when actual then fee else 0 end admin,fc fc_after from evaluated)
 select label,actual=expected and debit+credit+admin=0 and fc=fc_after and (actual or (debit=0 and credit=0 and admin=0)) passed from amounts order by id;
