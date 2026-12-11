-- Test de 20261209100700_porty_agenda_plan_cap.sql: el tope de pedidos activos
-- por plan se vuelve a controlar al reclamar (baja de plan o trial cancelado).
--   - un usuario que bajó a Free con 3 activos: el claim deja solo el más
--     antiguo activo y pausa los más nuevos con status_reason = 'plan'
--   - los pausados no corren y no tienen próxima ejecución
--   - usuarios dentro de su tope, y de otros usuarios, no se tocan
--   - reanudar un pausado por plan sigue chocando con el tope
--   - agent_claim_event aplica el mismo tope
--   - la función interna no la ejecuta la app
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_AGENDA_PLAN_CAP_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_agenda_plan_cap_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

create function pg_temp.err_of(p_sql text) returns text[] language plpgsql as $$
declare
  v_msg text; v_hint text; v_detail text;
begin
  execute p_sql;
  return null;
exception when others then
  get stacked diagnostics v_msg = message_text, v_hint = pg_exception_hint, v_detail = pg_exception_detail;
  return array[v_msg, v_hint, v_detail];
end;
$$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000d7001', 'cap-trial@test.local'),
  ('00000000-0000-0000-0000-0000000d7002', 'cap-prem@test.local'),
  ('00000000-0000-0000-0000-0000000d7003', 'cap-event@test.local');

update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d7001';
update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d7002';
update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d7003';

update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_followups';

-- El usuario 7001 (Gold) arma 3 pedidos con antigüedad distinta; el 7002
-- (Premium) tiene 3, dentro de su tope.
insert into public.porty_schedules (id, user_id, template, title, cadence, local_time, timezone, language, params, created_at)
values
  ('00000000-0000-0000-0000-00000d700a01', '00000000-0000-0000-0000-0000000d7001', 'reminder', 'Vieja',  'daily', '09:00', 'UTC', 'es', '{}', now() - interval '30 days'),
  ('00000000-0000-0000-0000-00000d700a02', '00000000-0000-0000-0000-0000000d7001', 'reminder', 'Media',  'daily', '09:00', 'UTC', 'es', '{}', now() - interval '20 days'),
  ('00000000-0000-0000-0000-00000d700a03', '00000000-0000-0000-0000-0000000d7001', 'reminder', 'Nueva',  'daily', '09:00', 'UTC', 'es', '{}', now() - interval '10 days'),
  ('00000000-0000-0000-0000-00000d700b01', '00000000-0000-0000-0000-0000000d7002', 'reminder', 'Prem 1', 'daily', '09:00', 'UTC', 'es', '{}', now() - interval '3 days'),
  ('00000000-0000-0000-0000-00000d700b02', '00000000-0000-0000-0000-0000000d7002', 'reminder', 'Prem 2', 'daily', '09:00', 'UTC', 'es', '{}', now() - interval '2 days'),
  ('00000000-0000-0000-0000-00000d700b03', '00000000-0000-0000-0000-0000000d7002', 'reminder', 'Prem 3', 'daily', '09:00', 'UTC', 'es', '{}', now() - interval '1 days');
update public.porty_schedules set next_run_at = now() - interval '5 minutes'
 where user_id in ('00000000-0000-0000-0000-0000000d7001', '00000000-0000-0000-0000-0000000d7002');

-- Con el plan vigente (Gold, tope 30) el claim toma los 3 de cada uno.
do $$
declare
  v_n int;
begin
  -- Cancelación del trial: vuelve a Free (tope 1).
  update public.user_subscriptions set tier = 'free' where user_id = '00000000-0000-0000-0000-0000000d7001';
  select count(*) into v_n from public.agent_claim_due(50, 300) x
    where x ->> 'user_id' = '00000000-0000-0000-0000-0000000d7001';
  if v_n <> 1 then raise exception 'Free con 3 activos: tenía que correr solo 1 y corrieron %', v_n; end if;
end $$;

do $$
declare
  v_s public.porty_schedules;
