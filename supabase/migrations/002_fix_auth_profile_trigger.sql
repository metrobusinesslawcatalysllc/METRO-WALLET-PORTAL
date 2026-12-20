-- Validate the schema used by the signup trigger before changing it.
do $$
declare
  expected record;
  actual_type text;
  trigger_exists boolean;
begin
  if to_regclass('public.profiles') is null then
    raise exception 'Required table public.profiles does not exist; apply 001_core_schema.sql first';
  end if;
  if to_regclass('auth.users') is null then
    raise exception 'Required table auth.users does not exist';
  end if;

  for expected in
    select * from (values
      ('id', 'uuid'),
      ('full_name', 'text'),
      ('role', 'text'),
      ('created_at', 'timestamptz')
    ) as required(column_name, expected_type)
  loop
    select c.udt_name into actual_type
    from information_schema.columns c
    where c.table_schema = 'public'
      and c.table_name = 'profiles'
      and c.column_name = expected.column_name;

    if actual_type is null then
      raise exception 'public.profiles is missing required column %', expected.column_name;
    end if;
    if actual_type <> expected.expected_type
       and not (expected.expected_type = 'text' and actual_type = 'varchar') then
      raise exception 'public.profiles.%(type %) has unexpected type; expected %',
        expected.column_name, actual_type, expected.expected_type;
    end if;
  end loop;

  select exists (
    select 1
    from pg_trigger t
    join pg_class r on r.oid = t.tgrelid
    join pg_namespace n on n.oid = r.relnamespace
    where n.nspname = 'auth'
      and r.relname = 'users'
      and t.tgname = 'on_auth_user_created'
      and not t.tgisinternal
  ) into trigger_exists;
  raise notice 'Existing auth.users.on_auth_user_created trigger: %', trigger_exists;
end;
$$;

alter table public.profiles
  add column if not exists manager_id text;

do $$
declare
  actual_type text;
begin
  select c.udt_name into actual_type
  from information_schema.columns c
  where c.table_schema = 'public'
    and c.table_name = 'profiles'
    and c.column_name = 'manager_id';
  if actual_type not in ('text', 'varchar') then
    raise exception 'public.profiles.manager_id has type %, expected text', actual_type;
  end if;

  if not exists (
    select 1 from information_schema.columns c
    where c.table_schema = 'auth' and c.table_name = 'users' and c.column_name = 'id'
  ) or not exists (
    select 1 from information_schema.columns c
    where c.table_schema = 'auth' and c.table_name = 'users' and c.column_name = 'raw_user_meta_data'
  ) then
    raise exception 'auth.users is missing an id or raw_user_meta_data column required by the signup trigger';
  end if;
end;
$$;

-- manager_id is a free-form manager tag.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name, role, manager_id)
  values (
    new.id,
    coalesce(nullif(btrim(new.raw_user_meta_data ->> 'full_name'), ''), 'User'),
    case lower(coalesce(new.raw_user_meta_data ->> 'role', 'trader'))
      when 'investor' then 'investor'
      else 'trader'
    end,
    nullif(btrim(new.raw_user_meta_data ->> 'manager_id'), '')
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();
