-- Test de 20261209100200_porty_eval_samples.sql (Porty agente, F5a + S12):
-- muestras de respuestas con consentimiento. El insert de la app exige la
-- versión y la fecha del consentimiento; solo `chat_consented`; RLS entre dos
-- usuarios; retención de 90 días; las de fondo conservan dueño y vienen
-- enmascaradas.
--
-- Corre contra una base con las migraciones aplicadas (supabase start, o un
-- Postgres con los stubs de auth/vault/roles). Si termina, imprime
-- PORTY_EVAL_SAMPLES_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_eval_samples_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000e5a01', 'eval-a@test.local'),
  ('00000000-0000-0000-0000-0000000e5a02', 'eval-b@test.local');

do $$
begin
  if not (select relrowsecurity from pg_class where oid = 'public.porty_eval_samples'::regclass) then
    raise exception 'porty_eval_samples sin RLS';
  end if;
  if has_table_privilege('authenticated', 'public.porty_eval_samples', 'update')
     or has_table_privilege('anon', 'public.porty_eval_samples', 'select')
     or has_function_privilege('authenticated', 'public.porty_eval_samples_purge()', 'execute') then
    raise exception 'permisos de porty_eval_samples demasiado amplios';
  end if;
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e5a01","role":"authenticated"}';

-- Una muestra consentida completa entra (user_id sale de auth.uid()).
insert into public.porty_eval_samples
  (source, turn_id, language, question, answer, tools, reason, consent_version, consented_at)
values
  ('chat_consented', 'turn-eval-0001', 'es', '¿Qué pasó con mi cartera?', 'Tu cartera subió 2 % esta semana.',
   '[{"name": "get_portfolio", "status": "ok"}]', 'wrong_data', 1, now());

do $$
begin
  if (select user_id from public.porty_eval_samples) <> '00000000-0000-0000-0000-0000000e5a01' then
    raise exception 'user_id tendría que salir de auth.uid()';
  end if;

  -- S12: sin versión o sin fecha de consentimiento, no entra.
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, consented_at)
      values ('chat_consented', 'turn-eval-0002', 'q', 'a', now());
    raise exception 'aceptó una muestra sin consent_version';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, consent_version)
      values ('chat_consented', 'turn-eval-0003', 'q', 'a', 1);
    raise exception 'aceptó una muestra sin consented_at';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer)
      values ('chat_consented', 'turn-eval-0004', 'q', 'a');
    raise exception 'aceptó una muestra consentida sin ningún dato de consentimiento';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, answer, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0005', 'a', 1, now());
    raise exception 'aceptó una muestra sin pregunta';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0006', 'q', 1, now());
    raise exception 'aceptó una muestra sin respuesta';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0007', 'q', 'a', 0, now());
    raise exception 'aceptó consent_version 0';
  exception when check_violation then null;
  end;

  -- Largos y motivos.
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0008', repeat('x', 501), 'a', 1, now());
    raise exception 'aceptó una pregunta de más de 500';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0009', 'q', repeat('x', 2001), 1, now());
    raise exception 'aceptó una respuesta de más de 2000';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, reason, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0010', 'q', 'a', 'me cae mal', 1, now());
    raise exception 'aceptó un motivo fuera de la lista';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, tools, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0011', 'q', 'a', '{"name": "x"}', 1, now());
    raise exception 'aceptó tools que no es un array';
  exception when check_violation then null;
  end;

  -- Reenviar la misma respuesta no duplica la muestra.
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, consent_version, consented_at)
      values ('chat_consented', 'turn-eval-0001', 'q', 'a', 1, now());
    raise exception 'duplicó la muestra del mismo turno';
  exception when unique_violation then null;
  end;

  -- La app no sube muestras de fondo, ni a nombre de otro, ni con nota del juez.
  begin
    insert into public.porty_eval_samples (source, question, answer, masked)
      values ('background', 'q', 'a', true);
    raise exception 'la app subió una muestra de fondo';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.porty_eval_samples (user_id, source, turn_id, question, answer, consent_version, consented_at)
      values ('00000000-0000-0000-0000-0000000e5a02', 'chat_consented', 'turn-eval-0012', 'q', 'a', 1, now());
    raise exception 'A subió una muestra a nombre de B';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.porty_eval_samples (source, turn_id, question, answer, consent_version, consented_at, grade)
      values ('chat_consented', 'turn-eval-0013', 'q', 'a', 1, now(), '{"grounded": true}');
    raise exception 'la app escribió la nota del juez';
  exception when insufficient_privilege then null;
  end;

  -- Sin update.
  begin
    update public.porty_eval_samples set answer = 'otra';
    raise exception 'la app pudo hacer update';
  exception when insufficient_privilege then null;
  end;
