-- Keep the explicitly designated administrator's database profile in sync
-- with the account recognized by the application.
update public.marketplace_profiles mp
set role = 'admin'
from auth.users u
where u.id = mp.user_id
  and lower(trim(coalesce(u.email, ''))) = 'hbiblia@gmail.com';

create or replace function public.create_marketplace_profile()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.marketplace_profiles (user_id, role)
  values (
    new.id,
    case when lower(trim(coalesce(new.email, ''))) = 'hbiblia@gmail.com' then 'admin' else 'member' end
  )
  on conflict (user_id) do nothing;
  return new;
end;
$$;

notify pgrst, 'reload schema';
