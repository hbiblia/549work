-- Run this once in the Supabase SQL Editor to enable the public budget toggle.
create table if not exists public.marketplace_settings (
  key text primary key,
  value boolean not null default false,
  updated_at timestamptz not null default now()
);

insert into public.marketplace_settings (key, value)
values ('show_project_budgets', false)
on conflict (key) do nothing;

alter table public.marketplace_settings enable row level security;
revoke all on public.marketplace_settings from anon, authenticated;
grant select on public.marketplace_settings to anon, authenticated;
grant insert, update on public.marketplace_settings to authenticated;

drop policy if exists "Anyone can read marketplace display settings" on public.marketplace_settings;
create policy "Anyone can read marketplace display settings"
  on public.marketplace_settings for select to anon, authenticated
  using (key = 'show_project_budgets');

drop policy if exists "Admins can manage marketplace display settings" on public.marketplace_settings;
create policy "Admins can manage marketplace display settings"
  on public.marketplace_settings for all to authenticated
  using (
    lower(coalesce(auth.jwt()->>'email', '')) = 'hbiblia@gmail.com'
    or exists (
      select 1 from public.marketplace_profiles mp
      where mp.user_id = auth.uid() and mp.role = 'admin'
    )
  )
  with check (
    lower(coalesce(auth.jwt()->>'email', '')) = 'hbiblia@gmail.com'
    or exists (
      select 1 from public.marketplace_profiles mp
      where mp.user_id = auth.uid() and mp.role = 'admin'
    )
  );

notify pgrst, 'reload schema';
