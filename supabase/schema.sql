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

alter table public.projects drop constraint if exists projects_status_check;
alter table public.projects add constraint projects_status_check
  check (status in ('open', 'awaiting_payment', 'in_progress', 'completed', 'cancelled', 'closed'));

create table if not exists public.monthly_point_balances (
  user_id uuid not null references auth.users(id) on delete cascade,
  month_start date not null,
  remaining integer not null check (remaining between 0 and 100),
  updated_at timestamptz not null default now(),
  primary key (user_id, month_start)
);

alter table public.projects
  add column if not exists assigned_professional_id uuid references auth.users(id) on delete set null,
  add column if not exists initial_payment_percent integer check (initial_payment_percent in (50, 100)),
  add column if not exists initial_payment_amount numeric(12,2),
  add column if not exists payment_status text not null default 'not_required'
    check (payment_status in ('not_required', 'pending', 'paid', 'failed', 'refunded'));

create table if not exists public.marketplace_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('member', 'admin')),
  account_type text not null default 'client',
  display_name text,
  phone text,
  country text,
  city text,
  bio text,
  payment_verified boolean not null default false,
  completed_projects integer not null default 0 check (completed_projects >= 0),
  paypal_merchant_id text,
  paypal_onboarded boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.marketplace_settings (
  key text primary key,
  value boolean not null default false,
  updated_at timestamptz not null default now()
);
insert into public.marketplace_settings (key, value)
values ('show_project_budgets', false)
on conflict (key) do nothing;

alter table public.marketplace_profiles
  add column if not exists account_type text not null default 'client';
alter table public.marketplace_profiles
  add column if not exists display_name text,
  add column if not exists phone text,
  add column if not exists country text,
  add column if not exists city text,
  add column if not exists payment_verified boolean not null default false,
  add column if not exists completed_projects integer not null default 0,
  add column if not exists bio text;
alter table public.marketplace_profiles
  drop constraint if exists marketplace_profiles_account_type_check;
alter table public.marketplace_profiles
  add constraint marketplace_profiles_account_type_check
  check (account_type in ('client', 'freelancer'));
update public.marketplace_profiles mp
set account_type = 'client'
from auth.users u
where u.id = mp.user_id
  and lower(coalesce(u.email, '')) <> 'hbiblia@gmail.com'
  and mp.account_type = 'freelancer';
insert into public.marketplace_profiles (user_id)
select id from auth.users
on conflict (user_id) do nothing;
update public.marketplace_profiles mp
set role = 'admin'
from auth.users u
where u.id = mp.user_id
  and lower(trim(coalesce(u.email, ''))) = 'hbiblia@gmail.com';

create or replace function public.create_marketplace_profile()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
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
drop trigger if exists on_auth_user_created_marketplace on auth.users;
create trigger on_auth_user_created_marketplace
  after insert on auth.users
  for each row execute procedure public.create_marketplace_profile();

create or replace function public.set_my_account_type(p_account_type text)
returns text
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
  if p_account_type not in ('client', 'freelancer') then
    raise exception 'Tipo de cuenta no válido';
  end if;
  if p_account_type = 'freelancer'
    and lower(coalesce(auth.jwt()->>'email', '')) <> 'hbiblia@gmail.com' then
    raise exception 'El modo freelance está reservado para la cuenta autorizada';
  end if;
  insert into public.marketplace_profiles (user_id, account_type)
  values (v_user_id, p_account_type)
  on conflict (user_id) do update set account_type = excluded.account_type;
  return p_account_type;
end;
$$;
revoke all on function public.set_my_account_type(text) from public, anon;
grant execute on function public.set_my_account_type(text) to authenticated;

