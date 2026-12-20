-- REVIEW ONLY. Adds a transaction-bound marker and guards the two observed
-- public AFTER INSERT side effects. Do not apply to production; no public API.
-- Order in fixtures: control plane, provisional admission, then this file.
begin;
create table dfc_private.table_currency_provisional_context_v1 (
  seat_id uuid primary key,
  engine_table_id bigint not null,
  actor uuid not null,
  transaction_id bigint not null
);
alter table dfc_private.table_currency_provisional_context_v1 enable row level security;
revoke all on dfc_private.table_currency_provisional_context_v1 from public,anon,authenticated;

create function dfc_private.is_new_currency_provisional_seat_v1(
  p_seat uuid,p_table bigint,p_actor uuid
)
returns boolean language sql volatile set search_path='' as $$
  select exists(select 1 from dfc_private.table_currency_provisional_context_v1 c
    where c.seat_id=p_seat and c.engine_table_id=p_table and c.actor=p_actor
      and c.transaction_id=pg_catalog.txid_current())
   and exists(select 1 from dfc_private.table_currency_release_v1 f
    where f.singleton and f.ready and f.provisional_admission_ready)
   and not exists(select 1 from public.dfc_z39_tournament_tables t
    where t.engine_table_id=p_table);
$$;
revoke all on function dfc_private.is_new_currency_provisional_seat_v1(uuid,bigint,uuid)
 from public,anon,authenticated;

-- Abort before touching either function if the live topology or code has drifted.
do $guard$
begin
  if not exists(select 1 from pg_catalog.pg_trigger
    where tgrelid='public.rf_domino_seats'::regclass and tgname='rf_domino_012z_record_join_trigger'
       and tgfoid='public.rf_domino_012z_record_join()'::regprocedure and tgtype=5 and tgenabled='O')
    or pg_catalog.pg_get_functiondef('public.rf_domino_012z_record_join()'::regprocedure)
      is distinct from $expected$CREATE OR REPLACE FUNCTION public.rf_domino_012z_record_join()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 INSERT INTO public.rf_domino_012z_auto_consent(table_id,user_id,consent_at)
 VALUES(NEW.table_id,NEW.user_id,clock_timestamp())
 ON CONFLICT(table_id,user_id) DO UPDATE SET consent_at=excluded.consent_at;
 RETURN NEW;
END $function$
$expected$ then
    raise exception 'La función de asiento cambió: rf_domino_012z_record_join';
  end if;
  if not exists(select 1 from pg_catalog.pg_trigger
    where tgrelid='public.rf_domino_seats'::regclass and tgname='rf_domino_bot_join_v18'
       and tgfoid='public.rf_domino_bot_on_join_v18()'::regprocedure and tgtype=5 and tgenabled='O')
    or pg_catalog.pg_get_functiondef('public.rf_domino_bot_on_join_v18()'::regprocedure)
      is distinct from $expected$CREATE OR REPLACE FUNCTION public.rf_domino_bot_on_join_v18()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 WHERE user_id=NEW.user_id)
  AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m WHERE m.engine_table_id=NEW.table_id AND m.state='waiting' AND m.config_id<>'b3abde40-ea42-4a52-ab24-0ce93c090200'::uuid)
  AND EXISTS(SELECT 1 FROM public.rf_domino_bot_tables_v18 WHERE table_id=NEW.table_id AND enabled) THEN
  PERFORM public.rf_domino_bot_manage_v18(NEW.table_id);
 END IF;
 RETURN NEW;
END $function$
$expected$ then
    raise exception 'La función de asiento cambió: rf_domino_bot_on_join_v18';
  end if;
end
$guard$;

CREATE OR REPLACE FUNCTION public.rf_domino_012z_record_join()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF NEW.is_ready IS FALSE AND dfc_private.is_new_currency_provisional_seat_v1(NEW.id,NEW.table_id,NEW.user_id)
 THEN RETURN NEW; END IF;
 INSERT INTO public.rf_domino_012z_auto_consent(table_id,user_id,consent_at)
 VALUES(NEW.table_id,NEW.user_id,clock_timestamp())
 ON CONFLICT(table_id,user_id) DO UPDATE SET consent_at=excluded.consent_at;
 RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION public.rf_domino_bot_on_join_v18()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
 IF NEW.is_ready IS FALSE AND dfc_private.is_new_currency_provisional_seat_v1(NEW.id,NEW.table_id,NEW.user_id)
 THEN RETURN NEW; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.rf_domino_bot_instances_v18 WHERE user_id=NEW.user_id)
  AND NOT EXISTS(SELECT 1 FROM public.dfc_z37_points_matches m WHERE m.engine_table_id=NEW.table_id AND m.state='waiting' AND m.config_id<>'b3abde40-ea42-4a52-ab24-0ce93c090200'::uuid)
  AND EXISTS(SELECT 1 FROM public.rf_domino_bot_tables_v18 WHERE table_id=NEW.table_id AND enabled) THEN
  PERFORM public.rf_domino_bot_manage_v18(NEW.table_id);
 END IF;
 RETURN NEW;
END $function$;
commit;
