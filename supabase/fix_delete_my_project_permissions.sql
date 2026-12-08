-- Run this in the Supabase SQL Editor if delete_my_project returns HTTP 403.
revoke all on function public.delete_my_project(uuid) from public, anon;
grant usage on schema public to authenticated;
grant execute on function public.delete_my_project(uuid) to authenticated;

-- Refresh PostgREST's function permissions/schema cache.
notify pgrst, 'reload schema';