create or replace function public.update_my_profile(
  p_display_name text,
  p_phone text default null,
  p_country text default null,
  p_bio text default null
)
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
  if char_length(trim(coalesce(p_display_name, ''))) not between 2 and 100 then
    raise exception 'El nombre debe tener entre 2 y 100 caracteres';
  end if;
  if p_phone is not null and char_length(p_phone) > 30 then
    raise exception 'El teléfono es demasiado largo';
  end if;
  if p_country is not null and char_length(p_country) > 80 then
    raise exception 'El país es demasiado largo';
  end if;
  if p_bio is not null and char_length(p_bio) > 500 then
    raise exception 'La descripción no puede superar los 500 caracteres';
  end if;
  insert into public.marketplace_profiles (user_id, display_name, phone, country, bio)
  values (v_user_id, trim(p_display_name), nullif(trim(p_phone), ''), nullif(trim(p_country), ''), nullif(trim(p_bio), ''))
  on conflict (user_id) do update set
    display_name = excluded.display_name,
    phone = excluded.phone,
    country = excluded.country,
    bio = excluded.bio;
  return true;
end;
$$;
revoke all on function public.update_my_profile(text, text, text, text) from public, anon;
grant execute on function public.update_my_profile(text, text, text, text) to authenticated;

drop function if exists public.get_project_creator(uuid);
create function public.get_project_creator(p_project_id uuid)
returns table (
  display_name text,
  creator_email text,
  avatar_url text,
  history_count bigint,
  project_history jsonb
)
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if lower(coalesce(auth.jwt()->>'email', '')) <> 'hbiblia@gmail.com'
    or not exists (
      select 1 from public.marketplace_profiles
      where user_id = v_user_id and account_type = 'freelancer'
    ) then
    raise exception 'La información del cliente solo está disponible en modo freelance';
  end if;
  return query
  select
    coalesce(
      nullif(owner_profile.display_name, ''),
      nullif(u.raw_user_meta_data->>'full_name', ''),
      nullif(u.raw_user_meta_data->>'name', ''),
      split_part(coalesce(u.email, 'Cliente'), '@', 1)
    ),
    u.email,
    coalesce(
      nullif(u.raw_user_meta_data->>'avatar_url', ''),
      nullif(u.raw_user_meta_data->>'picture', '')
    ),
    (
      select count(*)::bigint from public.projects past
      where past.owner_id = p.owner_id
        and past.id <> p.id
        and past.status in ('completed', 'closed', 'cancelled', 'open', 'awaiting_payment', 'in_progress')
    ),
    coalesce((
      select jsonb_agg(history_row.item order by history_row.created_at desc)
      from (
        select
          jsonb_build_object(
            'title', past.title,
            'category', past.category,
            'budget', past.budget,
            'currency', past.currency,
            'status', past.status,
            'created_at', past.created_at
          ) as item,
          past.created_at
        from public.projects past
        where past.owner_id = p.owner_id
          and past.id <> p.id
          and past.status in ('completed', 'closed', 'cancelled', 'open', 'awaiting_payment', 'in_progress')
        order by past.created_at desc
        limit 5
      ) history_row
    ), '[]'::jsonb)
  from public.projects p
  join auth.users u on u.id = p.owner_id
  left join public.marketplace_profiles owner_profile on owner_profile.user_id = p.owner_id
  where p.id = p_project_id
    and p.status = 'open'
    and p.owner_id <> v_user_id;
end;
$$;
revoke all on function public.get_project_creator(uuid) from public, anon;
grant execute on function public.get_project_creator(uuid) to authenticated;

create table if not exists public.project_interests (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  professional_id uuid not null references auth.users(id) on delete cascade,
  message text not null check (char_length(message) between 20 and 3000),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined', 'withdrawn')),
  created_at timestamptz not null default now(),
  unique (project_id, professional_id)
);