end $$;

-- B: no ve ni borra lo de A; sí lo suyo.
reset role;
insert into public.porty_eval_samples (user_id, source, turn_id, question, answer, consent_version, consented_at)
values ('00000000-0000-0000-0000-0000000e5a02', 'chat_consented', 'turn-eval-0001', 'q de B', 'a de B', 1, now());

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e5a02","role":"authenticated"}';
do $$
declare
  n int;
begin
  if (select count(*) from public.porty_eval_samples) <> 1
     or (select question from public.porty_eval_samples) <> 'q de B' then
    raise exception 'B tendría que ver solo su muestra (mismo turn_id que A, sin conflicto)';
  end if;
  delete from public.porty_eval_samples where question <> 'q de B';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'B borró una muestra de A';
  end if;
end $$;
reset role;
do $$
begin
  if (select count(*) from public.porty_eval_samples where user_id = '00000000-0000-0000-0000-0000000e5a01') <> 1 then
    raise exception 'la muestra de A desapareció';
  end if;
end $$;

-- A borra la suya ("Respuestas que mandaste").
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e5a01","role":"authenticated"}';
do $$
begin
  delete from public.porty_eval_samples;
  if exists (select 1 from public.porty_eval_samples) then
    raise exception 'A no pudo borrar su muestra';
  end if;
end $$;
reset role;
do $$
begin
  if (select count(*) from public.porty_eval_samples) <> 1 then
    raise exception 'el borrado de A tocó la muestra de B';
  end if;
end $$;

-- Anon: nada.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
begin
  begin
    perform id from public.porty_eval_samples;
    raise exception 'anon pudo leer porty_eval_samples';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Muestras de fondo (service role): conservan dueño y vienen enmascaradas.
do $$
begin
  begin
    insert into public.porty_eval_samples (user_id, source, question, answer)
      values ('00000000-0000-0000-0000-0000000e5a01', 'background', 'q', 'a');
    raise exception 'aceptó una muestra de fondo sin enmascarar';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_eval_samples (source, question, answer, masked)
      values ('background', 'q', 'a', true);
    raise exception 'aceptó una muestra de fondo sin dueño';
  exception when not_null_violation then null;
  end;
  insert into public.porty_eval_samples (user_id, source, question, answer, masked, grade)
    values ('00000000-0000-0000-0000-0000000e5a01', 'background', 'q', 'a', true, '{"grounded": true}');
end $$;

-- Retención: 90 días.
update public.porty_eval_samples set created_at = now() - interval '91 days' where question = 'q de B';
do $$
begin
  if public.porty_eval_samples_purge() <> 1 then
    raise exception 'el purge tendría que borrar solo la de 91 días';
  end if;
  if exists (select 1 from public.porty_eval_samples where question = 'q de B')
     or not exists (select 1 from public.porty_eval_samples where source = 'background') then
    raise exception 'el purge borró lo que no debía';
  end if;
end $$;

-- Una corrida borrada se lleva sus muestras (FK cascade); borrar el usuario, las suyas.
delete from auth.users where id = '00000000-0000-0000-0000-0000000e5a01';
do $$
begin
  if exists (select 1 from public.porty_eval_samples where user_id = '00000000-0000-0000-0000-0000000e5a01') then
    raise exception 'quedaron muestras del usuario borrado';
  end if;
end $$;

select 'PORTY_EVAL_SAMPLES_DB_TEST_OK' as result;

rollback;