begin
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d700a01';
  if v_s.status <> 'active' or v_s.status_reason is not null then
    raise exception 'el más antiguo tiene que seguir activo: % / %', v_s.status, v_s.status_reason;
  end if;
  if not exists (select 1 from public.porty_runs where source_id = v_s.id and kind = 'followup') then
    raise exception 'el pedido que sigue activo no se reclamó';
  end if;

  for v_s in select * from public.porty_schedules
    where id in ('00000000-0000-0000-0000-00000d700a02', '00000000-0000-0000-0000-00000d700a03') loop
    if v_s.status <> 'paused' or v_s.status_reason <> 'plan' or v_s.next_run_at is not null then
      raise exception 'el pedido % tenía que quedar pausado por plan sin próxima ejecución: % / % / %',
        v_s.title, v_s.status, v_s.status_reason, v_s.next_run_at;
    end if;
    if exists (select 1 from public.porty_runs where source_id = v_s.id) then
      raise exception 'el pedido pausado % corrió', v_s.title;
    end if;
  end loop;

  -- Premium con 3 (tope 10): nada se pausa y los 3 corren.
  if (select count(*) from public.porty_schedules
      where user_id = '00000000-0000-0000-0000-0000000d7002' and status = 'active') <> 3 then
    raise exception 'un usuario dentro de su tope perdió pedidos';
  end if;
  if (select count(*) from public.porty_runs
      where user_id = '00000000-0000-0000-0000-0000000d7002' and kind = 'followup') <> 3 then
    raise exception 'los 3 pedidos de Premium tenían que correr';
  end if;
end $$;

-- Un segundo claim no pausa ni corre nada más (idempotente).
do $$
begin
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'segundo claim corrió algo'; end if;
  if (select count(*) from public.porty_schedules
      where user_id = '00000000-0000-0000-0000-0000000d7001' and status = 'active') <> 1 then
    raise exception 'quedó más de 1 activo en Free';
  end if;
end $$;

-- Reanudar uno pausado por plan sigue chocando con el tope de Free.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d7001","role":"authenticated"}';
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.porty_schedule_set_status('00000000-0000-0000-0000-00000d700a02', 'resume')$q$);
  if e is null or e[1] <> 'porty_schedule_limit_reached' then
    raise exception 'reanudar sobre el tope tenía que fallar: %', e;
  end if;
end $$;
reset role;

-- Si vuelve a subir de plan, reanudar anda (lo decide el usuario, no el claim).
update public.user_subscriptions set tier = 'gold' where user_id = '00000000-0000-0000-0000-0000000d7001';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d7001","role":"authenticated"}';
select public.porty_schedule_set_status('00000000-0000-0000-0000-00000d700a02', 'resume');
reset role;
do $$
begin
  if (select status from public.porty_schedules where id = '00000000-0000-0000-0000-00000d700a02') <> 'active' then
    raise exception 'no se pudo reanudar con el plan alto';
  end if;
end $$;

-- ── on_event: agent_claim_event aplica el mismo tope ────────────────────────
insert into public.porty_schedules (id, user_id, template, title, cadence, event, params, timezone, language, created_at)
values
  ('00000000-0000-0000-0000-00000d700c01', '00000000-0000-0000-0000-0000000d7003', 'reminder', 'Vieja', 'daily', null, '{}', 'UTC', 'es', now() - interval '20 days'),
  ('00000000-0000-0000-0000-00000d700c02', '00000000-0000-0000-0000-0000000d7003', 'earnings_recap', 'Resultados', 'on_event', 'earnings_release',
    '{"tickers": ["NVDA"], "goal_id": null}', 'UTC', 'es', now() - interval '10 days');
update public.user_subscriptions set tier = 'free' where user_id = '00000000-0000-0000-0000-0000000d7003';
do $$
begin
  if public.agent_claim_event('00000000-0000-0000-0000-00000d700c02', current_date, 300) is not null then
    raise exception 'un on_event sobre el tope no tenía que correr';
  end if;
  if (select status || '/' || status_reason from public.porty_schedules where id = '00000000-0000-0000-0000-00000d700c02') <> 'paused/plan' then
    raise exception 'el on_event más nuevo tenía que quedar pausado por plan';
  end if;
  if (select status from public.porty_schedules where id = '00000000-0000-0000-0000-00000d700c01') <> 'active' then
    raise exception 'el más antiguo (daily) tenía que seguir activo';
  end if;
end $$;

-- ── Permisos ────────────────────────────────────────────────────────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d7001","role":"authenticated"}';
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public._porty_enforce_plan_cap('00000000-0000-0000-0000-0000000d7001')$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'authenticated ejecutó la función interna: %', e; end if;
end $$;
reset role;

select 'PORTY_AGENDA_PLAN_CAP_DB_TEST_OK' as result;
rollback;