create table if not exists public.project_payments (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  paypal_order_id text unique,
  paypal_capture_id text unique,
  payer_id uuid not null references auth.users(id),
  payee_merchant_id text not null,
  amount numeric(12,2) not null check (amount > 0),
  currency text not null,
  status text not null default 'created' check (status in ('created', 'approved', 'completed', 'failed', 'refunded')),
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
create table if not exists public.project_attachments (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  storage_path text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 255),
  content_type text not null,
  file_size bigint not null check (file_size > 0 and file_size <= 10485760),
  created_at timestamptz not null default now()
);
create table if not exists public.project_notifications (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  type text not null,
  title text not null,
  message text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create table if not exists public.project_messages (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 3000),
  created_at timestamptz not null default now()
);
create index if not exists project_messages_project_created_idx
  on public.project_messages (project_id, created_at);

alter table public.project_messages enable row level security;
revoke all on public.project_messages from anon, authenticated;
grant select, insert on public.project_messages to authenticated;
drop policy if exists "Project participants can read messages" on public.project_messages;
create policy "Project participants can read messages"
  on public.project_messages for select to authenticated
  using (
    exists (
      select 1 from public.projects p
      where p.id = project_id
        and (p.owner_id = auth.uid() or p.assigned_professional_id = auth.uid())
    )
  );
drop policy if exists "Project participants can send messages" on public.project_messages;
create policy "Project participants can send messages"
  on public.project_messages for insert to authenticated
  with check (
    sender_id = auth.uid()
    and char_length(trim(body)) between 1 and 3000
    and exists (
      select 1 from public.projects p
      where p.id = project_id
        and p.status in ('awaiting_payment', 'in_progress')
        and (p.owner_id = auth.uid() or p.assigned_professional_id = auth.uid())
    )
  );
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
    and not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'project_messages'
    ) then
    alter publication supabase_realtime add table public.project_messages;
  end if;
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
    and not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'project_notifications'
    ) then
    alter publication supabase_realtime add table public.project_notifications;
  end if;
end;
$$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'project-attachments',
  'project-attachments',
  true,
  10485760,
  array[
    'application/pdf',
    'image/jpeg',
    'image/png',
    'image/webp',
    'text/plain',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

alter table public.project_attachments enable row level security;
alter table public.project_notifications enable row level security;
revoke all on public.project_attachments from anon, authenticated;
grant select, insert on public.project_attachments to authenticated;
grant select on public.project_attachments to anon;
revoke all on public.project_notifications from anon, authenticated;
grant select on public.project_notifications to authenticated;
grant update (read_at) on public.project_notifications to authenticated;
drop policy if exists "Clients can read their project notifications" on public.project_notifications;
create policy "Clients can read their project notifications"
  on public.project_notifications for select to authenticated
  using (recipient_id = auth.uid());
drop policy if exists "Recipients can mark their notifications read" on public.project_notifications;
create policy "Recipients can mark their notifications read"
  on public.project_notifications for update to authenticated
  using (recipient_id = auth.uid())
  with check (recipient_id = auth.uid());

drop policy if exists "Anyone can view attachments for open projects" on public.project_attachments;
create policy "Anyone can view attachments for open projects"
  on public.project_attachments for select to anon, authenticated
  using (
    exists (select 1 from public.projects p where p.id = project_id and p.status = 'open')
    or exists (
      select 1 from public.projects p where p.id = project_id
      and (p.owner_id = auth.uid() or p.assigned_professional_id = auth.uid())
    )
  );
drop policy if exists "Admins can read project attachments" on public.project_attachments;
create policy "Admins can read project attachments"
  on public.project_attachments for select to authenticated
  using (
    exists (select 1 from public.marketplace_profiles mp where mp.user_id = auth.uid() and mp.role = 'admin')
  );
drop policy if exists "Project owners can register attachments" on public.project_attachments;
create policy "Project owners can register attachments"
  on public.project_attachments for insert to authenticated
  with check (
    exists (select 1 from public.projects p where p.id = project_id and p.owner_id = auth.uid())
    and split_part(storage_path, '/', 1) = auth.uid()::text
  );

drop policy if exists "Authenticated users can upload own project attachments" on storage.objects;
create policy "Authenticated users can upload own project attachments"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'project-attachments'
    and (storage.foldername(name))[1] = auth.uid()::text
    and exists (
      select 1 from public.marketplace_profiles mp
      where mp.user_id = auth.uid() and mp.account_type = 'client'
    )
  );
