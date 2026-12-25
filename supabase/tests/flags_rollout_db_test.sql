-- Test de 20261225100000_all_flags_on.sql,
-- 20261225110000_porty_lean_prompt_off.sql y
-- 20261225220000_porty_chat_storage_flags_off.sql: todo prendido salvo
-- `porty_lean_prompt` y lo que guarda o reutiliza charlas, sin perder las
-- demás claves de cada interruptor, y las evals pagas siguen apagadas.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/flags_rollout_db_test.sql

begin;

do $$
declare v text;
begin
  select string_agg(key, ', ') into v from public.app_config
   where value ? 'percent' and value -> 'percent' <>
         case when key in ('porty_lean_prompt', 'porty_answer_feedback',
                           'porty_dreaming', 'porty_episodes')
              then '0'::jsonb else '100'::jsonb end;
  if v is not null then raise exception 'interruptores con un porcentaje inesperado: %', v; end if;

  if (select value -> 'enabled' from public.app_config where key = 'push') <> 'true'::jsonb then
    raise exception 'push apagado';
  end if;
  if exists (select 1 from public.app_config
              where key in ('porty_answer_feedback', 'porty_dreaming', 'porty_episodes')
                and not value ? 'users') then
    raise exception 'un interruptor de charlas perdió la lista users';
  end if;
  if not (select value ?& array['users', 'pieces', 'courtesy_days', 'courtesy_since']
            from public.app_config where key = 'daily_brief') then
    raise exception 'daily_brief perdió claves';
  end if;
  if (select (value ->> 'evals')::boolean from public.porty_agent_config where key = 'guard') then
    raise exception 'las evals pagas no se prenden con los interruptores';
  end if;
end $$;

select 'FLAGS_ROLLOUT_DB_TEST_OK' as resultado;

rollback;
