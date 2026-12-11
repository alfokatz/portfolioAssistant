-- Test de 20261209100900_porty_heartbeat_dedup.sql (Porty agente, F4b, ola 2):
--   - cambiar la zona horaria no abre ventanas nuevas: una corrida de heartbeat
--     por período (20 h diaria, 6 días semanal), y la ventana legítima del día
--     siguiente / la semana siguiente sí corre
--   - `agent_heartbeat_model_budget`: cuenta corridas de heartbeat con
--     cost_usd > 0 en 7 días contra el cupo del plan (1/2/3), solo service role
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_HEARTBEAT_DEDUP_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_heartbeat_dedup_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000d9002', 'dd-premium@test.local'),
  ('00000000-0000-0000-0000-0000000d9003', 'dd-gold@test.local'),
  ('00000000-0000-0000-0000-0000000d9001', 'dd-free@test.local');
update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d9002';
update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d9003';
update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_heartbeat';
insert into public.porty_agent_settings (user_id, heartbeat_enabled, timezone) values
  ('00000000-0000-0000-0000-0000000d9002', true, 'UTC'),
  ('00000000-0000-0000-0000-0000000d9003', true, 'America/Argentina/Buenos_Aires');

create function pg_temp.close_all() returns void language sql as $$
  update public.porty_runs set status = 'silent', reason = 'no_signal', finished_at = now()
   where kind = 'heartbeat' and status = 'running'
$$;

-- ── Diaria: Gold, miércoles 2026-12-09, 12:00Z. Buenos Aires: ventana 11:30Z. ──
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-09T12:00:00Z')
        where false or true) <> 1 then
    raise exception 'miércoles: esperaba solo la ventana de Gold';
  end if;
end $$;
select pg_temp.close_all();

-- Cambia la zona a UTC (ventana 08:30Z, dentro de las 12 h): sin el tope abriría otra.
update public.porty_agent_settings set timezone = 'UTC' where user_id = '00000000-0000-0000-0000-0000000d9003';
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-09T12:10:00Z')) <> 0 then
    raise exception 'cambiar la zona abrió una segunda corrida diaria';
  end if;
  if (select count(*) from public.porty_runs
       where user_id = '00000000-0000-0000-0000-0000000d9003' and kind = 'heartbeat') <> 1 then
    raise exception 'quedó más de una corrida de Gold';
  end if;
end $$;

-- Ida y vuelta de zona: tampoco.
update public.porty_agent_settings set timezone = 'Asia/Tokyo' where user_id = '00000000-0000-0000-0000-0000000d9003';
update public.porty_agent_settings set timezone = 'America/Argentina/Buenos_Aires' where user_id = '00000000-0000-0000-0000-0000000d9003';
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-09T12:40:00Z')) <> 0 then
    raise exception 'ida y vuelta de zona abrió otra corrida';
  end if;
end $$;

-- El día hábil siguiente (jueves 12:00Z) la ventana legítima sí corre.
do $$
declare r jsonb[];
begin
  select array_agg(x) into r from public.agent_claim_heartbeat(50, 300, '2026-12-10T12:00:00Z') x;
  if coalesce(array_length(r, 1), 0) <> 1 or r[1] ->> 'user_id' <> '00000000-0000-0000-0000-0000000d9003'
     or (r[1] ->> 'due_at')::timestamptz <> '2026-12-10T11:30:00Z' then
    raise exception 'jueves: la ventana legítima no corrió: %', r;
  end if;
end $$;
select pg_temp.close_all();

-- ── Semanal: Premium, lunes 2026-12-14. UTC: ventana 09:00Z. ───────────────
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-14T10:00:00Z')
       x where x ->> 'user_id' = '00000000-0000-0000-0000-0000000d9002') <> 1 then
    raise exception 'lunes: Premium no corrió';
  end if;
end $$;
select pg_temp.close_all();
update public.porty_agent_settings set timezone = 'Europe/Madrid' where user_id = '00000000-0000-0000-0000-0000000d9002';
do $$
begin
  if exists (select 1 from public.agent_claim_heartbeat(50, 300, '2026-12-14T10:30:00Z') x
              where x ->> 'user_id' = '00000000-0000-0000-0000-0000000d9002') then
    raise exception 'cambiar la zona abrió una segunda corrida semanal';
  end if;
  -- Lunes siguiente: corre (7 días > 6).
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-21T10:00:00Z')
       x where x ->> 'user_id' = '00000000-0000-0000-0000-0000000d9002') <> 1 then
    raise exception 'lunes siguiente: Premium no corrió';
  end if;
end $$;

-- ── Cupo semanal de corridas con modelo ─────────────────────────────────────
-- Gold: cupo 3. Corridas sin gasto no cuentan; las de más de 7 días tampoco.
do $$
declare
  u uuid := '00000000-0000-0000-0000-0000000d9003';
  b jsonb;
begin
  delete from public.porty_runs where user_id = u;
  b := public.agent_heartbeat_model_budget(u);
  if (b ->> 'cap')::int <> 3 or (b ->> 'used_7d')::int <> 0 or (b ->> 'ok')::boolean is not true then
    raise exception 'Gold vacío mal: %', b;
  end if;
  insert into public.porty_runs (user_id, kind, source_id, due_at, status, cost_usd)
  values (u, 'heartbeat', u, '2026-12-01T11:30:00Z', 'delivered', 0.001),
         (u, 'heartbeat', u, '2026-12-02T11:30:00Z', 'silent', 0),
         (u, 'heartbeat', u, '2026-12-03T11:30:00Z', 'delivered', 0.001),
         (u, 'heartbeat', u, '2026-12-04T11:30:00Z', 'degraded', 0.002);
  update public.porty_runs set created_at = now() - interval '8 days'
   where user_id = u and due_at = '2026-12-04T11:30:00Z';
  b := public.agent_heartbeat_model_budget(u);
  if (b ->> 'used_7d')::int <> 2 or (b ->> 'ok')::boolean is not true then
    raise exception 'Gold con 2 de 3 mal: %', b;
  end if;
  insert into public.porty_runs (user_id, kind, source_id, due_at, status, cost_usd)
  values (u, 'heartbeat', u, '2026-12-05T11:30:00Z', 'delivered', 0.001);
  b := public.agent_heartbeat_model_budget(u);
  if (b ->> 'used_7d')::int <> 3 or (b ->> 'ok')::boolean is not false then
    raise exception 'Gold con 3 de 3 tenía que estar sin cupo: %', b;
  end if;
  -- Premium (cupo 2) y Free (cupo 1).
  if (public.agent_heartbeat_model_budget('00000000-0000-0000-0000-0000000d9002') ->> 'cap')::int <> 2
     or (public.agent_heartbeat_model_budget('00000000-0000-0000-0000-0000000d9001') ->> 'cap')::int <> 1 then
    raise exception 'cupos por plan mal';
  end if;
end $$;

-- Solo service role.
set local role authenticated;
do $$
begin
  perform public.agent_heartbeat_model_budget('00000000-0000-0000-0000-0000000d9003');
  raise exception 'authenticated pudo llamar agent_heartbeat_model_budget';
exception when insufficient_privilege then null;
end $$;
reset role;

select 'PORTY_HEARTBEAT_DEDUP_DB_TEST_OK' as result;
rollback;
