-- Run this in the Supabase SQL Editor if delete_my_project returns HTTP 403.
-- Let project owners delete their own uploaded files through the Supabase Storage API.
drop policy if exists "Project owners can delete own project attachments" on storage.objects;
create policy "Project owners can delete own project attachments"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'project-attachments'
    and (storage.foldername(name))[1] = auth.uid()::text
    and exists (
      select 1 from public.marketplace_profiles mp
      where mp.user_id = auth.uid() and mp.account_type = 'client'
    )
  );

-- Recreate the RPC; file deletion must happen through the Storage API, not storage.objects.
create or replace function public.delete_my_project(p_project_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.marketplace_profiles
    where user_id = v_user_id and account_type = 'client'
  ) then
    raise exception 'Cambia a modo Cliente para eliminar pedidos';
  end if;
  perform 1 from public.projects
  where id = p_project_id and owner_id = v_user_id and status = 'open'
  for update;
  if not found then
    raise exception 'Solo puedes eliminar pedidos propios que aún no hayan sido aceptados';
  end if;

  delete from public.projects
  where id = p_project_id and owner_id = v_user_id and status = 'open';
  if not found then
    raise exception 'El pedido cambió de estado y ya no se puede eliminar';
  end if;
  return true;
end;
$$;

revoke all on function public.delete_my_project(uuid) from public, anon;
grant usage on schema public to authenticated;
grant execute on function public.delete_my_project(uuid) to authenticated;

-- Refresh PostgREST's function permissions/schema cache.
notify pgrst, 'reload schema';
