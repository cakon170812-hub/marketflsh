-- Synthetic schema fixture generated from production catalog metadata only.
-- No production rows, keys or secrets. Foreign keys to unrelated legacy tables and
-- server functions below are deliberately simulated. Not a production database clone.
CREATE SCHEMA auth;
CREATE SCHEMA dfc_private;
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE TABLE auth.users(id uuid PRIMARY KEY,email text UNIQUE,raw_app_meta_data jsonb DEFAULT '{}'::jsonb,banned_until timestamptz);
CREATE TABLE dfc_private.cup_score_events (
 "user_id" uuid NOT NULL,
 "source_kind" text NOT NULL,
 "source_id" text NOT NULL,
 "game_mode" text NOT NULL,
 "points" integer NOT NULL,
 "earned_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
 CONSTRAINT "cup_score_events_game_mode_check" CHECK ((game_mode = ANY (ARRAY['normal'::text, 'paid_pass'::text, 'points'::text, 'tournament'::text]))),
 CONSTRAINT "cup_score_events_pkey" PRIMARY KEY (user_id, source_kind, source_id),
 CONSTRAINT "cup_score_events_points_check" CHECK ((points > 0)),
 CONSTRAINT "cup_score_events_source_kind_check" CHECK ((source_kind = ANY (ARRAY['hand'::text, 'match'::text])))
);
CREATE TABLE dfc_private.cup_score_totals (
 "user_id" uuid NOT NULL,
 "total_points" bigint DEFAULT 0 NOT NULL,
 "updated_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
 CONSTRAINT "cup_score_totals_pkey" PRIMARY KEY (user_id),
 CONSTRAINT "cup_score_totals_total_points_check" CHECK ((total_points >= 0))
);
CREATE TABLE dfc_private.tournament_copa_pass_review (
 "move_id" bigint NOT NULL,
 "tournament_id" uuid NOT NULL,
 "hand_id" bigint NOT NULL,
 "payer" uuid NOT NULL,
 "recipient" uuid NOT NULL,
 "points" integer NOT NULL,
 CONSTRAINT "tournament_copa_pass_review_check" CHECK ((recipient <> payer)),
 CONSTRAINT "tournament_copa_pass_review_pkey" PRIMARY KEY (move_id),
 CONSTRAINT "tournament_copa_pass_review_points_check" CHECK ((points > 0))
);
CREATE TABLE dfc_private.tournament_copa_rule_review (
 "tournament_id" uuid NOT NULL,
 "points_per_pass" integer NOT NULL,
 "cup_goal" bigint NOT NULL,
 "diamond_goal" bigint NOT NULL,
 CONSTRAINT "tournament_copa_rule_review_cup_goal_check" CHECK ((cup_goal > 0)),
 CONSTRAINT "tournament_copa_rule_review_diamond_goal_check" CHECK ((diamond_goal > 0)),
 CONSTRAINT "tournament_copa_rule_review_pkey" PRIMARY KEY (tournament_id),
 CONSTRAINT "tournament_copa_rule_review_points_per_pass_check" CHECK ((points_per_pass > 0))
);
CREATE TABLE dfc_private.tournament_finals (
 "tournament_id" uuid NOT NULL,
 "hand_id" bigint,
 "place_in_play" integer,
 "last_winner" uuid,
 CONSTRAINT "tournament_finals_pkey" PRIMARY KEY (tournament_id)
);
CREATE TABLE dfc_private.tournament_free_hand_review (
 "tournament_id" uuid NOT NULL,
 "place" integer NOT NULL,
 "hand_id" bigint NOT NULL,
 "entrants" uuid[] NOT NULL,
 "attempt" integer DEFAULT 1 NOT NULL,
 "band_size" integer DEFAULT 0 NOT NULL,
 "table_slot" integer DEFAULT 0 NOT NULL,
 CONSTRAINT "tournament_free_hand_review_attempt_check" CHECK ((attempt > 0)),
 CONSTRAINT "tournament_free_hand_review_entrants_check" CHECK (((cardinality(entrants) >= 2) AND (cardinality(entrants) <= 4))),
 CONSTRAINT "tournament_free_hand_review_hand_id_key" UNIQUE (hand_id),
 CONSTRAINT "tournament_free_hand_review_pkey" PRIMARY KEY (tournament_id, place, attempt, band_size, table_slot),
 CONSTRAINT "tournament_free_hand_review_place_check" CHECK ((place >= 2))
);
CREATE TABLE dfc_private.tournament_free_pass_review (
 "move_id" bigint NOT NULL,
 "hand_id" bigint NOT NULL,
 "recipient" uuid NOT NULL,
 "cup" integer NOT NULL,
 "diamonds" bigint NOT NULL,
 CONSTRAINT "tournament_free_pass_review_cup_check" CHECK ((cup > 0)),
 CONSTRAINT "tournament_free_pass_review_diamonds_check" CHECK ((diamonds >= 0)),
 CONSTRAINT "tournament_free_pass_review_pkey" PRIMARY KEY (move_id)
);
CREATE TABLE public.dfc_bot_diamond_vault_z9 (
 "id" smallint DEFAULT 1 NOT NULL,
 "balance" numeric(18,3) DEFAULT 0 NOT NULL,
 "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
 CONSTRAINT "dfc_bot_diamond_vault_z9_id_check" CHECK ((id = 1)),
 CONSTRAINT "dfc_bot_diamond_vault_z9_pkey" PRIMARY KEY (id)
);
CREATE TABLE public.dfc_bot_plan (
 "tournament_id" uuid NOT NULL,
 "max_bots" integer NOT NULL,
 "general" integer NOT NULL,
 "overrides" jsonb DEFAULT '{}'::jsonb NOT NULL,
 "currency" text,
 CONSTRAINT "dfc_bot_plan_currency_check" CHECK ((currency = ANY (ARRAY['fc'::text, 'diamonds'::text, 'both'::text, 'free'::text]))),
 CONSTRAINT "dfc_bot_plan_general_check" CHECK ((general >= 0)),
 CONSTRAINT "dfc_bot_plan_max_bots_check" CHECK ((max_bots >= 0)),
 CONSTRAINT "dfc_bot_plan_pkey" PRIMARY KEY (tournament_id)
);
CREATE TABLE public.dfc_z37_financial_events (
 "id" uuid DEFAULT gen_random_uuid() NOT NULL,
 "tournament_id" uuid,
 "user_id" uuid,
 "external_request_id" uuid NOT NULL,
 "event_type" text NOT NULL,
 "fc_delta" numeric(20,2) DEFAULT 0 NOT NULL,
 "diamond_delta" bigint DEFAULT 0 NOT NULL,
 "metadata" jsonb DEFAULT '{}'::jsonb NOT NULL,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 CONSTRAINT "dfc_z37_financial_events_event_type_check" CHECK ((event_type = ANY (ARRAY['signup'::text, 'rebuy'::text, 'admin_fund'::text, 'admin_share'::text, 'prize_card'::text, 'diamond_transfer'::text, 'diamond_pass'::text, 'diamond_elimination'::text, 'refund'::text, 'reconciliation'::text]))),
 CONSTRAINT "dfc_z37_financial_events_external_request_id_key" UNIQUE (external_request_id),
 CONSTRAINT "dfc_z37_financial_events_pkey" PRIMARY KEY (id)
);
CREATE TABLE public.dfc_z37_points_configs (
 "id" uuid DEFAULT gen_random_uuid() NOT NULL,
 "name" text NOT NULL,
 "players" smallint NOT NULL,
 "target_points" integer NOT NULL,
 "entry_fc" numeric(20,2) NOT NULL,
 "entry_diamonds" bigint NOT NULL,
 "max_negative_diamonds" bigint DEFAULT 0 NOT NULL,
 "admin_pct" numeric(5,2) NOT NULL,
 "enabled" boolean DEFAULT false NOT NULL,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
 "diamond_admin_pct" numeric DEFAULT 10 NOT NULL,
 "bots_allowed" boolean DEFAULT false NOT NULL,
 "pass_fee_fc" numeric(18,3) DEFAULT 0 NOT NULL,
 "archived_at" timestamp with time zone,
 "min_pass_balance_fc" numeric(18,3) DEFAULT 0 NOT NULL,
 "allow_short_start" boolean DEFAULT false NOT NULL,
 "scoring_mode" text DEFAULT 'unido'::text NOT NULL,
 CONSTRAINT "dfc_points_archived_disabled" CHECK (((archived_at IS NULL) OR (NOT enabled))),
 CONSTRAINT "dfc_points_min_pass_balance_valid" CHECK (((min_pass_balance_fc >= (0)::numeric) AND (min_pass_balance_fc <= (10000)::numeric))),
 CONSTRAINT "dfc_z37_points_configs_admin_pct_check" CHECK (((admin_pct >= (0)::numeric) AND (admin_pct <= (50)::numeric))),
 CONSTRAINT "dfc_z37_points_configs_diamond_admin_pct_check" CHECK (((diamond_admin_pct >= (0)::numeric) AND (diamond_admin_pct <= (50)::numeric))),
 CONSTRAINT "dfc_z37_points_configs_entry_diamonds_check" CHECK ((entry_diamonds >= 0)),
 CONSTRAINT "dfc_z37_points_configs_entry_fc_check" CHECK ((entry_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_points_configs_max_negative_diamonds_check" CHECK ((max_negative_diamonds >= 0)),
 CONSTRAINT "dfc_z37_points_configs_name_check" CHECK (((length(TRIM(BOTH FROM name)) >= 1) AND (length(TRIM(BOTH FROM name)) <= 160))),
 CONSTRAINT "dfc_z37_points_configs_pass_fee_fc_check" CHECK ((pass_fee_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_points_configs_pkey" PRIMARY KEY (id),
 CONSTRAINT "dfc_z37_points_configs_players_check" CHECK (((players >= 2) AND (players <= 4))),
 CONSTRAINT "dfc_z37_points_configs_scoring_mode_check" CHECK ((scoring_mode = ANY (ARRAY['individual'::text, 'unido'::text]))),
 CONSTRAINT "dfc_z37_points_configs_target_points_check" CHECK ((target_points > 0))
);
CREATE TABLE public.dfc_z37_points_matches (
 "id" uuid DEFAULT gen_random_uuid() NOT NULL,
 "config_id" uuid NOT NULL,
 "players" smallint NOT NULL,
 "target_points" integer NOT NULL,
 "entry_fc" numeric(20,2) NOT NULL,
 "entry_diamonds" bigint NOT NULL,
 "admin_pct" numeric(5,2) NOT NULL,
 "state" text DEFAULT 'waiting'::text NOT NULL,
 "team_a_points" integer DEFAULT 0 NOT NULL,
 "team_b_points" integer DEFAULT 0 NOT NULL,
 "winner_team" smallint,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 "settled_at" timestamp with time zone,
 "engine_table_id" bigint,
 "diamond_admin_pct" numeric DEFAULT 10 NOT NULL,
 "starts_at" timestamp with time zone,
 "replay_from" uuid,
 "replay_v2" boolean DEFAULT false NOT NULL,
 "pass_fee_fc" numeric(18,3),
 "flexible_capacity" smallint,
 "scoring_mode" text DEFAULT 'unido'::text NOT NULL,
 CONSTRAINT "dfc_z37_points_matches_admin_pct_check" CHECK (((admin_pct >= (0)::numeric) AND (admin_pct <= (50)::numeric))),
 CONSTRAINT "dfc_z37_points_matches_check" CHECK ((((flexible_capacity >= 2) AND (flexible_capacity <= 4)) AND (flexible_capacity >= players))),
 CONSTRAINT "dfc_z37_points_matches_diamond_admin_pct_check" CHECK (((diamond_admin_pct >= (0)::numeric) AND (diamond_admin_pct <= (50)::numeric))),
 CONSTRAINT "dfc_z37_points_matches_engine_table_id_key" UNIQUE (engine_table_id),
 CONSTRAINT "dfc_z37_points_matches_entry_diamonds_check" CHECK ((entry_diamonds >= 0)),
 CONSTRAINT "dfc_z37_points_matches_entry_fc_check" CHECK ((entry_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_points_matches_pass_fee_fc_check" CHECK ((pass_fee_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_points_matches_pkey" PRIMARY KEY (id),
 CONSTRAINT "dfc_z37_points_matches_players_check" CHECK (((players >= 2) AND (players <= 4))),
 CONSTRAINT "dfc_z37_points_matches_replay_from_key" UNIQUE (replay_from),
 CONSTRAINT "dfc_z37_points_matches_scoring_mode_check" CHECK ((scoring_mode = ANY (ARRAY['individual'::text, 'unido'::text]))),
 CONSTRAINT "dfc_z37_points_matches_state_check" CHECK ((state = ANY (ARRAY['waiting'::text, 'playing'::text, 'settlement_pending'::text, 'settled'::text, 'cancelled'::text]))),
 CONSTRAINT "dfc_z37_points_matches_target_points_check" CHECK ((target_points > 0)),
 CONSTRAINT "dfc_z37_points_matches_team_a_points_check" CHECK ((team_a_points >= 0)),
 CONSTRAINT "dfc_z37_points_matches_team_b_points_check" CHECK ((team_b_points >= 0)),
 CONSTRAINT "dfc_z37_points_matches_winner_team_check" CHECK (((winner_team = ANY (ARRAY[1, 2, 3])) OR ((winner_team = 4) AND (scoring_mode = 'individual'::text))))
);
CREATE TABLE public.dfc_z37_tournament_funds (
 "tournament_id" uuid NOT NULL,
 "fc_signup_gross" numeric(20,2) DEFAULT 0 NOT NULL,
 "fc_rebuy_gross" numeric(20,2) DEFAULT 0 NOT NULL,
 "fc_admin_share" numeric(20,2) DEFAULT 0 NOT NULL,
 "fc_prize_share" numeric(20,2) DEFAULT 0 NOT NULL,
 "diamond_elimination_reserve" bigint DEFAULT 0 NOT NULL,
 "diamond_issued_total" bigint DEFAULT 0 NOT NULL,
 "diamond_transferred_personal" bigint DEFAULT 0 NOT NULL,
 "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
 "diamond_signup_gross" numeric(18,3) DEFAULT 0 NOT NULL,
 "diamond_admin_share" numeric(18,3) DEFAULT 0 NOT NULL,
 "diamond_prize_share" numeric(18,3) DEFAULT 0 NOT NULL,
 CONSTRAINT "dfc_z37_tournament_funds_diamond_admin_share_check" CHECK ((diamond_admin_share >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournament_funds_diamond_issued_total_check" CHECK ((diamond_issued_total >= 0)),
 CONSTRAINT "dfc_z37_tournament_funds_diamond_prize_share_check" CHECK ((diamond_prize_share >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournament_funds_diamond_signup_gross_check" CHECK ((diamond_signup_gross >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournament_funds_diamond_transferred_personal_check" CHECK ((diamond_transferred_personal >= 0)),
 CONSTRAINT "dfc_z37_tournament_funds_fc_admin_share_check" CHECK ((fc_admin_share >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournament_funds_fc_prize_share_check" CHECK ((fc_prize_share >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournament_funds_fc_rebuy_gross_check" CHECK ((fc_rebuy_gross >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournament_funds_fc_signup_gross_check" CHECK ((fc_signup_gross >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournament_funds_pkey" PRIMARY KEY (tournament_id)
);
CREATE TABLE public.dfc_z37_tournament_players (
 "tournament_id" uuid NOT NULL,
 "user_id" uuid NOT NULL,
 "registered_at" timestamp with time zone DEFAULT now() NOT NULL,
 "status" text DEFAULT 'registered'::text NOT NULL,
 "seat_table_id" uuid,
 "diamonds_remaining" bigint DEFAULT 0 NOT NULL,
 "rebuys_used" smallint DEFAULT 0 NOT NULL,
 "rebuy_deadline" timestamp with time zone,
 "eliminated_at" timestamp with time zone,
 "elimination_order" bigint,
 "final_position" integer,
 "signup_currency" text,
 "signup_amount" numeric(18,3),
 "signup_cancelled_at" timestamp with time zone,
 "entry_confirmed_at" timestamp with time zone,
 "signup_both_diamonds" numeric(18,3) DEFAULT 0 NOT NULL,
 CONSTRAINT "dfc_z37_tournament_players_final_position_check" CHECK ((final_position > 0)),
 CONSTRAINT "dfc_z37_tournament_players_pkey" PRIMARY KEY (tournament_id, user_id),
 CONSTRAINT "dfc_z37_tournament_players_rebuys_used_check" CHECK (((rebuys_used >= 0) AND (rebuys_used <= 2))),
 CONSTRAINT "dfc_z37_tournament_players_status_check" CHECK ((status = ANY (ARRAY['registered'::text, 'playing'::text, 'rebuy_window'::text, 'eliminated'::text, 'champion'::text]))),
 CONSTRAINT "dfc_z37_tournament_players_tournament_id_elimination_order_key" UNIQUE (tournament_id, elimination_order),
 CONSTRAINT "dfc_z37_tournament_players_tournament_id_final_position_key" UNIQUE (tournament_id, final_position),
 CONSTRAINT "dfc_z40_signup_receipt_valid" CHECK ((((signup_currency IS NULL) AND (signup_amount IS NULL) AND (signup_both_diamonds = (0)::numeric)) OR ((signup_currency IS NOT NULL) AND (signup_amount IS NOT NULL) AND (((signup_currency = 'free'::text) AND (signup_amount = (0)::numeric) AND (signup_both_diamonds = (0)::numeric)) OR ((signup_currency = ANY (ARRAY['fc'::text, 'diamonds'::text])) AND (signup_amount > (0)::numeric) AND (signup_both_diamonds = (0)::numeric)) OR ((signup_currency = 'both'::text) AND (signup_amount > (0)::numeric) AND (signup_both_diamonds > (0)::numeric))))))
);
CREATE TABLE public.dfc_z37_tournaments (
 "id" uuid DEFAULT gen_random_uuid() NOT NULL,
 "name" text NOT NULL,
 "description" text DEFAULT ''::text NOT NULL,
 "artwork_key" text NOT NULL,
 "starts_at" timestamp with time zone NOT NULL,
 "registration_closes_at" timestamp with time zone NOT NULL,
 "min_players" integer DEFAULT 2 NOT NULL,
 "entry_fc" numeric(20,2) DEFAULT 0 NOT NULL,
 "guaranteed_fc" numeric(20,2) DEFAULT 0 NOT NULL,
 "funded_fc" numeric(20,2) DEFAULT 0 NOT NULL,
 "diamond_initial" bigint NOT NULL,
 "diamond_pass_cost" bigint NOT NULL,
 "diamond_minimum" bigint NOT NULL,
 "rebuy_fc" numeric(20,2) DEFAULT 0 NOT NULL,
 "rebuy_diamonds" bigint DEFAULT 0 NOT NULL,
 "rebuy_max" smallint DEFAULT 2 NOT NULL,
 "paid_places" smallint NOT NULL,
 "signup_admin_pct" numeric(5,2) DEFAULT 0 NOT NULL,
 "prize_pct" jsonb DEFAULT '[]'::jsonb NOT NULL,
 "card_expiry_days" integer DEFAULT 30 NOT NULL,
 "state" text DEFAULT 'draft'::text NOT NULL,
 "frozen_at" timestamp with time zone,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
 "visible" boolean DEFAULT false NOT NULL,
 "entry_diamonds" numeric(18,3) DEFAULT 0 NOT NULL,
 "prize_sponsor_id" uuid,
 "entry_minutes" integer DEFAULT 3 NOT NULL,
 "entry_closed_at" timestamp with time zone,
 "max_negative_diamonds" bigint DEFAULT 0 NOT NULL,
 "rebuy_prize_pct" numeric(5,2) DEFAULT 50 NOT NULL,
 "hand_fee_start" bigint DEFAULT 0 NOT NULL,
 "hand_fee_cap" bigint DEFAULT 0 NOT NULL,
 "hand_fee_step" bigint DEFAULT 1 NOT NULL,
 "hand_fee_every" integer DEFAULT 5 NOT NULL,
 "archived_at" timestamp with time zone,
 "signup_mode" text DEFAULT 'free'::text NOT NULL,
 CONSTRAINT "dfc_z37_tournaments_artwork_key_check" CHECK ((artwork_key = ANY (ARRAY['gold_blue'::text, 'purple_neon'::text, 'red_championship'::text, 'emerald_green'::text]))),
 CONSTRAINT "dfc_z37_tournaments_card_expiry_days_check" CHECK ((card_expiry_days > 0)),
 CONSTRAINT "dfc_z37_tournaments_check" CHECK ((registration_closes_at <= starts_at)),
 CONSTRAINT "dfc_z37_tournaments_check1" CHECK (((entry_fc > (0)::numeric) OR (guaranteed_fc >= (0)::numeric))),
 CONSTRAINT "dfc_z37_tournaments_diamond_initial_check" CHECK ((diamond_initial > 0)),
 CONSTRAINT "dfc_z37_tournaments_diamond_minimum_check" CHECK ((diamond_minimum >= 0)),
 CONSTRAINT "dfc_z37_tournaments_diamond_pass_cost_check" CHECK ((diamond_pass_cost > 0)),
 CONSTRAINT "dfc_z37_tournaments_entry_fc_check" CHECK ((entry_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournaments_entry_minutes_check" CHECK ((entry_minutes > 0)),
 CONSTRAINT "dfc_z37_tournaments_funded_fc_check" CHECK ((funded_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournaments_guaranteed_fc_check" CHECK ((guaranteed_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournaments_max_negative_diamonds_check" CHECK ((max_negative_diamonds >= 0)),
 CONSTRAINT "dfc_z37_tournaments_min_players_check" CHECK ((min_players >= 2)),
 CONSTRAINT "dfc_z37_tournaments_name_check" CHECK (((length(TRIM(BOTH FROM name)) >= 1) AND (length(TRIM(BOTH FROM name)) <= 160))),
 CONSTRAINT "dfc_z37_tournaments_paid_places_check" CHECK (((paid_places >= 1) AND (paid_places <= 10))),
 CONSTRAINT "dfc_z37_tournaments_pkey" PRIMARY KEY (id),
 CONSTRAINT "dfc_z37_tournaments_prize_pct_check" CHECK ((jsonb_typeof(prize_pct) = 'array'::text)),
 CONSTRAINT "dfc_z37_tournaments_rebuy_diamonds_check" CHECK ((rebuy_diamonds >= 0)),
 CONSTRAINT "dfc_z37_tournaments_rebuy_fc_check" CHECK ((rebuy_fc >= (0)::numeric)),
 CONSTRAINT "dfc_z37_tournaments_rebuy_max_check" CHECK (((rebuy_max >= 0) AND (rebuy_max <= 2))),
 CONSTRAINT "dfc_z37_tournaments_rebuy_prize_pct_check" CHECK (((rebuy_prize_pct >= (0)::numeric) AND (rebuy_prize_pct <= (100)::numeric))),
 CONSTRAINT "dfc_z37_tournaments_signup_admin_pct_check" CHECK (((signup_admin_pct >= (0)::numeric) AND (signup_admin_pct <= (100)::numeric))),
 CONSTRAINT "dfc_z37_tournaments_state_check" CHECK ((state = ANY (ARRAY['draft'::text, 'open'::text, 'locked'::text, 'running'::text, 'settlement_pending'::text, 'settled'::text, 'cancelled'::text]))),
 CONSTRAINT "dfc_z39_hand_fee_settings" CHECK ((((hand_fee_start >= 0) AND (hand_fee_start <= 1000000000)) AND ((hand_fee_cap >= hand_fee_start) AND (hand_fee_cap <= 1000000000)) AND ((hand_fee_step >= 1) AND (hand_fee_step <= 1000000000)) AND ((hand_fee_every >= 1) AND (hand_fee_every <= 1000000)) AND (hand_fee_start <= diamond_initial) AND ((hand_fee_start > 0) OR (hand_fee_cap = 0)))),
 CONSTRAINT "dfc_z40_tournament_entry_mode" CHECK ((((entry_diamonds >= (0)::numeric) AND (entry_diamonds <= (1000000)::numeric)) AND (((signup_mode = 'free'::text) AND (entry_fc = (0)::numeric) AND (entry_diamonds = (0)::numeric)) OR ((signup_mode = 'fc'::text) AND (entry_fc > (0)::numeric) AND (entry_diamonds = (0)::numeric)) OR ((signup_mode = 'diamonds'::text) AND (entry_fc = (0)::numeric) AND (entry_diamonds > (0)::numeric)) OR ((signup_mode = ANY (ARRAY['both'::text, 'either'::text])) AND (entry_fc > (0)::numeric) AND (entry_diamonds > (0)::numeric)))))
);
CREATE TABLE public.dfc_z39_tournament_tables (
 "id" uuid DEFAULT gen_random_uuid() NOT NULL,
 "tournament_id" uuid NOT NULL,
 "table_no" integer NOT NULL,
 "engine_table_id" bigint,
 "last_balance_hand_id" bigint,
 CONSTRAINT "dfc_z39_tournament_tables_engine_table_id_key" UNIQUE (engine_table_id),
 CONSTRAINT "dfc_z39_tournament_tables_pkey" PRIMARY KEY (id),
 CONSTRAINT "dfc_z39_tournament_tables_table_no_check" CHECK ((table_no > 0)),
 CONSTRAINT "dfc_z39_tournament_tables_tournament_id_id_key" UNIQUE (tournament_id, id),
 CONSTRAINT "dfc_z39_tournament_tables_tournament_id_table_no_key" UNIQUE (tournament_id, table_no)
);
CREATE TABLE public.rf_domino_012o_table_modes (
 "table_id" bigint NOT NULL,
 "game_mode" text DEFAULT 'normal'::text NOT NULL,
 "points_target" integer DEFAULT 100 NOT NULL,
 "capicua_bonus" integer DEFAULT 30 NOT NULL,
 "pass_round_bonus" integer DEFAULT 20 NOT NULL,
 "theme" text DEFAULT 'classic'::text NOT NULL,
 "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
 "is_visible" boolean DEFAULT true NOT NULL,
 "entry_stake" numeric(18,3),
 "commission_pct" numeric(7,3),
 "points_seats_target" integer DEFAULT 4 NOT NULL,
 CONSTRAINT "rf_012p_entry_stake_positive" CHECK (((entry_stake IS NULL) OR ((entry_stake >= 0.001) AND (entry_stake <= (5000)::numeric)))),
 CONSTRAINT "rf_domino_012o_table_modes_capicua_bonus_check" CHECK (((capicua_bonus >= 0) AND (capicua_bonus <= 10000))),
 CONSTRAINT "rf_domino_012o_table_modes_game_mode_check" CHECK ((game_mode = ANY (ARRAY['normal'::text, 'points'::text, 'paid_pass'::text]))),
 CONSTRAINT "rf_domino_012o_table_modes_pass_round_bonus_check" CHECK (((pass_round_bonus >= 0) AND (pass_round_bonus <= 10000))),
 CONSTRAINT "rf_domino_012o_table_modes_pkey" PRIMARY KEY (table_id),
 CONSTRAINT "rf_domino_012o_table_modes_points_target_check" CHECK (((points_target >= 10) AND (points_target <= 50000))),
 CONSTRAINT "rf_domino_012o_table_modes_theme_check" CHECK ((theme = ANY (ARRAY['classic'::text, 'diamond'::text, 'gold'::text]))),
 CONSTRAINT "rf_domino_012q_commission_range" CHECK (((commission_pct IS NULL) OR ((commission_pct >= (0)::numeric) AND (commission_pct < (100)::numeric)))),
 CONSTRAINT "rf_domino_012r_seats_range" CHECK ((points_seats_target = ANY (ARRAY[2, 3, 4])))
);
CREATE TABLE public.rf_domino_bot_agents_v17 (
 "slot" smallint NOT NULL,
 "user_id" uuid,
 "display_name" text DEFAULT 'Jugador'::text NOT NULL,
 "difficulty" smallint DEFAULT 50 NOT NULL,
 "enabled" boolean DEFAULT false NOT NULL,
 "avatar_url" text,
 "updated_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
 "play_delay_seconds" smallint DEFAULT 3 NOT NULL,
 CONSTRAINT "rf_bot_delay_range_v195" CHECK (((play_delay_seconds >= 1) AND (play_delay_seconds <= 10))),
 CONSTRAINT "rf_domino_bot_agents_v17_check" CHECK (((user_id IS NOT NULL) OR (enabled = false))),
 CONSTRAINT "rf_domino_bot_agents_v17_difficulty_check" CHECK (((difficulty >= 0) AND (difficulty <= 100))),
 CONSTRAINT "rf_domino_bot_agents_v17_pkey" PRIMARY KEY (slot),
 CONSTRAINT "rf_domino_bot_agents_v17_slot_check" CHECK (((slot >= 1) AND (slot <= 4))),
 CONSTRAINT "rf_domino_bot_agents_v17_user_id_key" UNIQUE (user_id)
);
CREATE TABLE public.rf_domino_bot_claims_v17 (
 "user_id" uuid NOT NULL,
 "claimed_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
 CONSTRAINT "rf_domino_bot_claims_v17_pkey" PRIMARY KEY (user_id)
);
CREATE TABLE public.rf_domino_bot_fund_moves_v17 (
 "id" bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
 "delta" numeric(18,3) NOT NULL,
 "balance_after" numeric(18,3) NOT NULL,
 "movement_type" text NOT NULL,
 "user_id" uuid,
 "table_id" bigint,
 "created_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
 CONSTRAINT "rf_domino_bot_fund_moves_v17_balance_after_check" CHECK ((balance_after >= (0)::numeric)),
 CONSTRAINT "rf_domino_bot_fund_moves_v17_pkey" PRIMARY KEY (id)
);
CREATE TABLE public.rf_domino_bot_fund_v17 (
 "id" smallint DEFAULT 1 NOT NULL,
 "balance" numeric(18,3) DEFAULT 0 NOT NULL,
 "active_table_id" bigint,
 "enabled" boolean DEFAULT false NOT NULL,
 "last_tick_at" timestamp with time zone DEFAULT '-infinity'::timestamp with time zone NOT NULL,
 "updated_at" timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
 "receiver_user_id" uuid,
 "wallet_public_id" character varying(6),
 CONSTRAINT "rf_domino_bot_fund_v17_balance_check" CHECK ((balance >= (0)::numeric)),
 CONSTRAINT "rf_domino_bot_fund_v17_id_check" CHECK ((id = 1)),
 CONSTRAINT "rf_domino_bot_fund_v17_pkey" PRIMARY KEY (id)
);
CREATE TABLE public.rf_domino_bot_instances_v18 (
 "table_id" bigint NOT NULL,
 "slot" smallint NOT NULL,
 "user_id" uuid,
 CONSTRAINT "rf_domino_bot_instances_v18_pkey" PRIMARY KEY (table_id, slot),
 CONSTRAINT "rf_domino_bot_instances_v18_slot_check" CHECK (((slot >= 1) AND (slot <= 4))),
 CONSTRAINT "rf_domino_bot_instances_v18_user_id_key" UNIQUE (user_id)
);
CREATE TABLE public.rf_domino_configs (
 "id" smallint NOT NULL,
 "name" text NOT NULL,
 "mode" text NOT NULL,
 "active" boolean DEFAULT true NOT NULL,
 "min_entry" numeric(18,3) DEFAULT 0.300 NOT NULL,
 "hand_stake" numeric(18,3) DEFAULT 0.030 NOT NULL,
 "commission_pct" numeric(6,3) DEFAULT 1.000 NOT NULL,
 "pass_fee" numeric(18,3) DEFAULT 0.000 NOT NULL,
 "min_continue_balance" numeric(18,3) DEFAULT 0.060 NOT NULL,
 "turn_seconds" integer DEFAULT 15 NOT NULL,
 "shuffle_seconds" numeric(6,2) DEFAULT 4.00 NOT NULL,
 "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
 CONSTRAINT "rf_domino_configs_commission_pct_check" CHECK (((commission_pct >= (0)::numeric) AND (commission_pct <= (100)::numeric))),
 CONSTRAINT "rf_domino_configs_hand_stake_check" CHECK ((hand_stake >= (0)::numeric)),
 CONSTRAINT "rf_domino_configs_min_continue_balance_check" CHECK ((min_continue_balance >= (0)::numeric)),
 CONSTRAINT "rf_domino_configs_min_entry_check" CHECK ((min_entry > (0)::numeric)),
 CONSTRAINT "rf_domino_configs_mode_check" CHECK ((mode = ANY (ARRAY['normal'::text, 'paid_pass'::text]))),
 CONSTRAINT "rf_domino_configs_pass_fee_check" CHECK ((pass_fee >= (0)::numeric)),
 CONSTRAINT "rf_domino_configs_pkey" PRIMARY KEY (id),
 CONSTRAINT "rf_domino_configs_shuffle_seconds_check" CHECK (((shuffle_seconds >= (1)::numeric) AND (shuffle_seconds <= (15)::numeric))),
 CONSTRAINT "rf_domino_configs_turn_seconds_check" CHECK (((turn_seconds >= 5) AND (turn_seconds <= 120)))
);
CREATE TABLE public.rf_domino_hands (
 "id" bigint GENERATED BY DEFAULT AS IDENTITY NOT NULL,
 "table_id" bigint NOT NULL,
 "status" text DEFAULT 'shuffling'::text NOT NULL,
 "board" jsonb DEFAULT '[]'::jsonb NOT NULL,
 "open_left" integer,
 "open_right" integer,
 "turn_user_id" uuid,
 "turn_deadline" timestamp with time zone,
 "play_starts_at" timestamp with time zone,
 "consecutive_passes" integer DEFAULT 0 NOT NULL,
 "last_play_user_id" uuid,
 "pot" numeric(18,3) DEFAULT 0 NOT NULL,
 "commission" numeric(18,3) DEFAULT 0 NOT NULL,
 "winner_user_id" uuid,
 "winner_reason" text,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 "settled_at" timestamp with time zone,
 "auto_pass_started_at" timestamp with time zone,
 CONSTRAINT "rf_domino_hands_pkey" PRIMARY KEY (id),
 CONSTRAINT "rf_domino_hands_status_check" CHECK ((status = ANY (ARRAY['shuffling'::text, 'playing'::text, 'settled'::text])))
);
CREATE TABLE public.rf_domino_moves (
 "id" bigint GENERATED BY DEFAULT AS IDENTITY NOT NULL,
 "hand_id" bigint NOT NULL,
 "user_id" uuid,
 "action" text NOT NULL,
 "tile" jsonb,
 "amount" numeric(18,3),
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 "side" text,
 CONSTRAINT "rf_domino_moves_pkey" PRIMARY KEY (id)
);
CREATE TABLE public.rf_domino_seats (
 "id" uuid DEFAULT gen_random_uuid() NOT NULL,
 "table_id" bigint NOT NULL,
 "user_id" uuid NOT NULL,
 "seat_no" smallint NOT NULL,
 "table_balance" numeric(18,3) DEFAULT 0 NOT NULL,
 "state" text DEFAULT 'active'::text NOT NULL,
 "joined_at" timestamp with time zone DEFAULT now() NOT NULL,
 "last_seen_at" timestamp with time zone,
 "is_ready" boolean DEFAULT true NOT NULL,
 CONSTRAINT "rf_domino_seats_pkey" PRIMARY KEY (id),
 CONSTRAINT "rf_domino_seats_seat_no_check" CHECK (((seat_no >= 1) AND (seat_no <= 4))),
 CONSTRAINT "rf_domino_seats_state_check" CHECK ((state = ANY (ARRAY['active'::text, 'leave_after_hand'::text, 'abandoned'::text]))),
 CONSTRAINT "rf_domino_seats_table_id_seat_no_key" UNIQUE (table_id, seat_no),
 CONSTRAINT "rf_domino_seats_user_id_key" UNIQUE (user_id)
);
CREATE TABLE public.rf_domino_tables (
 "id" bigint GENERATED BY DEFAULT AS IDENTITY NOT NULL,
 "config_id" smallint NOT NULL,
 "table_no" integer NOT NULL,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 CONSTRAINT "rf_domino_tables_config_id_table_no_key" UNIQUE (config_id, table_no),
 CONSTRAINT "rf_domino_tables_pkey" PRIMARY KEY (id)
);
CREATE TABLE public.rf_profiles (
 "id" uuid NOT NULL,
 "public_id" character varying(6) NOT NULL,
 "first_name" text DEFAULT ''::text NOT NULL,
 "last_name" text DEFAULT ''::text NOT NULL,
 "role" text DEFAULT 'user'::text NOT NULL,
 "balance" numeric(18,3) DEFAULT 0 NOT NULL,
 "whatsapp" text,
 "auto_repeat" boolean DEFAULT false NOT NULL,
 "saved_plays" jsonb DEFAULT '{}'::jsonb NOT NULL,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 "updated_at" timestamp with time zone DEFAULT now() NOT NULL,
 "saved_play_taps" jsonb DEFAULT '{}'::jsonb NOT NULL,
 "fixed_stake_enabled" boolean DEFAULT false NOT NULL,
 "fixed_stake_amount" numeric(18,3),
 "sound_enabled" boolean DEFAULT true NOT NULL,
 "flash_enabled" boolean DEFAULT true NOT NULL,
 "registration_bonus_paid" boolean DEFAULT false NOT NULL,
 "avatar_url" text,
 CONSTRAINT "rf_profiles_pkey" PRIMARY KEY (id),
 CONSTRAINT "rf_profiles_public_id_key" UNIQUE (public_id),
 CONSTRAINT "rf_profiles_role_check" CHECK ((role = ANY (ARRAY['leader'::text, 'promoter'::text, 'user'::text])))
);
CREATE TABLE public.rf_wallet_ledger (
 "id" bigint GENERATED BY DEFAULT AS IDENTITY NOT NULL,
 "user_id" uuid NOT NULL,
 "delta" numeric(18,3) NOT NULL,
 "balance_after" numeric(18,3) NOT NULL,
 "movement_type" text NOT NULL,
 "reference" text,
 "created_by" uuid,
 "created_at" timestamp with time zone DEFAULT now() NOT NULL,
 CONSTRAINT "rf_wallet_ledger_pkey" PRIMARY KEY (id)
);

CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('fixture.uid',true),'')::uuid $$;
CREATE FUNCTION public.dfc_z37_is_admin() RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT coalesce(current_setting('fixture.admin',true),'')='true' $$;
CREATE TABLE public.fixture_diamond_wallet(user_id uuid PRIMARY KEY, balance numeric NOT NULL);
CREATE TABLE public.fixture_diamond_events(event_key text PRIMARY KEY);
CREATE FUNCTION public.dfc_z9_diamond_transfer(p_sender uuid,p_recipient uuid,p_amount numeric,p_event text,p_category text,p_require boolean,p_details jsonb)
 RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN
 INSERT INTO public.fixture_diamond_events VALUES(p_event) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RETURN false; END IF;
 IF p_sender IS NOT NULL THEN UPDATE public.fixture_diamond_wallet SET balance=balance-p_amount WHERE user_id=p_sender AND (NOT p_require OR balance>=p_amount); IF NOT FOUND THEN RAISE EXCEPTION 'Diamantes insuficientes'; END IF; END IF;
 IF p_recipient IS NOT NULL THEN INSERT INTO public.fixture_diamond_wallet VALUES(p_recipient,p_amount) ON CONFLICT(user_id) DO UPDATE SET balance=fixture_diamond_wallet.balance+excluded.balance; END IF;
 RETURN true;
 END $$;
CREATE FUNCTION public.dfc_z37_admin_save_tournament(p_input jsonb) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v_id uuid:=coalesce((p_input->>'id')::uuid,(p_input->>'draft_id')::uuid,gen_random_uuid());
BEGIN
 INSERT INTO public.dfc_z37_tournaments(id,name,artwork_key,starts_at,registration_closes_at,diamond_initial,diamond_pass_cost,diamond_minimum,paid_places,min_players)
 VALUES(v_id,'Fixture','gold_blue',now()+interval '2 days',now()+interval '1 day',100,1,10,1,(p_input->>'min_players')::integer)
 ON CONFLICT ON CONSTRAINT dfc_z37_tournaments_pkey DO UPDATE SET min_players=excluded.min_players;
 RETURN v_id;
END $$;
CREATE FUNCTION dfc_private.tournament_balance_too_low(p_balance bigint,p_min bigint) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT p_balance<p_min $$;
CREATE FUNCTION dfc_private.tournament_next_hand_fee(p_table bigint) RETURNS bigint LANGUAGE sql STABLE AS $$ SELECT 10::bigint $$;
CREATE FUNCTION dfc_private.refund_tournament_signup(p_event uuid,p_user uuid,p_currency text,p_amount numeric) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'Legacy refund intentionally not simulated'; END $$;
CREATE FUNCTION dfc_private.close_tournament_registration(p_event uuid) RETURNS text LANGUAGE plpgsql AS $$ BEGIN RETURN dfc_private.close_tournament_registration(p_event,false); END $$;

-- Additional hand engine metadata and legacy trigger dependencies.
CREATE TABLE public.rf_domino_hand_players(
 hand_id bigint NOT NULL REFERENCES public.rf_domino_hands(id),
 user_id uuid NOT NULL,seat_no smallint NOT NULL,tiles jsonb NOT NULL DEFAULT '[]',
 exit_forfeit_prize boolean NOT NULL DEFAULT false,left_table boolean NOT NULL DEFAULT false,
 detached_balance numeric NOT NULL DEFAULT 0,PRIMARY KEY(hand_id,user_id),UNIQUE(hand_id,seat_no)
);
CREATE TABLE dfc_private.cup_feature_control(id int PRIMARY KEY,enabled boolean NOT NULL);
INSERT INTO dfc_private.cup_feature_control VALUES(1,true);
-- Only the referenced columns are simulated for non-tournament regressions.
CREATE TABLE public.rf_domino_012n_matches(table_id bigint,status text);
CREATE FUNCTION dfc_private.cup_credit_score(p_user uuid,p_kind text,p_source text,p_mode text,p_points integer) RETURNS void LANGUAGE sql AS $$
 INSERT INTO dfc_private.cup_score_events(user_id,source_kind,source_id,game_mode,points) VALUES(p_user,p_kind,p_source,p_mode,p_points) ON CONFLICT DO NOTHING;
$$;
CREATE OR REPLACE FUNCTION public.rf_domino_tiles_pips_v11(p_tiles jsonb)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select coalesce(sum((x->>0)::int+(x->>1)::int),0)::int from jsonb_array_elements(coalesce(p_tiles,'[]'::jsonb)) x;
$function$
;

-- Payout schema metadata only; no real accounts, cards or balances.
CREATE TABLE public.dfc_z15_admin_diamond_vault (
id integer NOT NULL,
balance numeric(18,3) DEFAULT 0 NOT NULL,
updated_at timestamp with time zone DEFAULT now() NOT NULL,
CONSTRAINT dfc_z15_admin_diamond_vault_balance_check CHECK ((balance >= (0)::numeric)),
CONSTRAINT dfc_z15_admin_diamond_vault_id_check CHECK ((id = 1)),
CONSTRAINT dfc_z15_admin_diamond_vault_pkey PRIMARY KEY (id)
);
CREATE TABLE public.dfc_z15_admin_diamond_ledger (
id bigint GENERATED BY DEFAULT AS IDENTITY NOT NULL,
event_key text NOT NULL,
delta numeric(18,3) NOT NULL,
balance_after numeric(18,3) NOT NULL,
movement_type text NOT NULL,
actor_id uuid,
target_id uuid,
created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
CONSTRAINT dfc_z15_admin_diamond_ledger_balance_after_check CHECK ((balance_after >= (0)::numeric)),
CONSTRAINT dfc_z15_admin_diamond_ledger_delta_check CHECK ((delta <> (0)::numeric)),
CONSTRAINT dfc_z15_admin_diamond_ledger_event_key_key UNIQUE (event_key),
CONSTRAINT dfc_z15_admin_diamond_ledger_pkey PRIMARY KEY (id)
);
CREATE TABLE public.dfc_z31_gift_cards (
id uuid DEFAULT gen_random_uuid() NOT NULL,
campaign_id uuid,
recipient_id uuid NOT NULL,
amount numeric(18,3) NOT NULL,
created_at timestamp with time zone DEFAULT now() NOT NULL,
redeemed_at timestamp with time zone,
expires_at timestamp with time zone,
expired_at timestamp with time zone,
expired_acknowledged_at timestamp with time zone,
refund_at timestamp with time zone,
origin_name text,
origin_detail text,
trash_cleared_at timestamp with time zone,
points_match_id uuid,
points_full_prize boolean DEFAULT false NOT NULL,
tournament_id uuid,
refund_tournament_id uuid,
CONSTRAINT dfc_gift_one_points_prize UNIQUE (points_match_id, recipient_id),
CONSTRAINT dfc_gift_single_origin CHECK ((num_nonnulls(campaign_id, points_match_id, tournament_id, refund_tournament_id) = 1)),
CONSTRAINT dfc_refund_once UNIQUE (refund_tournament_id, recipient_id),
CONSTRAINT dfc_z31_gift_cards_amount_check CHECK ((amount > (0)::numeric)),
CONSTRAINT dfc_z31_gift_cards_campaign_id_recipient_id_key UNIQUE (campaign_id, recipient_id),
CONSTRAINT dfc_z31_gift_cards_pkey PRIMARY KEY (id)
);
CREATE TABLE public.dfc_z37_tournament_prizes (
tournament_id uuid NOT NULL,
"position" integer NOT NULL,
user_id uuid NOT NULL,
fc_amount numeric(20,2) NOT NULL,
diamond_amount numeric(18,3) DEFAULT 0 NOT NULL,
card_reference text,
settlement_status text DEFAULT 'pending'::text NOT NULL,
issued_at timestamp with time zone,
CONSTRAINT dfc_z37_tournament_prizes_card_reference_key UNIQUE (card_reference),
CONSTRAINT dfc_z37_tournament_prizes_diamond_amount_check CHECK ((diamond_amount >= (0)::numeric)),
CONSTRAINT dfc_z37_tournament_prizes_fc_amount_check CHECK ((fc_amount >= (0)::numeric)),
CONSTRAINT dfc_z37_tournament_prizes_pkey PRIMARY KEY (tournament_id, "position"),
CONSTRAINT dfc_z37_tournament_prizes_position_check CHECK ((("position" >= 1) AND ("position" <= 10))),
CONSTRAINT dfc_z37_tournament_prizes_settlement_status_check CHECK ((settlement_status = ANY (ARRAY['pending'::text, 'processing'::text, 'settled'::text, 'failed'::text]))),
CONSTRAINT dfc_z37_tournament_prizes_tournament_id_user_id_key UNIQUE (tournament_id, user_id)
);
CREATE TABLE dfc_private.tournament_payout_rules_z40 (
tournament_id uuid NOT NULL,
currency text NOT NULL,
mode text NOT NULL,
tiers jsonb NOT NULL,
updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
CONSTRAINT tournament_payout_rules_z40_currency_check CHECK ((currency = ANY (ARRAY['fc'::text, 'diamonds'::text]))),
CONSTRAINT tournament_payout_rules_z40_mode_check CHECK ((mode = ANY (ARRAY['manual'::text, 'automatic'::text]))),
CONSTRAINT tournament_payout_rules_z40_pkey PRIMARY KEY (tournament_id, currency),
CONSTRAINT tournament_payout_rules_z40_tiers_check CHECK ((jsonb_typeof(tiers) = 'array'::text))
);
CREATE TABLE dfc_private.tournament_payout_history_z40 (
id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
tournament_id uuid NOT NULL,
currency text NOT NULL,
source text NOT NULL,
rule jsonb NOT NULL,
actor uuid,
created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
CONSTRAINT tournament_payout_history_z40_currency_check CHECK ((currency = ANY (ARRAY['fc'::text, 'diamonds'::text]))),
CONSTRAINT tournament_payout_history_z40_pkey PRIMARY KEY (id),
CONSTRAINT tournament_payout_history_z40_source_check CHECK ((source = ANY (ARRAY['settings'::text, 'effective'::text, 'settlement'::text])))
);
CREATE TABLE dfc_private.dfc_reserve_close_044 (
tournament_id uuid NOT NULL,
net bigint NOT NULL,
outstanding numeric NOT NULL,
closed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
CONSTRAINT dfc_reserve_close_044_outstanding_check CHECK ((outstanding >= (0)::numeric)),
CONSTRAINT dfc_reserve_close_044_pkey PRIMARY KEY (tournament_id)
);
CREATE TABLE dfc_private.tournament_diamond_chests_review (
id uuid NOT NULL,
tournament_id uuid NOT NULL,
user_id uuid NOT NULL,
source text NOT NULL,
"position" integer NOT NULL,
origin text NOT NULL,
amount numeric(15,3) NOT NULL,
created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
claimed_at timestamp with time zone,
CONSTRAINT tournament_diamond_chests_rev_tournament_id_source_position_key UNIQUE (tournament_id, source, "position"),
CONSTRAINT tournament_diamond_chests_revi_tournament_id_source_user_id_key UNIQUE (tournament_id, source, user_id),
CONSTRAINT tournament_diamond_chests_review_amount_check CHECK ((amount > (0)::numeric)),
CONSTRAINT tournament_diamond_chests_review_pkey PRIMARY KEY (id),
CONSTRAINT tournament_diamond_chests_review_position_check CHECK (("position" > 0)),
CONSTRAINT tournament_diamond_chests_review_source_check CHECK ((source = ANY (ARRAY['normal'::text, 'extra'::text])))
);
CREATE TABLE dfc_private.tournament_diamond_close_config_review (
tournament_id uuid NOT NULL,
champion uuid,
gross numeric(15,3),
extra_fixed numeric(15,3) NOT NULL,
extra_cap numeric(15,3) NOT NULL,
reserved numeric(15,3) DEFAULT 0 NOT NULL,
consumed_at timestamp with time zone,
released_at timestamp with time zone,
CONSTRAINT tournament_diamond_close_config_review_check CHECK (((reserved >= (0)::numeric) AND (reserved <= extra_fixed))),
CONSTRAINT tournament_diamond_close_config_review_check1 CHECK (((consumed_at IS NULL) OR (released_at IS NULL))),
CONSTRAINT tournament_diamond_close_config_review_check2 CHECK (((champion IS NULL) = (gross IS NULL))),
CONSTRAINT tournament_diamond_close_config_review_extra_cap_check CHECK ((extra_cap >= (0)::numeric)),
CONSTRAINT tournament_diamond_close_config_review_extra_fixed_check CHECK ((extra_fixed >= (0)::numeric)),
CONSTRAINT tournament_diamond_close_config_review_gross_check CHECK ((gross >= (0)::numeric)),
CONSTRAINT tournament_diamond_close_config_review_pkey PRIMARY KEY (tournament_id)
);
CREATE TABLE dfc_private.tournament_diamond_close_receipts_review (
tournament_id uuid NOT NULL,
champion uuid NOT NULL,
gross numeric(15,3) NOT NULL,
normal_prizes numeric(15,3) NOT NULL,
commission numeric(15,3) NOT NULL,
extra_fixed numeric(15,3) NOT NULL,
extra_prizes numeric(15,3) NOT NULL,
extra_surplus numeric(15,3) NOT NULL,
created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
CONSTRAINT tournament_diamond_close_receipts_review_check CHECK ((gross = (normal_prizes + commission))),
CONSTRAINT tournament_diamond_close_receipts_review_check1 CHECK ((extra_fixed = (extra_prizes + extra_surplus))),
CONSTRAINT tournament_diamond_close_receipts_review_pkey PRIMARY KEY (tournament_id)
);
CREATE OR REPLACE FUNCTION dfc_private.close_reserve_044(e uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare net_amt bigint; b numeric; applied numeric;
begin
 select diamond_elimination_reserve into strict net_amt from public.dfc_z37_tournament_funds where tournament_id=e for update;
 if exists(select 1 from dfc_private.dfc_reserve_close_044 where tournament_id=e) then return; end if;
 select balance into strict b from public.dfc_z15_admin_diamond_vault where id=1 for update;
 applied:=greatest(net_amt,-b);
 insert into dfc_private.dfc_reserve_close_044(tournament_id,net,outstanding) values(e,net_amt,applied-net_amt);
 if applied<>0 then
  update public.dfc_z15_admin_diamond_vault set balance=balance+applied,updated_at=clock_timestamp() where id=1 returning balance into b;
  insert into public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type)
  values('DFC-RESERVA:'||e,applied,b,'TORNEO_RESERVA');
 end if;
 update public.dfc_z37_tournament_funds set diamond_elimination_reserve=0,updated_at=clock_timestamp() where tournament_id=e;
end $function$
;

CREATE OR REPLACE FUNCTION dfc_private.tournament_allocate_prizes(p_total numeric, p_percentages jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  with quotas as (
    select position, round(p_total*100,0) as cents,
      round(p_total*100,0) * value::numeric / nullif(sum(value::numeric) over (),0) as quota
    from jsonb_array_elements_text(p_percentages) with ordinality p(value,position)
  ), rounded as (
    select position,floor(quota) as whole,
      cents-sum(floor(quota)) over () as cents_left,
      row_number() over (order by quota-floor(quota) desc,position) as remainder_order
    from quotas
  )
  select coalesce(jsonb_agg(jsonb_build_object('position',position,'amount_fc',
    (whole+case when remainder_order<=cents_left then 1 else 0 end)/100) order by position),'[]'::jsonb)
  from rounded
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.tournament_allocate_diamonds(p_total numeric, p_percentages jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
SELECT coalesce(jsonb_agg(jsonb_build_object('position',p.position,'amount_diamonds',p.amount_fc/10) ORDER BY p.position),'[]'::jsonb)
FROM jsonb_to_recordset(dfc_private.tournament_allocate_prizes(p_total*10,p_percentages)) p(position integer,amount_fc numeric)
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.tournament_payout_effective_z40(p_id uuid, p_currency text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT jsonb_build_object('mode',coalesce(r.mode,'manual'),'threshold',coalesce((tier.value->>'threshold')::numeric,0),
 'admin_pct',coalesce((tier.value->>'admin_pct')::numeric,t.signup_admin_pct),
 'prize_pct',coalesce(tier.value->'prize_pct',t.prize_pct))
 FROM public.dfc_z37_tournaments t
 JOIN public.dfc_z37_tournament_funds f ON f.tournament_id=t.id
 LEFT JOIN dfc_private.tournament_payout_rules_z40 r ON r.tournament_id=t.id AND r.currency=p_currency
 LEFT JOIN LATERAL (
  SELECT value FROM jsonb_array_elements(r.tiers) value
  WHERE (value->>'threshold')::numeric<=CASE WHEN p_currency='fc' THEN f.fc_signup_gross+t.funded_fc+ceil(f.fc_rebuy_gross*t.rebuy_prize_pct)/100 ELSE f.diamond_signup_gross END
  ORDER BY (value->>'threshold')::numeric DESC LIMIT 1
 ) tier ON true
 WHERE t.id=p_id AND p_currency IN ('fc','diamonds')
$function$
;

CREATE OR REPLACE FUNCTION dfc_private.tournament_prize_budget(p_id uuid)
 RETURNS TABLE(signup_fc numeric, sponsor_fc numeric, signup_admin_fc numeric, rebuy_fc numeric, rebuy_pct numeric, base_fc numeric, bonus_fc numeric, admin_fc numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT f.fc_signup_gross,t.funded_fc,parts.commission,coalesce(f.fc_rebuy_gross,0),t.rebuy_prize_pct,
  f.fc_signup_gross+t.funded_fc-least(parts.commission,f.fc_signup_gross+t.funded_fc),
  parts.gross_bonus-greatest(parts.commission-f.fc_signup_gross-t.funded_fc,0),
  parts.commission+f.fc_rebuy_gross-parts.gross_bonus
 FROM public.dfc_z37_tournaments t JOIN public.dfc_z37_tournament_funds f ON f.tournament_id=t.id
 CROSS JOIN LATERAL (SELECT ceil(f.fc_rebuy_gross*t.rebuy_prize_pct)/100 AS gross_bonus) b
 CROSS JOIN LATERAL (SELECT b.gross_bonus,
  CASE WHEN EXISTS(SELECT 1 FROM dfc_private.tournament_payout_rules_z40 r WHERE r.tournament_id=t.id AND r.currency='fc')
  THEN round((f.fc_signup_gross+t.funded_fc+b.gross_bonus)*(dfc_private.tournament_payout_effective_z40(t.id,'fc')->>'admin_pct')::numeric/100,2)
  ELSE round(f.fc_signup_gross*t.signup_admin_pct/100,2) END AS commission) parts
 WHERE t.id=p_id
$function$
;

CREATE TABLE public.fixture_admin_fc_receipts(event_key text PRIMARY KEY,amount numeric NOT NULL);
CREATE FUNCTION public.rf_domino_credit_admin_v11(p_amount numeric,p_kind text,p_event text,p_user uuid) RETURNS void LANGUAGE sql AS $$
 INSERT INTO public.fixture_admin_fc_receipts VALUES(p_event,p_amount);
$$;

-- Minimal fixture-only dependencies for the real state RPC.
CREATE TABLE public.dfc_z11_seat_control(user_id uuid,table_id bigint,auto_mode boolean);
CREATE TABLE dfc_private.tournament_hand_fees(hand_id bigint PRIMARY KEY,tournament_id uuid,amount bigint,players uuid[],settled_at timestamptz);
CREATE FUNCTION public.rf_is_leader(uuid) RETURNS boolean LANGUAGE sql STABLE AS $$SELECT false$$;
CREATE FUNCTION dfc_private.points_exit_contract_web_candidate(bigint,bigint) RETURNS jsonb LANGUAGE sql STABLE AS $$SELECT '{}'::jsonb$$;
CREATE FUNCTION dfc_private.table_gems_045(bigint,bigint) RETURNS jsonb LANGUAGE sql STABLE AS $$SELECT '{}'::jsonb$$;
-- Minimal dependencies of the actual dealer's early result gate.
ALTER TABLE public.rf_domino_012n_matches ADD COLUMN finished_at timestamptz;
CREATE TABLE public.dfc_z37_points_events(match_id uuid,engine_hand_id bigint);
CREATE TABLE dfc_private.points_panel_closures(match_id uuid,hand_id bigint,phase text,completed_at timestamptz,closed_by uuid[] DEFAULT '{}',is_final boolean DEFAULT false,PRIMARY KEY(match_id,hand_id,phase));
CREATE FUNCTION dfc_private.solo_allowed(bigint) RETURNS boolean LANGUAGE sql STABLE AS $$SELECT true$$;
CREATE FUNCTION dfc_private.tournament_merge_pending(bigint) RETURNS boolean LANGUAGE sql STABLE AS $$SELECT false$$;
-- Actual diamond ledger schema and seat-wallet mutation logic, synthetic rows only.
CREATE TABLE public.dfc_diamond_moves_z9 (
id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
event_key text NOT NULL,
sender uuid,
recipient uuid,
amount numeric(18,3) NOT NULL,
category text NOT NULL,
details jsonb DEFAULT '{}'::jsonb NOT NULL,
created_at timestamp with time zone DEFAULT now() NOT NULL,
CONSTRAINT dfc_diamond_moves_z9_amount_check CHECK ((amount > (0)::numeric)),
CONSTRAINT dfc_diamond_moves_z9_check CHECK ((sender IS DISTINCT FROM recipient)),
CONSTRAINT dfc_diamond_moves_z9_event_key_key UNIQUE (event_key),
CONSTRAINT dfc_diamond_moves_z9_pkey PRIMARY KEY (id)
);
CREATE TABLE public.dfc_z16_table_diamond_wallet (
seat_id uuid NOT NULL,
user_id uuid NOT NULL,
table_id bigint NOT NULL,
generation integer DEFAULT 0 NOT NULL,
balance numeric(18,3) DEFAULT 0 NOT NULL,
updated_at timestamp with time zone DEFAULT now() NOT NULL,
CONSTRAINT dfc_z16_table_diamond_wallet_pkey PRIMARY KEY (seat_id)
);
CREATE TABLE public.dfc_z16_table_diamond_ledger (
event_key text NOT NULL,
seat_id uuid NOT NULL,
user_id uuid NOT NULL,
table_id bigint NOT NULL,
delta numeric(18,3) NOT NULL,
balance_after numeric(18,3) NOT NULL,
category text NOT NULL,
created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
CONSTRAINT dfc_z16_table_diamond_ledger_pkey PRIMARY KEY (event_key)
);
CREATE TABLE public.dfc_orbita_config (
tournament_id uuid NOT NULL,
enabled boolean DEFAULT false NOT NULL,
minutes integer DEFAULT 30 NOT NULL,
design text DEFAULT 'Órbita'::text NOT NULL,
note text DEFAULT ''::text NOT NULL,
reminders integer[] DEFAULT '{}'::integer[] NOT NULL,
schedule_revision uuid DEFAULT gen_random_uuid() NOT NULL,
CONSTRAINT dfc_orbita_config_design_check CHECK ((design = ANY (ARRAY['Nebulosa'::text, 'Órbita'::text, 'Eclipse'::text]))),
CONSTRAINT dfc_orbita_config_minutes_check CHECK (((minutes >= 1) AND (minutes <= 10080))),
CONSTRAINT dfc_orbita_config_note_check CHECK ((length(note) <= 240)),
CONSTRAINT dfc_orbita_config_pkey PRIMARY KEY (tournament_id),
CONSTRAINT orbit_reminders_range CHECK (((array_position(reminders, NULL::integer) IS NULL) AND (1 <= ALL (reminders)) AND (10080 >= ALL (reminders))))
);
CREATE OR REPLACE FUNCTION public.dfc_z16_table_delta(p_seat_id uuid, p_amount numeric, p_event text, p_category text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE w public.dfc_z16_table_diamond_wallet%ROWTYPE; v_new numeric(18,3);
BEGIN
 IF p_seat_id IS NULL OR p_amount IS NULL OR round(p_amount,3)<>p_amount
 OR p_amount=0 OR nullif(p_event,'') IS NULL THEN
  RAISE EXCEPTION 'Movimiento de mesa inválido'; END IF;
 SELECT * INTO w FROM public.dfc_z16_table_diamond_wallet
 WHERE seat_id=p_seat_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'La cartera de asiento ya no existe'; END IF;
 IF EXISTS(SELECT 1 FROM public.dfc_z16_table_diamond_ledger WHERE event_key=p_event)
 THEN RETURN false; END IF;
 v_new:=w.balance+p_amount;
 INSERT INTO public.dfc_z16_table_diamond_ledger
  (event_key,seat_id,user_id,table_id,delta,balance_after,category)
 VALUES(p_event,w.seat_id,w.user_id,w.table_id,p_amount,v_new,p_category);
 UPDATE public.dfc_z16_table_diamond_wallet
 SET balance=v_new,updated_at=now() WHERE seat_id=p_seat_id;
 RETURN true;
END $function$
;

CREATE SCHEMA dfc_table_style;
CREATE FUNCTION dfc_table_style.resolve(bigint,bigint,bigint) RETURNS jsonb LANGUAGE sql STABLE AS $$SELECT '{}'::jsonb$$;

CREATE TABLE dfc_private.cup_cycle_rewards (user_id uuid NOT NULL, cycle_no bigint NOT NULL, amount numeric(18,3) NOT NULL, currency text NOT NULL, sponsor_id uuid, gift_id uuid, earned_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL, claimed_at timestamp with time zone, CHECK ((amount > (0)::numeric)), CHECK ((currency = ANY (ARRAY['diamonds'::text, 'fc'::text, 'fc_chest'::text]))), CHECK ((cycle_no > 0)), PRIMARY KEY (user_id, cycle_no));

CREATE TABLE dfc_private.cup_exchanges (id uuid DEFAULT gen_random_uuid() NOT NULL, user_id uuid NOT NULL, request_id uuid NOT NULL, package_id uuid, points bigint NOT NULL, diamonds integer NOT NULL, created_at timestamp with time zone DEFAULT now() NOT NULL, claimed_at timestamp with time zone, CHECK (((diamonds >= 1) AND (diamonds <= 1000000))), PRIMARY KEY (id), CHECK ((points > 0)), UNIQUE (user_id, request_id));

CREATE TABLE dfc_private.cup_reward_config (id integer NOT NULL, cup_reward numeric(18,3) DEFAULT 5 NOT NULL, cup_currency text DEFAULT 'diamonds'::text NOT NULL, cup_claims_enabled boolean DEFAULT true NOT NULL, vip_bonus_enabled boolean DEFAULT false NOT NULL, vip_currency text DEFAULT 'diamonds'::text NOT NULL, vip_bonus numeric(18,3) DEFAULT 5 NOT NULL, interval_unit text DEFAULT 'day'::text NOT NULL, interval_count integer DEFAULT 1 NOT NULL, updated_by uuid, updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL, CHECK ((cup_currency = ANY (ARRAY['diamonds'::text, 'fc'::text, 'fc_chest'::text]))), CHECK (((cup_reward >= 0.001) AND (cup_reward <= (1000000)::numeric))), CHECK ((id = 1)), CHECK (((interval_count >= 1) AND (interval_count <= 365))), CHECK ((interval_unit = ANY (ARRAY['day'::text, 'week'::text, 'month'::text]))), PRIMARY KEY (id), CHECK (((vip_bonus >= 0.001) AND (vip_bonus <= (1000000)::numeric))), CHECK ((vip_currency = ANY (ARRAY['diamonds'::text, 'fc'::text, 'fc_chest'::text]))));

CREATE TABLE dfc_private.cup_shop_config (id integer NOT NULL, enabled boolean NOT NULL, points_per_diamond integer NOT NULL, minimum_points integer NOT NULL, packages jsonb NOT NULL, CHECK ((id = 1)), CHECK ((minimum_points > 0)), PRIMARY KEY (id), CHECK ((points_per_diamond > 0)));

CREATE TABLE dfc_private.cup_vip_bonus_claims (user_id uuid NOT NULL, request_id uuid NOT NULL, amount numeric(18,3) NOT NULL, currency text NOT NULL, gift_id uuid, claimed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL, CHECK ((amount > (0)::numeric)), CHECK ((currency = ANY (ARRAY['diamonds'::text, 'fc'::text, 'fc_chest'::text]))), PRIMARY KEY (user_id, request_id));

INSERT INTO dfc_private.cup_reward_config(id) VALUES(1);
INSERT INTO dfc_private.cup_shop_config VALUES(1,true,100,100,'[]');
-- Minimal row-lock fixture; real payout function uses the separately simulated low-level diamond transfer.
CREATE TABLE public.dfc_diamond_wallet_z9(user_id uuid PRIMARY KEY,balance numeric NOT NULL DEFAULT 0);
CREATE OR REPLACE FUNCTION dfc_private.cup_bonus_due(p_user uuid, p_unit text, p_count integer)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT coalesce(
   (max(claimed_at) AT TIME ZONE 'America/Santo_Domingo' +
    CASE p_unit WHEN 'month' THEN make_interval(months=>p_count)
      WHEN 'week' THEN make_interval(days=>7*p_count) ELSE make_interval(days=>p_count) END)
    AT TIME ZONE 'America/Santo_Domingo','-infinity'::timestamptz)
 FROM dfc_private.cup_vip_bonus_claims WHERE user_id=p_user
$function$
;
CREATE OR REPLACE FUNCTION dfc_private.cup_pay_diamonds(p_user uuid, p_amount numeric, p_event text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_after numeric;
BEGIN
 INSERT INTO public.dfc_diamond_wallet_z9(user_id) VALUES(p_user) ON CONFLICT DO NOTHING;
 PERFORM 1 FROM public.dfc_diamond_wallet_z9 WHERE user_id=p_user FOR UPDATE;
 UPDATE public.dfc_z15_admin_diamond_vault SET balance=balance-p_amount,updated_at=clock_timestamp()
 WHERE id=1 AND balance>=p_amount RETURNING balance INTO v_after;
 IF NOT FOUND THEN RAISE EXCEPTION 'Premio pendiente: saldo administrativo insuficiente'; END IF;
 IF NOT public.dfc_z9_diamond_transfer(NULL,p_user,p_amount,p_event,'COPA_FLASH_COIN',false,jsonb_build_object('source','cup_vip')) THEN
   RAISE EXCEPTION 'Referencia de premio duplicada';
 END IF;
 INSERT INTO public.dfc_z15_admin_diamond_ledger(event_key,delta,balance_after,movement_type,target_id)
 VALUES(p_event,-p_amount,v_after,'COPA_FLASH_COIN',p_user);
END $function$
;
CREATE OR REPLACE FUNCTION dfc_private.cup_pay_reward(p_user uuid, p_amount numeric, p_currency text, p_event text, p_sponsor uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_after numeric; v_wallet numeric; v_card uuid; v_campaign uuid; v_public_id text;
BEGIN
 IF p_currency='diamonds' THEN
   PERFORM dfc_private.cup_pay_diamonds(p_user,p_amount,p_event);
   RETURN NULL;
 ELSIF p_currency='fc' THEN
   UPDATE public.rf_admin_wallet SET balance=balance-p_amount,updated_at=clock_timestamp()
   WHERE id=1 AND balance>=p_amount RETURNING balance INTO v_after;
   IF NOT FOUND THEN RAISE EXCEPTION 'Premio pendiente: saldo administrativo Flash Coin insuficiente'; END IF;
   UPDATE public.rf_profiles SET balance=balance+p_amount,updated_at=clock_timestamp()
   WHERE id=p_user RETURNING balance INTO STRICT v_wallet;
   INSERT INTO public.rf_admin_wallet_ledger(delta,balance_after,movement_type,reference,actor_user_id,target_user_id)
   VALUES(-p_amount,v_after,'COPA_FLASH_COIN',p_event,p_sponsor,p_user);
   INSERT INTO public.rf_wallet_ledger(user_id,delta,balance_after,movement_type,reference,created_by)
   VALUES(p_user,p_amount,v_wallet,'COPA_FLASH_COIN',p_event,p_sponsor);
   RETURN NULL;
 ELSIF p_currency='fc_chest' THEN
   IF p_sponsor IS NULL THEN RAISE EXCEPTION 'Premio pendiente: falta el administrador que autoriza el cofre'; END IF;
   SELECT public_id::text INTO STRICT v_public_id FROM public.rf_profiles WHERE id=p_user;
   INSERT INTO public.dfc_z31_gift_campaigns(request_id,administrator_id,amount,audience_all,audience_ids,recipient_count)
   VALUES(md5(p_event||':campaign')::uuid,p_sponsor,p_amount,false,ARRAY[v_public_id],1) RETURNING id INTO v_campaign;
   -- The campaign trigger must have reserved the exact amount.
   IF NOT EXISTS(SELECT 1 FROM dfc_private.z40_funded_campaign WHERE campaign_id=v_campaign AND funded=p_amount)
   THEN RAISE EXCEPTION 'No se reservó el cofre desde la cartera administrativa'; END IF;
   v_card:=md5(p_event||':card')::uuid;
   INSERT INTO public.dfc_z31_gift_cards(id,campaign_id,recipient_id,amount,origin_name,origin_detail)
   VALUES(v_card,v_campaign,p_user,p_amount,'Copa Flash Coin VIP','Premio de Copa · '||CASE WHEN p_event LIKE 'DFC-CUP-VIP:%' THEN 'VIP 10' ELSE 'Copa completada' END);
   RETURN v_card;
 ELSE RAISE EXCEPTION 'Tipo de recompensa no permitido'; END IF;
END $function$
;
CREATE OR REPLACE FUNCTION dfc_private.cup_snapshot_cycles()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_old bigint:=0; cfg dfc_private.cup_reward_config%rowtype;
BEGIN
 IF TG_OP='UPDATE' THEN v_old:=OLD.total_points/10000; END IF;
 IF NEW.total_points/10000<=v_old THEN RETURN NEW; END IF;
 SELECT * INTO STRICT cfg FROM dfc_private.cup_reward_config WHERE id=1;
 INSERT INTO dfc_private.cup_cycle_rewards(user_id,cycle_no,amount,currency,sponsor_id)
 SELECT NEW.user_id,c,cfg.cup_reward,cfg.cup_currency,cfg.updated_by FROM generate_series(v_old+1,NEW.total_points/10000) c
 ON CONFLICT DO NOTHING;
 RETURN NEW;
END $function$
;
CREATE TRIGGER cup_snapshot_cycles AFTER INSERT OR UPDATE OF total_points ON dfc_private.cup_score_totals FOR EACH ROW EXECUTE FUNCTION dfc_private.cup_snapshot_cycles();

-- Presence and seat query fixture; no production data or wallet effects.
ALTER TABLE public.dfc_z11_seat_control ADD COLUMN updated_at timestamptz;
ALTER TABLE public.dfc_z11_seat_control ADD PRIMARY KEY(user_id);
CREATE TABLE public.dfc_z29_table_presence(user_id uuid PRIMARY KEY,table_id bigint,inside_table boolean,pending_hand_id bigint,left_screen_at timestamptz,updated_at timestamptz);
CREATE TABLE dfc_private.points_final_players(match_id uuid,user_id uuid,auto_mode boolean,continued_at timestamptz);
CREATE TABLE public.dfc_z37_points_participants(match_id uuid,user_id uuid,charged boolean DEFAULT true,team smallint DEFAULT 1,absent_at timestamptz);
CREATE TABLE public.rf_domino_012r_waitlist(user_id uuid,table_id bigint,status text,created_at timestamptz DEFAULT now());
CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$SELECT 'service_role'::text$$;
