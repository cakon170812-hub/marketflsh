-- Z40 targeted indexes; all tables verified small, no rows modified.
set local lock_timeout='2s';
create index if not exists dfc_z40_opened_gifts_idx on public.dfc_z31_gift_cards (recipient_id, redeemed_at desc, id) where redeemed_at is not null;
create index if not exists dfc_z40_diamond_cards_user_idx on public.dfc_z37_points_diamond_cards (user_id, created_at desc);
create index if not exists dfc_z40_unread_transfers_idx on public.rf_incoming_promoter_notifications (recipient_id, id) where read_at is null;
create index if not exists dfc_z40_points_match_events_idx on public.dfc_z37_points_events (match_id, engine_hand_id desc);
create index if not exists dfc_z40_tournament_player_user_idx on public.dfc_z37_tournament_players (user_id);
