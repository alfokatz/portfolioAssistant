-- Test de 20261227100000_porty_ai_consent.sql: el permiso de OpenAI arranca en
-- "no", lo escribe solo su dueño y `agent_budget_status` lo informa.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_ai_consent_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000ca001', 'consent-a@test.local'),
  ('00000000-0000-0000-0000-0000000ca002', 'consent-b@test.local');

create function pg_temp.consent(p_user uuid) returns boolean language sql as
$$ select (public.agent_budget_status(p_user) ->> 'ai_consent')::boolean $$;

do $$
begin
  if pg_temp.consent('00000000-0000-0000-0000-0000000ca001') is not false then
    raise exception 'sin fila tiene que ser false';
  end if;
  insert into public.porty_agent_settings (user_id) values ('00000000-0000-0000-0000-0000000ca001');
  if pg_temp.consent('00000000-0000-0000-0000-0000000ca001') is not false then
    raise exception 'sin decidir tiene que ser false';
  end if;
end $$;

-- La app: cada usuario la suya.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000ca001","role":"authenticated"}';
insert into public.porty_agent_settings (user_id, ai_consent, language)
  values ('00000000-0000-0000-0000-0000000ca001', true, 'en')
  on conflict (user_id) do update set ai_consent = excluded.ai_consent, language = excluded.language;
do $$
begin
  begin
    update public.porty_agent_settings set language = 'pt'
      where user_id = '00000000-0000-0000-0000-0000000ca001';
    raise exception 'aceptó un idioma que no existe';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_agent_settings (user_id, ai_consent)
      values ('00000000-0000-0000-0000-0000000ca002', true);
    raise exception 'dio permiso por otro usuario';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

do $$
begin
  if pg_temp.consent('00000000-0000-0000-0000-0000000ca001') is not true then
    raise exception 'el permiso dado no se informa';
  end if;
  if pg_temp.consent('00000000-0000-0000-0000-0000000ca002') is not false then
    raise exception 'el permiso de uno vale para otro';
  end if;
  update public.porty_agent_settings set ai_consent = false
    where user_id = '00000000-0000-0000-0000-0000000ca001';
  if pg_temp.consent('00000000-0000-0000-0000-0000000ca001') is not false then
    raise exception 'sacarlo no tiene efecto';
  end if;
end $$;

select 'PORTY_AI_CONSENT_DB_TEST_OK' as result;

rollback;
