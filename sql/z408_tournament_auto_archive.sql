-- Z40.8: expire only obsolete drafts and terminal tournaments; preserve financial history.
CREATE OR REPLACE FUNCTION dfc_private.archive_due_tournaments()
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE t record; n int:=0; errors int:=0;
BEGIN
 FOR t IN SELECT id,state FROM public.dfc_z37_tournaments
 WHERE archived_at IS NULL AND ((state='draft' AND starts_at<=now()) OR state IN ('cancelled','settled'))
 ORDER BY starts_at,id FOR UPDATE SKIP LOCKED
 LOOP
  BEGIN
   IF t.state='draft' THEN
    IF dfc_private.close_tournament_registration(t.id,true) IS DISTINCT FROM 'cancelled' THEN
     RAISE EXCEPTION 'No se confirmó la cancelación del borrador vencido';
    END IF;
   END IF;
   UPDATE public.dfc_z37_tournaments SET visible=false,archived_at=now(),updated_at=now()
   WHERE id=t.id AND archived_at IS NULL AND state IN ('cancelled','settled');
   IF FOUND THEN n:=n+1; END IF;
  EXCEPTION WHEN OTHERS THEN
   errors:=errors+1;
   RAISE WARNING 'Archivado de torneo % falló [%]: %',t.id,SQLSTATE,SQLERRM;
  END;
 END LOOP;
 RETURN jsonb_build_object('archived',n,'errors',errors);
END $$;
REVOKE ALL ON FUNCTION dfc_private.archive_due_tournaments() FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.dfc_z408_admin_archived_tournaments()
RETURNS SETOF public.dfc_z37_tournaments LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT coalesce(public.dfc_z37_is_admin(),false) THEN
  RAISE EXCEPTION 'Acceso no autorizado' USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT * FROM public.dfc_z37_tournaments
 WHERE archived_at IS NOT NULL AND state IN ('cancelled','settled')
 ORDER BY archived_at DESC LIMIT 200;
END $$;
REVOKE ALL ON FUNCTION public.dfc_z408_admin_archived_tournaments() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dfc_z408_admin_archived_tournaments() TO authenticated;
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
    exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=t.id and p.user_id=auth.uid()),
    (t.visible and t.state='open' and now()<t.registration_closes_at and now()<t.starts_at
     and t.entry_diamonds=0 and (t.entry_fc>0 or (t.guaranteed_fc>0 and t.funded_fc>=t.guaranteed_fc)))
  from public.dfc_z37_tournaments t
  where (t.archived_at is null or exists (
      select 1 from public.dfc_z37_tournament_players p
      where p.tournament_id=t.id and p.user_id=auth.uid()
    )) and ((t.state='draft' and t.visible and t.starts_at>now())
     or t.state in ('open','locked','running','settlement_pending','settled')
     or (t.state='cancelled' and exists (
       select 1 from public.dfc_z37_tournament_players p
        where p.tournament_id=t.id and p.user_id=auth.uid() and p.signup_cancelled_at is not null
     )))
  order by t.starts_at,t.name
  limit 100
$function$
;
SELECT cron.schedule('dfc-z408-tournament-archive','* * * * *','select dfc_private.archive_due_tournaments()');
