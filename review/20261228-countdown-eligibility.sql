-- Notificación informativa: no inscribe, no cobra y no modifica asientos.
CREATE OR REPLACE FUNCTION dfc_private.tournament_notice_eligible_r24(p_user uuid, p_tournament uuid, p_state text, p_close timestamptz, p_minutes integer)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
 select p_user is not null and not exists(select 1 from public.rf_domino_bot_claims_v17 b where b.user_id=p_user)
 and (exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=p_tournament and p.user_id=p_user and p.signup_cancelled_at is null and p.eliminated_at is null and (p.status='registered' or (p.status='playing' and p_minutes=0)))
 or (p_minutes>0 and p_state='open' and now()<p_close and not exists(select 1 from public.dfc_z37_tournament_players p where p.tournament_id=p_tournament and p.user_id=p_user and (p.signup_cancelled_at is null or not p.signup_voluntary_cancelled))))
$function$;
