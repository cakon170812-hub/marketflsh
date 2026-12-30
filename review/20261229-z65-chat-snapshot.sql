create function public.dfc_z65_chat_snapshot(p_table_id bigint,p_limit integer default 40)
returns jsonb language sql stable security invoker set search_path='' as $$
  select jsonb_build_object(
    'messages',coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at,m.message_id)
      from public.rf_domino_chat_list_v150(p_table_id,p_limit) m),'[]'::jsonb),
    'blocked',to_jsonb(public.dfc_mod_blocked_list_v002())
  )
$$;
revoke all on function public.dfc_z65_chat_snapshot(bigint,integer) from public,anon,authenticated,service_role;
grant execute on function public.dfc_z65_chat_snapshot(bigint,integer) to authenticated;
notify pgrst,'reload schema';
