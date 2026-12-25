-- Test de 20261225100000_all_flags_on.sql: todo prendido, sin perder las demás
-- claves de cada interruptor, y las evals pagas siguen apagadas.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/all_flags_on_db_test.sql

begin;

do $$
declare v text;
begin
  select string_agg(key, ', ') into v from public.app_config
   where value ? 'percent' and value -> 'percent' <> '100'::jsonb;
  if v is not null then raise exception 'interruptores sin prender: %', v; end if;

  if (select value -> 'enabled' from public.app_config where key = 'push') <> 'true'::jsonb then
    raise exception 'push apagado';
  end if;
  if not (select value ?& array['users', 'pieces', 'courtesy_days', 'courtesy_since']
            from public.app_config where key = 'daily_brief') then
    raise exception 'daily_brief perdió claves';
  end if;
  if (select (value ->> 'evals')::boolean from public.porty_agent_config where key = 'guard') then
    raise exception 'las evals pagas no se prenden con los interruptores';
  end if;
end $$;

select 'ALL_FLAGS_ON_DB_TEST_OK' as resultado;

rollback;