drop policy if exists "Anyone can read project attachments" on storage.objects;
create policy "Anyone can read project attachments"
  on storage.objects for select to anon, authenticated
  using (bucket_id = 'project-attachments');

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

create unique index if not exists one_active_paypal_order_per_project
  on public.project_payments (project_id)
  where status in ('created', 'approved');

create or replace function public.record_paypal_capture(
  p_order_id text,
  p_capture_id text,
  p_amount numeric,
  p_currency text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_payment public.project_payments%rowtype;
  v_project public.projects%rowtype;
  v_merchant_id text;
begin
  select * into v_payment from public.project_payments
  where paypal_order_id = p_order_id for update;
  if not found then raise exception 'No se encontró la orden de PayPal'; end if;
  if v_payment.status = 'completed' then return v_payment.project_id; end if;
  if round(v_payment.amount, 2) <> round(p_amount, 2)
    or upper(v_payment.currency) <> upper(p_currency) then
    raise exception 'El importe o moneda capturados no coinciden con el pedido';
  end if;
  select * into v_project from public.projects where id = v_payment.project_id for update;
  if not found or v_project.status <> 'awaiting_payment'
    or v_project.payment_status <> 'pending'
    or round(v_project.initial_payment_amount, 2) <> round(p_amount, 2)
    or upper(v_project.currency) <> upper(p_currency) then
    raise exception 'El proyecto no está esperando este pago';
  end if;
  select paypal_merchant_id into v_merchant_id
  from public.marketplace_profiles
  where user_id = v_project.assigned_professional_id and paypal_onboarded = true;
  if v_merchant_id is null or v_merchant_id <> v_payment.payee_merchant_id then
    raise exception 'El destinatario de PayPal no coincide con el profesional asignado';
  end if;

  update public.project_payments
  set paypal_capture_id = p_capture_id, status = 'completed', paid_at = now()
  where id = v_payment.id;
  update public.projects set status = 'in_progress', payment_status = 'paid'
  where id = v_project.id;
  return v_project.id;
end;
$$;
revoke all on function public.record_paypal_capture(text, text, numeric, text) from public, anon, authenticated;
grant execute on function public.record_paypal_capture(text, text, numeric, text) to service_role;

alter table public.marketplace_profiles enable row level security;
alter table public.marketplace_settings enable row level security;
alter table public.project_interests enable row level security;
alter table public.project_payments enable row level security;
revoke all on public.marketplace_profiles, public.project_interests, public.project_payments from anon, authenticated;
grant select on public.marketplace_profiles, public.project_interests, public.project_payments to authenticated;
grant select on public.marketplace_settings to anon, authenticated;
grant insert, update on public.marketplace_settings to authenticated;
grant insert on public.project_interests to authenticated;

drop policy if exists "Anyone can read marketplace display settings" on public.marketplace_settings;
create policy "Anyone can read marketplace display settings"
  on public.marketplace_settings for select to anon, authenticated
  using (key = 'show_project_budgets');
drop policy if exists "Admins can manage marketplace display settings" on public.marketplace_settings;
create policy "Admins can manage marketplace display settings"
  on public.marketplace_settings for all to authenticated
  using (
    lower(coalesce(auth.jwt()->>'email', '')) = 'hbiblia@gmail.com'
    or exists (select 1 from public.marketplace_profiles mp where mp.user_id = auth.uid() and mp.role = 'admin')
  )
  with check (
    lower(coalesce(auth.jwt()->>'email', '')) = 'hbiblia@gmail.com'
    or exists (select 1 from public.marketplace_profiles mp where mp.user_id = auth.uid() and mp.role = 'admin')
  );

drop policy if exists "Users can read own marketplace profile" on public.marketplace_profiles;
create policy "Users can read own marketplace profile"
  on public.marketplace_profiles for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "Project parties can read interests" on public.project_interests;
create policy "Project parties can read interests"
  on public.project_interests for select to authenticated
  using (
    professional_id = auth.uid()
    or exists (select 1 from public.projects p where p.id = project_id and p.owner_id = auth.uid())
    or exists (select 1 from public.marketplace_profiles mp where mp.user_id = auth.uid() and mp.role = 'admin')
  );
drop policy if exists "Professionals can express interest" on public.project_interests;
create policy "Professionals can express interest"
  on public.project_interests for insert to authenticated
  with check (
    professional_id = auth.uid()
    and exists (select 1 from public.projects p where p.id = project_id and p.status = 'open' and p.owner_id <> auth.uid())
  );

drop policy if exists "Project parties can read payment status" on public.project_payments;
create policy "Project parties can read payment status"
  on public.project_payments for select to authenticated
  using (
    payer_id = auth.uid()
    or exists (select 1 from public.projects p where p.id = project_id and (p.owner_id = auth.uid() or p.assigned_professional_id = auth.uid()))
    or exists (select 1 from public.marketplace_profiles mp where mp.user_id = auth.uid() and mp.role = 'admin')
  );

create or replace function public.admin_accept_project(
  p_project_id uuid,
  p_professional_id uuid,
  p_initial_payment_percent integer
)
returns table (out_project_id uuid, out_payment_amount numeric, out_currency text)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_budget numeric(12,2);
  v_currency text;
  v_amount numeric(12,2);
  v_merchant_id text;
begin
  if not exists (select 1 from public.marketplace_profiles where user_id = auth.uid() and role = 'admin') then
    raise exception 'Solo un administrador puede aceptar proyectos' using errcode = '42501';
  end if;
  if p_initial_payment_percent is null or p_initial_payment_percent not in (50, 100) then
    raise exception 'El pago inicial debe ser 50%% o 100%%';
  end if;
  select paypal_merchant_id into v_merchant_id
  from public.marketplace_profiles
  where user_id = p_professional_id and paypal_onboarded = true;
  if v_merchant_id is null or v_merchant_id = '' then
    raise exception 'El profesional debe completar la conexión con PayPal antes de ser asignado';
  end if;

  select budget, currency into v_budget, v_currency
  from public.projects
  where id = p_project_id and status = 'open'
  for update;
  if not found then raise exception 'El proyecto ya no está disponible'; end if;
  if not exists (
    select 1 from public.project_interests
    where project_id = p_project_id and professional_id = p_professional_id and status = 'pending'
  ) then raise exception 'No se encontró una solicitud pendiente de este profesional'; end if;

  v_amount := round(v_budget * p_initial_payment_percent / 100, 2);
  update public.projects
  set status = 'awaiting_payment',
      assigned_professional_id = p_professional_id,
      initial_payment_percent = p_initial_payment_percent,
      initial_payment_amount = v_amount,
      payment_status = 'pending'
  where id = p_project_id;
  update public.project_interests
  set status = case when professional_id = p_professional_id then 'accepted' else 'declined' end
  where project_id = p_project_id and status = 'pending';
  return query select p_project_id, v_amount, v_currency;
end;
$$;
revoke all on function public.admin_accept_project(uuid, uuid, integer) from public;
grant execute on function public.admin_accept_project(uuid, uuid, integer) to authenticated;

create or replace function public.admin_take_project(
  p_project_id uuid,
  p_initial_payment_percent integer
)
returns table (out_project_id uuid, out_payment_amount numeric, out_currency text)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_project public.projects%rowtype;
  v_merchant_id text;
  v_amount numeric(12,2);
begin
  if v_user_id is null then
    raise exception 'Inicia sesión para aceptar este trabajo' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.marketplace_profiles
    where user_id = v_user_id and role = 'admin'
  ) then
    raise exception 'Solo el administrador puede aceptar trabajos' using errcode = '42501';
  end if;
  if p_initial_payment_percent is null or p_initial_payment_percent not in (50, 100) then
    raise exception 'El anticipo debe ser 50%% o 100%%';
  end if;
  select paypal_merchant_id into v_merchant_id
  from public.marketplace_profiles
  where user_id = v_user_id and paypal_onboarded = true;
  if v_merchant_id is null or v_merchant_id = '' then
    raise exception 'Conecta y habilita tu cuenta PayPal antes de aceptar trabajos';
  end if;

  select * into v_project from public.projects
  where id = p_project_id and status = 'open'
  for update;
  if not found then raise exception 'Este proyecto ya no está disponible'; end if;
  if v_project.owner_id = v_user_id then
    raise exception 'No puedes aceptar tu propio proyecto';
  end if;

  v_amount := round(v_project.budget * p_initial_payment_percent / 100, 2);
  update public.projects
  set status = 'awaiting_payment',
      assigned_professional_id = v_user_id,
      initial_payment_percent = p_initial_payment_percent,
      initial_payment_amount = v_amount,
      payment_status = 'pending'
  where id = p_project_id;

  insert into public.project_notifications (project_id, recipient_id, type, title, message)
  values (
    p_project_id,
    v_project.owner_id,
    'work_accepted',
    'Tu proyecto fue aceptado',
    '549Work aceptó trabajar en “' || v_project.title || '”. Confirma el anticipo desde Mis proyectos para iniciar el trabajo.'
  );

  return query select p_project_id, v_amount, v_project.currency;
