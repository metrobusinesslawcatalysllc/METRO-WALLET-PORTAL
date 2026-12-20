-- Read-only inspection for auth.users -> public.profiles signup failures.
select
  c.column_name,
  c.data_type,
  c.udt_name,
  c.is_nullable,
  c.column_default
from information_schema.columns c
where c.table_schema = 'public'
  and c.table_name = 'profiles'
order by c.ordinal_position;

select
  c.column_name,
  c.data_type,
  c.udt_name,
  c.is_nullable
from information_schema.columns c
where c.table_schema = 'auth'
  and c.table_name = 'users'
  and c.column_name in ('id', 'raw_user_meta_data')
order by c.ordinal_position;

select
  t.tgname as trigger_name,
  t.tgenabled as enabled_state,
  pg_get_triggerdef(t.oid) as trigger_definition,
  pn.nspname as function_schema,
  p.proname as function_name,
  pg_get_functiondef(p.oid) as function_definition
from pg_trigger t
join pg_class r on r.oid = t.tgrelid
join pg_namespace rn on rn.oid = r.relnamespace
join pg_proc p on p.oid = t.tgfoid
join pg_namespace pn on pn.oid = p.pronamespace
where rn.nspname = 'auth'
  and r.relname = 'users'
  and not t.tgisinternal
order by t.tgname;

select
  conname as constraint_name,
  contype as constraint_type,
  pg_get_constraintdef(oid) as definition
from pg_constraint
where conrelid = to_regclass('public.profiles')
order by conname;
