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

create table if not exists public.monthly_point_balances (
  user_id uuid not null references auth.users(id) on delete cascade,
  month_start date not null,
  remaining integer not null check (remaining between 0 and 100),
  updated_at timestamptz not null default now(),
  primary key (user_id, month_start)
);

alter table public.monthly_point_balances enable row level security;
revoke all on public.monthly_point_balances from anon, authenticated;

-- The current month's allowance is created on first use. Earlier months'
-- unused points remain expired and can never be spent or carried forward.
create or replace function public.get_my_monthly_points()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_month date := date_trunc('month', now() at time zone 'utc')::date;
  v_remaining integer;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  insert into public.monthly_point_balances (user_id, month_start, remaining)
  values (v_user_id, v_month, 100)
  on conflict (user_id, month_start) do nothing;
  select remaining into v_remaining
  from public.monthly_point_balances
  where user_id = v_user_id and month_start = v_month;
  return v_remaining;
end;
$$;

create or replace function public.publish_project(
  p_title text,
  p_category text,
  p_description text,
  p_budget numeric,
  p_currency text default 'USD'
)
returns table (project_id uuid, points_remaining integer)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_month date := date_trunc('month', now() at time zone 'utc')::date;
  v_remaining integer;
  v_project_id uuid;
  v_currency text := upper(coalesce(p_currency, 'USD'));
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if char_length(trim(p_title)) not between 8 and 160
    or char_length(trim(p_description)) not between 20 and 5000
    or p_category not in ('Desarrollo web', 'Videojuegos', 'Aplicaciones', 'Diseño', 'Programación', 'Otro')
    or p_budget < 1 or p_budget > 10000000
    or v_currency not in ('USD', 'EUR', 'MXN', 'ARS', 'COP', 'CLP') then
    raise exception 'Datos del proyecto no válidos';
  end if;

  perform public.get_my_monthly_points();
  update public.monthly_point_balances
    set remaining = remaining - 10, updated_at = now()
    where user_id = v_user_id and month_start = v_month and remaining >= 10
    returning remaining into v_remaining;
  if not found then
    raise exception 'No tienes puntos suficientes. Recibes 100 puntos nuevos al iniciar cada mes.';
  end if;

  insert into public.projects (owner_id, title, category, description, budget, currency)
  values (v_user_id, trim(p_title), p_category, trim(p_description), p_budget, v_currency)
  returning id into v_project_id;
  return query select v_project_id, v_remaining;
end;
$$;

revoke all on function public.get_my_monthly_points() from public;
revoke all on function public.publish_project(text, text, text, numeric, text) from public;
grant execute on function public.get_my_monthly_points() to authenticated;
grant execute on function public.publish_project(text, text, text, numeric, text) to authenticated;

create index if not exists projects_public_listing_idx
  on public.projects (status, created_at desc);

alter table public.projects enable row level security;

drop policy if exists "Anyone can view open projects" on public.projects;
create policy "Anyone can view open projects"
  on public.projects for select
  using (status = 'open');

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
revoke insert on public.projects from anon, authenticated;
grant update, delete on public.projects to authenticated;