end;
$$;
revoke all on function public.admin_take_project(uuid, integer) from public, anon;
grant execute on function public.admin_take_project(uuid, integer) to authenticated;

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

drop function if exists public.publish_project(text, text, text, numeric, text);
create function public.publish_project(
  p_title text,
  p_category text,
  p_description text,
  p_budget numeric,
  p_currency text default 'USD'
)
returns table (project_id uuid, points_remaining integer, points_charged integer)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_month date := date_trunc('month', now() at time zone 'utc')::date;
  v_remaining integer;
  v_cost integer;
  v_project_id uuid;
  v_currency text := upper(coalesce(p_currency, 'USD'));
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.marketplace_profiles
    where user_id = v_user_id and account_type = 'client'
  ) then
    raise exception 'Tu cuenta está en modo freelance. Cambia a modo cliente para publicar proyectos.';
  end if;
  if char_length(trim(p_title)) not between 8 and 160
    or char_length(trim(p_description)) not between 20 and 5000
    or p_category is null or p_category not in ('Desarrollo web', 'Videojuegos', 'Aplicaciones', 'Diseño', 'Programación', 'Otro')
    or p_budget < 1 or p_budget > 10000000
    or v_currency not in ('USD', 'EUR', 'MXN', 'ARS', 'COP', 'CLP') then
    raise exception 'Datos del proyecto no válidos';
  end if;

  v_cost := case p_category
    when 'Desarrollo web' then 10
    when 'Videojuegos' then 30
    when 'Aplicaciones' then 20
    when 'Diseño' then 10
    when 'Programación' then 15
    else 10
  end;

  perform public.get_my_monthly_points();
  update public.monthly_point_balances
    set remaining = remaining - v_cost, updated_at = now()
    where user_id = v_user_id and month_start = v_month and remaining >= v_cost
    returning remaining into v_remaining;
  if not found then
    raise exception 'No tienes puntos suficientes para esta categoría. Recibes 100 puntos nuevos al iniciar cada mes.';
  end if;

  insert into public.projects (owner_id, title, category, description, budget, currency)
  values (v_user_id, trim(p_title), p_category, trim(p_description), p_budget, v_currency)
  returning id into v_project_id;
  return query select v_project_id, v_remaining, v_cost;
