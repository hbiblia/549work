-- 549Work marketplace schema. Run this in the Supabase SQL editor.
create table if not exists public.projects (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 8 and 160),
  category text not null check (category in ('Desarrollo web', 'Videojuegos', 'Aplicaciones', 'Diseño', 'Programación', 'Otro')),
  description text not null check (char_length(description) between 20 and 5000),
  budget numeric(12,2) not null check (budget >= 1 and budget <= 10000000),
  currency text not null default 'USD' check (currency in ('USD', 'EUR', 'MXN', 'ARS', 'COP', 'CLP')),
  status text not null default 'open' check (status in ('open', 'closed')),
  created_at timestamptz not null default now()
);

create index if not exists projects_public_listing_idx
  on public.projects (status, created_at desc);

alter table public.projects enable row level security;

drop policy if exists "Anyone can view open projects" on public.projects;
create policy "Anyone can view open projects"
  on public.projects for select
  using (status = 'open');

drop policy if exists "Signed-in users can publish projects" on public.projects;
create policy "Signed-in users can publish projects"
  on public.projects for insert to authenticated
  with check (auth.uid() = owner_id and status = 'open');

drop policy if exists "Owners can update their projects" on public.projects;
create policy "Owners can update their projects"
  on public.projects for update to authenticated
  using (auth.uid() = owner_id)
  with check (auth.uid() = owner_id);

drop policy if exists "Owners can delete their projects" on public.projects;
create policy "Owners can delete their projects"
  on public.projects for delete to authenticated
  using (auth.uid() = owner_id);

grant select on public.projects to anon, authenticated;
grant insert, update, delete on public.projects to authenticated;
