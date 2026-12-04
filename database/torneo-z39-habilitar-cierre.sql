begin;

grant execute on function public.dfc_z39_admin_open_tournament(uuid) to authenticated;

commit;