end;
$$;

revoke all on function public.get_my_monthly_points() from public;
revoke all on function public.publish_project(text, text, text, numeric, text) from public;
grant execute on function public.get_my_monthly_points() to authenticated;
grant execute on function public.publish_project(text, text, text, numeric, text) to authenticated;

create or replace function public.update_my_project(
  p_project_id uuid,
  p_title text,
  p_category text,
  p_description text,
  p_budget numeric
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_project public.projects%rowtype;
  v_month date := date_trunc('month', now() at time zone 'utc')::date;
  v_old_cost integer;
  v_new_cost integer;
  v_points integer;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.marketplace_profiles
    where user_id = v_user_id and account_type = 'client'
  ) then
    raise exception 'Tu cuenta está en modo freelance. Cambia a modo cliente para editar pedidos.';
  end if;
  if char_length(trim(coalesce(p_title, ''))) not between 8 and 160
    or char_length(trim(coalesce(p_description, ''))) not between 20 and 5000
    or p_category is null or p_category not in ('Desarrollo web', 'Videojuegos', 'Aplicaciones', 'Diseño', 'Programación', 'Otro')
    or p_budget is null or p_budget < 1 or p_budget > 10000000 then
    raise exception 'Datos del proyecto no válidos';
  end if;

  select * into v_project
  from public.projects
  where id = p_project_id and owner_id = v_user_id and status = 'open'
  for update;
  if not found then
    raise exception 'Solo puedes editar proyectos publicados que aún no hayan sido aceptados';
  end if;

  v_old_cost := case v_project.category
    when 'Desarrollo web' then 10
    when 'Videojuegos' then 30
    when 'Aplicaciones' then 20
    when 'Diseño' then 10
    when 'Programación' then 15
    else 10
  end;
  v_new_cost := case p_category
    when 'Desarrollo web' then 10
    when 'Videojuegos' then 30
    when 'Aplicaciones' then 20
    when 'Diseño' then 10
    when 'Programación' then 15
    else 10
  end;

  perform public.get_my_monthly_points();
  if v_new_cost > v_old_cost then
    update public.monthly_point_balances
    set remaining = remaining - (v_new_cost - v_old_cost), updated_at = now()
    where user_id = v_user_id and month_start = v_month
      and remaining >= (v_new_cost - v_old_cost)
    returning remaining into v_points;
    if not found then
      raise exception 'No tienes puntos suficientes para cambiar a esta categoría';
    end if;
  elsif v_new_cost < v_old_cost then
    update public.monthly_point_balances
    set remaining = least(100, remaining + (v_old_cost - v_new_cost)), updated_at = now()
    where user_id = v_user_id and month_start = v_month
    returning remaining into v_points;
  else
    select remaining into v_points
    from public.monthly_point_balances
    where user_id = v_user_id and month_start = v_month;
  end if;

  update public.projects
  set title = trim(p_title),
      category = p_category,
      description = trim(p_description),
      budget = p_budget
  where id = p_project_id;

  return v_points;
end;
$$;
revoke all on function public.update_my_project(uuid, text, text, text, numeric) from public, anon;
grant execute on function public.update_my_project(uuid, text, text, text, numeric) to authenticated;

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
grant execute on function public.delete_my_project(uuid) to authenticated;

create index if not exists projects_public_listing_idx
  on public.projects (status, created_at desc);

alter table public.projects enable row level security;

drop policy if exists "Anyone can view open projects" on public.projects;
create policy "Anyone can view open projects"
  on public.projects for select
  using (status = 'open');

grant select on public.projects to anon, authenticated;
revoke insert on public.projects from anon, authenticated;
revoke update, delete on public.projects from anon, authenticated;

drop policy if exists "Assigned parties can view their project" on public.projects;
create policy "Assigned parties can view their project"
  on public.projects for select to authenticated
  using (
    owner_id = auth.uid()
    or assigned_professional_id = auth.uid()
    or exists (select 1 from public.marketplace_profiles mp where mp.user_id = auth.uid() and mp.role = 'admin')
  );
