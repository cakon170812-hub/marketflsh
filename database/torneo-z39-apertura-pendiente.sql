begin;

-- The funding flow is available for drafts while settlement is being integrated.
revoke execute on function public.dfc_z39_admin_open_tournament(uuid) from public, anon, authenticated;

commit;
