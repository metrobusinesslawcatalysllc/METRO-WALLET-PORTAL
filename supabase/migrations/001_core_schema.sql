-- 001_core_schema.sql
-- Core multi-tenant brokerage schema + Row Level Security (RLS)

-- 1. Profiles (extends Supabase auth.users)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text unique not null,
  full_name text not null,
  role text not null check (role in ('super_master', 'broker_owner', 'admin_manager', 'sub_admin', 'trader', 'investor')),
  owner_id uuid references public.profiles(id) on delete set null,
  balance numeric(18, 2) not null default 10000.00,
  status text not null default 'active' check (status in ('active', 'suspended', 'pending')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2. Management Services / Management Supporter Services Messages
create table if not exists public.support_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id text not null,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  sender_name text not null,
  sender_role text not null,
  body text not null,
  attachment_url text,
  created_at timestamptz not null default now()
);

-- 3. Auto-create profile on signup
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, role)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email, '@', 1)),
    coalesce(new.raw_user_meta_data->>'role', 'trader')
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- 4. Row Level Security
alter table public.profiles enable row level security;
alter table public.support_messages enable row level security;

-- Profiles: users read/update their own profile; owners/admins read all
create policy "Users can view own profile"
  on public.profiles for select
  using (auth.uid() = id);

create policy "Staff can view managed profiles"
  on public.profiles for select
  using (
    exists (
      select 1 from public.profiles p
      where p.id = auth.uid()
      and p.role in ('super_master', 'broker_owner', 'admin_manager', 'sub_admin')
    )
  );

create policy "Users can update own profile"
  on public.profiles for update
  using (auth.uid() = id);

-- Support messages: sender and staff can read/insert
create policy "Users can read own thread messages"
  on public.support_messages for select
  using (
    sender_id = auth.uid()
    or exists (
      select 1 from public.profiles p
      where p.id = auth.uid()
      and p.role in ('super_master', 'broker_owner', 'admin_manager', 'sub_admin')
    )
  );

create policy "Authenticated users can send messages"
  on public.support_messages for insert
  with check (auth.uid() = sender_id);
