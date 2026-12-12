-- Z40.9: bonificación de pase de salida, independiente del pase redondo.
CREATE TABLE IF NOT EXISTS dfc_private.points_opening_pass_awards(
 match_id uuid NOT NULL REFERENCES public.dfc_z37_points_matches(id) ON DELETE CASCADE,
 hand_id bigint NOT NULL REFERENCES public.rf_domino_hands(id) ON DELETE CASCADE,
 seat integer NOT NULL CHECK(seat BETWEEN 1 AND 4),
 points integer NOT NULL DEFAULT 30 CHECK(points=30),
 awarded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(match_id,hand_id)
);
ALTER TABLE dfc_private.points_opening_pass_awards ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON dfc_private.points_opening_pass_awards FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION dfc_private.credit_points_opening_pass()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE game public.dfc_z37_points_matches%rowtype;
 player public.dfc_z37_points_participants%rowtype;
 score int;
BEGIN
 IF new.last_play_user_id IS NULL OR new.status<>'playing'
    OR jsonb_array_length(new.board)<>1 OR old.consecutive_passes<>0 OR new.consecutive_passes<>1
    OR new.turn_user_id IS NULL OR new.turn_user_id=new.last_play_user_id THEN RETURN new; END IF;
 SELECT * INTO game FROM public.dfc_z37_points_matches
 WHERE engine_table_id=new.table_id AND state='playing' AND players BETWEEN 2 AND 4 FOR UPDATE;
 IF NOT FOUND THEN RETURN new; END IF;
 SELECT * INTO player FROM public.dfc_z37_points_participants
 WHERE match_id=game.id AND user_id=new.last_play_user_id AND charged;
 IF NOT FOUND THEN RETURN new; END IF;
 -- La meta se conserva: una bonificación por sí sola no termina la partida,
 -- igual que las bonificaciones existentes de capicúa y pase redondo.
 score:=CASE WHEN game.players=3 THEN player.points_individual WHEN player.team=1 THEN game.team_a_points ELSE game.team_b_points END;
 IF score+30>=game.target_points THEN RETURN new; END IF;
 INSERT INTO dfc_private.points_opening_pass_awards(match_id,hand_id,seat,points)
 VALUES(game.id,new.id,player.seat_number,30) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN new; END IF;
 UPDATE public.dfc_z37_points_participants SET points_individual=points_individual+30
 WHERE match_id=game.id AND user_id=player.user_id;
 UPDATE public.dfc_z37_points_matches SET
 team_a_points=team_a_points+CASE WHEN player.team=1 THEN 30 ELSE 0 END,
 team_b_points=team_b_points+CASE WHEN player.team=2 THEN 30 ELSE 0 END
 WHERE id=game.id;
 RETURN new;
END $$;
REVOKE ALL ON FUNCTION dfc_private.credit_points_opening_pass() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER dfc_points_opening_pass AFTER UPDATE OF consecutive_passes ON public.rf_domino_hands
FOR EACH ROW WHEN (new.status='playing' AND old.consecutive_passes=0 AND new.consecutive_passes=1 AND jsonb_array_length(new.board)=1)
EXECUTE FUNCTION dfc_private.credit_points_opening_pass();
CREATE OR REPLACE FUNCTION public.dfc_points_scoreboard_victory(p_table_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  scoreboard jsonb;
  bonus jsonb;
  passes jsonb;
begin
  perform dfc_private.points_register_victory_client(p_table_id,true);
  scoreboard:=dfc_private.points_scoreboard_with_final(p_table_id);
  if scoreboard is not null then
    scoreboard:=scoreboard||coalesce(dfc_private.points_spectator_state(p_table_id),'{}'::jsonb);
  end if;
  if scoreboard is null or auth.uid() is null then return scoreboard; end if;
  if not exists (
    select 1 from jsonb_array_elements(scoreboard->'players') player
    where player->'mine'='true'::jsonb
  ) then
    -- Only the already-authorized public scoreboard's current match.
    -- Reveal only settled hands within the existing result window; never wallets or active hand tiles.
    select jsonb_build_object(
      'id',h.id::text,'settled_at',h.settled_at,'closed',false,
      'points',e.points,'kind',e.event_type,'seat',winner.seat_number,
      'bonus_points',e.bonus_points,'bonus_reason',e.bonus_reason,
      'remaining',coalesce((
        select jsonb_agg(jsonb_build_object('seat',p.seat_number,
          'points',public.rf_domino_tiles_pips_v11(hp.tiles)) order by p.seat_number)
        from public.rf_domino_hand_players hp
        join public.dfc_z37_points_participants p on p.match_id=e.match_id and p.user_id=hp.user_id
        where hp.hand_id=h.id
      ),'[]'::jsonb)
    ) into bonus
    from public.dfc_z37_points_events e
    join public.rf_domino_hands h on h.id=e.engine_hand_id and h.table_id=p_table_id and h.status='settled'
    join public.dfc_z37_points_participants winner on winner.match_id=e.match_id and winner.user_id=e.user_id
    where e.match_id=(scoreboard->>'match_id')::uuid
      and h.settled_at between statement_timestamp()-interval '20 seconds' and statement_timestamp()
      and e.event_type in ('domino','capicua','trancazo')
    order by h.id desc limit 1;
    return scoreboard||jsonb_build_object('visual_hand',bonus);
  end if;

  select jsonb_build_object('bonus_points', coalesce(e.bonus_points,
      case e.event_type when 'capicua' then 30 when 'trancazo' then 0 end),
    'bonus_reason', coalesce(e.bonus_reason,
      case when e.event_type='trancazo' then 'blocked_hand' end))
  into bonus
  from public.dfc_z37_points_events e
  where e.match_id=(scoreboard->>'match_id')::uuid
    and e.engine_hand_id=(scoreboard#>>'{last_hand,id}')::bigint;
  if bonus is not null then
    scoreboard:=jsonb_set(scoreboard,'{last_hand}',scoreboard->'last_hand'||bonus);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
      'id',a.award_id, 'seat',a.seat,'points',a.points,
      'kind',a.kind,'awarded_at',a.awarded_at)
      order by a.awarded_at,a.award_id),'[]'::jsonb)
  into passes
  from (
    select hand_id::text||':'||board_length as award_id,seat,points,'round'::text kind,awarded_at
      from dfc_private.points_round_pass_awards
      where match_id=(scoreboard->>'match_id')::uuid and awarded_at>statement_timestamp()-interval '8 seconds'
    union all
    select hand_id::text||':opening',seat,points,'opening'::text,awarded_at
      from dfc_private.points_opening_pass_awards
      where match_id=(scoreboard->>'match_id')::uuid and awarded_at>statement_timestamp()-interval '8 seconds'
  ) a;
  return scoreboard||jsonb_build_object('round_pass_awards',passes);
end;
$function$
;
