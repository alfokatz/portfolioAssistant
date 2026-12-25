-- Test de 20261209100800_porty_heartbeat.sql (Porty agente, F4b): heartbeat y
-- "lo que Porty vigila".
--   - RLS y permisos de `porty_watch_items`: cada usuario ve lo suyo, no lee
--     `last_signal`, no edita `params`, no crea ítems `default`
--   - flag `porty_heartbeat` apagado: el alta falla; params validados y
--     normalizados por check_kind; duplicados; tope de 20
--   - siembra de los `default` (idempotente, una sola vez)
--   - claim por plan y ventana (semanal lunes 09:00, diaria 08:30 hábiles, en
--     la zona del usuario), idempotente, saltea ventanas viejas, respeta
--     heartbeat_enabled, plan y flag; reintento con lease vencido
--   - entrega con kind heartbeat (mensaje + push porty_heartbeat) y cierre que
--     anota last_checked_at / last_fired_at / last_signal solo del dueño
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_HEARTBEAT_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_heartbeat_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

-- Este test parte de los interruptores apagados (20261225100000 los prende).
update public.app_config set value = jsonb_set(value, '{percent}', '0')
 where key = 'daily_brief' or key like 'porty\_%';

create function pg_temp.err_of(p_sql text) returns text[] language plpgsql as $$
declare
  v_msg text; v_hint text; v_detail text;
begin
  execute p_sql;
  return null;
exception when others then
  get stacked diagnostics v_msg = message_text, v_hint = pg_exception_hint, v_detail = pg_exception_detail;
  return array[v_msg, v_hint, v_detail, sqlstate];
end;
$$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000d8001', 'hb-free@test.local'),
  ('00000000-0000-0000-0000-0000000d8002', 'hb-premium@test.local'),
  ('00000000-0000-0000-0000-0000000d8003', 'hb-gold@test.local'),
  ('00000000-0000-0000-0000-0000000d8004', 'hb-other@test.local');

update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d8002';
update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id in ('00000000-0000-0000-0000-0000000d8003', '00000000-0000-0000-0000-0000000d8004');

-- ── Flag apagado: el alta falla cerrado ─────────────────────────────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d8003","role":"authenticated"}';
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('plan_drift', '{}', 'user')$q$);
  if e is null or e[1] <> 'porty_heartbeat_disabled' then
    raise exception 'con el flag en 0 %% el alta tenía que fallar: %', e;
  end if;
end $$;
reset role;

update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_heartbeat';

-- ── Alta, validación y normalización ────────────────────────────────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d8003","role":"authenticated"}';
do $$
declare
  e text[];
  r record;
  i int;
begin
  insert into public.porty_watch_items (check_kind, params, source, reason_key, reason_args)
  values ('big_move', '{"ticker": " nvda ", "extra": 1}', 'user', 'user_asked', '{"ticker":"NVDA"}')
  returning user_id, params, enabled, cooldown_days into r;
  if r.params <> '{"ticker": "NVDA", "threshold": 5}'::jsonb then raise exception 'big_move mal normalizado: %', r.params; end if;
  if r.user_id <> '00000000-0000-0000-0000-0000000d8003' or r.enabled is not true or r.cooldown_days <> 7 then
    raise exception 'defaults mal: %', r;
  end if;

  insert into public.porty_watch_items (check_kind, params, source) values ('concentration', '{}', 'porty') returning params into r;
  if r.params <> '{"threshold": 40}'::jsonb then raise exception 'concentration default mal: %', r.params; end if;

  -- Una razón por cada caso inválido.
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('concentration', '{"threshold": 5}', 'user')$q$);
  if e is null or e[1] <> 'porty_watch_invalid' or e[2] <> 'invalid_threshold' then raise exception 'umbral bajo: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('big_move', '{"threshold": "x"}', 'user')$q$);
  if e is null or e[2] <> 'invalid_threshold' then raise exception 'umbral texto: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('topic_move', '{}', 'user')$q$);
  if e is null or e[2] <> 'ticker_required' then raise exception 'topic sin ticker: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('earnings_soon', '{"ticker": "no valido!"}', 'user')$q$);
  if e is null or e[2] <> 'invalid_ticker' then raise exception 'ticker inválido: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('goal_pace', '{}', 'user')$q$);
  if e is null or e[2] <> 'goal_required' then raise exception 'meta faltante: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('goal_pace', '{"goal_id": "00000000-0000-0000-0000-00000000dead"}', 'user')$q$);
  if e is null or e[2] <> 'goal_not_found' then raise exception 'meta inexistente: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('plan_drift', '[]', 'user')$q$);
  if e is null or e[2] <> 'invalid_params' then raise exception 'params no objeto: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('inventado', '{}', 'user')$q$);
  if e is null or e[4] <> '23514' then raise exception 'check_kind inventado: %', e; end if;

  -- Duplicado (mismo check_kind y params normalizados).
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('big_move', '{"ticker": "NVDA", "threshold": 5}', 'user')$q$);
  if e is null or e[4] <> '23505' then raise exception 'duplicado: %', e; end if;

  -- Tope de 20 (ya hay 2).
  for i in 1..18 loop
    insert into public.porty_watch_items (check_kind, params, source)
    values ('topic_move', jsonb_build_object('ticker', 'T' || i), 'user');
  end loop;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('topic_move', '{"ticker": "ZZZ"}', 'user')$q$);
  if e is null or e[1] <> 'porty_watch_limit_reached' or e[3]::jsonb <> '{"limit": 20}'::jsonb then
    raise exception 'el 21 tenía que chocar con el tope: %', e;
  end if;
end $$;
reset role;

-- ── Permisos y RLS ──────────────────────────────────────────────────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d8004","role":"authenticated"}';
do $$
declare e text[]; v_id uuid;
begin
  if (select count(*) from public.porty_watch_items) <> 0 then raise exception 've ítems ajenos'; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (check_kind, params, source) values ('plan_drift', '{}', 'default')$q$);
  if e is null then raise exception 'creó un ítem default'; end if;
  e := pg_temp.err_of($q$insert into public.porty_watch_items (user_id, check_kind, params, source) values ('00000000-0000-0000-0000-0000000d8003', 'plan_drift', '{}', 'user')$q$);
  if e is null then raise exception 'insertó para otro usuario'; end if;
  e := pg_temp.err_of($q$select last_signal from public.porty_watch_items$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'leyó last_signal: %', e; end if;
  e := pg_temp.err_of($q$select * from public.porty_watch_items$q$);
  if e is null then raise exception 'select * tenía que fallar por columnas internas'; end if;

  insert into public.porty_watch_items (check_kind, params, source) values ('plan_drift', '{}', 'user') returning id into v_id;
  e := pg_temp.err_of(format($q$update public.porty_watch_items set params = '{"x":1}' where id = %L$q$, v_id));
  if e is null or e[1] not like '%permission denied%' then raise exception 'editó params: %', e; end if;
  e := pg_temp.err_of(format($q$update public.porty_watch_items set last_signal = 'x' where id = %L$q$, v_id));
  if e is null or e[1] not like '%permission denied%' then raise exception 'editó last_signal: %', e; end if;
  update public.porty_watch_items set enabled = false, cooldown_days = 3 where id = v_id;
  if (select cooldown_days from public.porty_watch_items where id = v_id) <> 3 then raise exception 'no editó cooldown'; end if;
  e := pg_temp.err_of(format($q$update public.porty_watch_items set cooldown_days = 31 where id = %L$q$, v_id));
  if e is null then raise exception 'cooldown fuera de rango'; end if;
  delete from public.porty_watch_items where id = v_id;
end $$;
reset role;

-- El ítem del usuario 8003 no se tocó desde 8004.
do $$
begin
  if (select count(*) from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000d8003') <> 20 then
    raise exception 'otro usuario alteró ítems ajenos';
  end if;
end $$;

-- ── Siembra ─────────────────────────────────────────────────────────────────
set local request.jwt.claims = '{}';   -- el resto corre como servicio (sin usuario)
insert into public.user_goals (id, user_id, label, target_amount, target_date, plan)
values ('00000000-0000-0000-0000-00000d8000a1', '00000000-0000-0000-0000-0000000d8002', 'Casa', 50000, current_date + 400, '{}'),
       ('00000000-0000-0000-0000-00000d8000a2', '00000000-0000-0000-0000-0000000d8002', 'Archivada', 1000, current_date + 400, '{}');
update public.user_goals set status = 'archived' where id = '00000000-0000-0000-0000-00000d8000a2';
insert into public.allocation_plans (user_id, targets, drift_threshold)
values ('00000000-0000-0000-0000-0000000d8002', '{"AAPL": 60, "MSFT": 40}', 5);
insert into public.price_alerts (user_id, symbol, condition, target)
values ('00000000-0000-0000-0000-0000000d8002', 'AAPL', 'above', 300);

do $$
declare n int;
begin
  n := public.porty_watch_seed('00000000-0000-0000-0000-0000000d8002');
  if n <> 5 then raise exception 'siembra: esperaba 5 (concentración, big_move, 1 meta, plan, alertas) y fueron %', n; end if;
  if public.porty_watch_seed('00000000-0000-0000-0000-0000000d8002') <> 0 then raise exception 'la siembra no es idempotente'; end if;
  if (select count(*) from public.porty_watch_items
      where user_id = '00000000-0000-0000-0000-0000000d8002' and source = 'default'
        and check_kind in ('concentration', 'big_move', 'goal_pace', 'plan_drift', 'alert_near')) <> 5 then
    raise exception 'ítems sembrados mal';
  end if;
  if exists (select 1 from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000d8002'
             and check_kind = 'goal_pace' and params ->> 'goal_id' = '00000000-0000-0000-0000-00000d8000a2') then
    raise exception 'sembró una meta archivada';
  end if;
  delete from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000d8002';
end $$;

-- El 8003 tiene 20 ítems (el tope): la siembra no puede trabar el claim.
delete from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000d8003' and check_kind = 'concentration';
insert into public.porty_watch_items (user_id, check_kind, params, source)
  values ('00000000-0000-0000-0000-0000000d8003', 'topic_move', '{"ticker":"FULL"}', 'user');

create function pg_temp.close_all() returns void language sql as $$
  update public.porty_runs set status = 'silent', reason = 'no_signal', finished_at = now()
   where kind = 'heartbeat' and status = 'running'
$$;

-- ── Claim ───────────────────────────────────────────────────────────────────
insert into public.porty_agent_settings (user_id, heartbeat_enabled, timezone) values
  ('00000000-0000-0000-0000-0000000d8001', true, 'UTC'),
  ('00000000-0000-0000-0000-0000000d8002', true, 'UTC'),
  ('00000000-0000-0000-0000-0000000d8003', true, 'America/Argentina/Buenos_Aires'),
  ('00000000-0000-0000-0000-0000000d8004', false, 'UTC');

-- 2026-12-09 es miércoles. Gold (Buenos Aires, UTC-3), 12:00Z = 09:00 local:
-- ventana 08:30 local = 11:30Z. Free no tiene heartbeat; el 8004 no lo prendió;
-- Premium es semanal (hoy no es lunes).
do $$
declare r jsonb[];
begin
  select array_agg(x) into r from public.agent_claim_heartbeat(50, 300, '2026-12-09T12:00:00Z') x;
  if coalesce(array_length(r, 1), 0) <> 1 then raise exception 'miércoles: esperaba 1 ítem y llegaron %', r; end if;
  if r[1] ->> 'user_id' <> '00000000-0000-0000-0000-0000000d8003' or r[1] ->> 'kind' <> 'heartbeat'
     or r[1] ->> 'tier' <> 'gold' or r[1] ->> 'cadence' <> 'daily' or (r[1] ->> 'attempt')::int <> 1
     or r[1] ->> 'timezone' <> 'America/Argentina/Buenos_Aires' or r[1] ->> 'locale' <> 'es'
     or (r[1] ->> 'proactive_push')::boolean is not false or (r[1] ->> 'due_at')::timestamptz <> '2026-12-09T11:30:00Z' then
    raise exception 'ítem del claim mal: %', r[1];
  end if;
  perform set_config('test.run1', r[1] ->> 'run_id', true);
  -- Idempotente: la misma ventana no se reclama dos veces.
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-09T12:05:00Z')) <> 0 then
    raise exception 'la misma ventana se reclamó dos veces';
  end if;
  -- Primera vez: se sembró (concentración).
  if not exists (select 1 from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000d8003' and source = 'default') then
    raise exception 'no sembró en la primera corrida';
  end if;
end $$;

-- Una ventana que no se alcanzó en 12 h se saltea (la corrida anterior ya cerró).
select public.agent_finish_run(current_setting('test.run1')::uuid, '{"status":"silent","reason":"no_signal"}'::jsonb);
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-09T23:45:00Z')) <> 0 then
    raise exception 'reclamó una ventana de más de 12 h';
  end if;
  -- Sábado 10:00Z: la última ventana hábil fue el viernes (más de 12 h).
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-12T15:00:00Z')) <> 0 then
    raise exception 'corrió en fin de semana';
  end if;
end $$;

-- Lunes 2026-12-14 09:30Z: Premium (semanal, UTC) y Gold (diaria; local 06:30,
-- todavía antes de las 08:30 locales = 11:30Z, así que no).
do $$
declare r jsonb[];
begin
  select array_agg(x) into r from public.agent_claim_heartbeat(50, 300, '2026-12-14T09:30:00Z') x;
  if coalesce(array_length(r, 1), 0) <> 1 or r[1] ->> 'user_id' <> '00000000-0000-0000-0000-0000000d8002'
     or r[1] ->> 'cadence' <> 'weekly' or (r[1] ->> 'due_at')::timestamptz <> '2026-12-14T09:00:00Z' then
    raise exception 'lunes: esperaba solo a Premium con ventana 09:00Z: %', r;
  end if;
  perform pg_temp.close_all();
  -- Martes: Premium ya no tiene ventana vigente.
  if exists (select 1 from public.agent_claim_heartbeat(50, 300, '2026-12-15T09:30:00Z') x
             where x ->> 'user_id' = '00000000-0000-0000-0000-0000000d8002') then
    raise exception 'Premium corrió un martes';
  end if;
  -- La siembra es solo la primera vez: lo que el usuario borró no vuelve.
  perform pg_temp.close_all();
  delete from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000d8003' and source = 'default';
  perform * from public.agent_claim_heartbeat(50, 300, '2026-12-15T12:00:00Z');
  if exists (select 1 from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000d8003' and source = 'default') then
    raise exception 'volvió a sembrar';
  end if;
end $$;

-- Flag apagado y heartbeat desactivado: no reclama.
select pg_temp.close_all();
update public.app_config set value = '{"percent": 0, "users": []}' where key = 'porty_heartbeat';
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-16T12:00:00Z')) <> 0 then
    raise exception 'reclamó con el flag apagado';
  end if;
end $$;
update public.app_config set value = '{"percent": 0, "users": ["00000000-0000-0000-0000-0000000d8003"]}' where key = 'porty_heartbeat';
update public.porty_agent_settings set heartbeat_enabled = false where user_id = '00000000-0000-0000-0000-0000000d8003';
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-16T12:00:00Z')) <> 0 then
    raise exception 'reclamó con heartbeat_enabled en false';
  end if;
end $$;
update public.porty_agent_settings set heartbeat_enabled = true where user_id = '00000000-0000-0000-0000-0000000d8003';
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-16T12:00:00Z')) <> 1 then
    raise exception 'el flag por usuario no habilitó';
  end if;
end $$;
-- Baja de plan: sin cadencia, no reclama.
select pg_temp.close_all();
update public.user_subscriptions set tier = 'free' where user_id = '00000000-0000-0000-0000-0000000d8003';
do $$
begin
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-17T12:00:00Z')) <> 0 then
    raise exception 'Free reclamó heartbeat';
  end if;
end $$;
update public.user_subscriptions set tier = 'gold' where user_id = '00000000-0000-0000-0000-0000000d8003';

select pg_temp.close_all();
-- Reintento: la corrida del 18 queda `running`; vencido el lease y la espera
-- (300 s + 300 s) vuelve con attempt 2 y la misma corrida.
do $$
declare r jsonb[]; v_run uuid;
begin
  select array_agg(x) into r from public.agent_claim_heartbeat(50, 300, '2026-12-18T12:00:00Z') x;
  v_run := (r[1] ->> 'run_id')::uuid;
  if (select count(*) from public.agent_claim_heartbeat(50, 300, '2026-12-18T12:06:00Z')) <> 0 then
    raise exception 'reintentó antes de tiempo';
  end if;
  select array_agg(x) into r from public.agent_claim_heartbeat(50, 300, '2026-12-18T12:11:00Z') x;
  if coalesce(array_length(r, 1), 0) <> 1 or (r[1] ->> 'run_id')::uuid <> v_run or (r[1] ->> 'attempt')::int <> 2 then
    raise exception 'el reintento no devolvió la misma corrida: %', r;
  end if;
  perform set_config('test.run2', v_run::text, true);
end $$;

update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_heartbeat';

-- ── Entrega y cierre ────────────────────────────────────────────────────────
do $$
declare
  v_run uuid := current_setting('test.run2')::uuid;
  v_item uuid;
  v_other uuid;
  v_res jsonb;
  v_msg public.porty_messages;
  v_ob public.notification_outbox;
begin
  insert into public.porty_watch_items (user_id, check_kind, params, source)
  values ('00000000-0000-0000-0000-0000000d8003', 'big_move', '{"ticker":"AMD"}', 'default') returning id into v_item;
  -- Un ítem de otro usuario (lo sembró su primera corrida).
  select id into v_other from public.porty_watch_items
   where user_id = '00000000-0000-0000-0000-0000000d8002' and check_kind = 'plan_drift';

  v_res := public.agent_deliver(v_run,
    '{"title":"Tu AMD, hoy","body":"Tu AMD subió 6,1 % hoy.","facts":[{"id":"f1"}],"language":"es","question_key":"q_see_what_happened","question":"x"}'::jsonb,
    '{"title":"Tu AMD, hoy","body":"Tu AMD subió 6,1 % hoy.","lang":"es","template":"heartbeat","facts":[],"tickers":["AMD"]}'::jsonb);
  if (v_res ->> 'push_enqueued')::boolean is not true then raise exception 'no encoló el push: %', v_res; end if;
  select * into v_msg from public.porty_messages where run_id = v_run;
  if v_msg.kind <> 'heartbeat' or v_msg.schedule_id is not null or v_msg.user_id <> '00000000-0000-0000-0000-0000000d8003' then
    raise exception 'mensaje mal: %', v_msg;
  end if;
  select * into v_ob from public.notification_outbox where dedupe_key = 'porty:' || v_run::text;
  if v_ob.kind <> 'porty_heartbeat' or v_ob.data ->> 'message_id' <> v_msg.id::text then raise exception 'outbox mal: %', v_ob; end if;
  -- Idempotente.
  v_res := public.agent_deliver(v_run, '{"title":"x","body":"y"}'::jsonb, '{"title":"x"}'::jsonb);
  if (v_res ->> 'push_enqueued')::boolean is not false or (select count(*) from public.porty_messages where run_id = v_run) <> 1 then
    raise exception 'la entrega no es idempotente';
  end if;

  perform public.agent_run_spend(v_run, 'gpt-x', 100, 10, 20, 0.0012);
  if (select cost_usd from public.porty_runs where id = v_run) <> 0.0012 then raise exception 'el gasto no se anotó en el heartbeat'; end if;

  -- Cierra: marca revisado el propio y el ajeno (no tiene que tocar al ajeno).
  perform public.agent_finish_run(v_run, jsonb_build_object(
    'status', 'delivered', 'looked_at', '{"items": 2}'::jsonb,
    'watch', jsonb_build_object('checked', jsonb_build_array(v_item, v_other),
                                'fired', jsonb_build_object('id', v_item, 'signal', 'big_move:AMD:2026-12-18:up'))));
  if (select status from public.porty_runs where id = v_run) <> 'delivered' then raise exception 'no cerró'; end if;
  if (select last_checked_at is null or last_fired_at is null or last_signal <> 'big_move:AMD:2026-12-18:up'
      from public.porty_watch_items where id = v_item) then
    raise exception 'no anotó el ítem que avisó';
  end if;
  if (select last_checked_at is not null or last_fired_at is not null from public.porty_watch_items where id = v_other) then
    raise exception 'tocó un ítem de otro usuario';
  end if;
  -- Cerrar dos veces no hace nada.
  perform public.agent_finish_run(v_run, '{"status":"failed"}'::jsonb);
  if (select status from public.porty_runs where id = v_run) <> 'delivered' then raise exception 'reabrió la corrida'; end if;
end $$;

select pg_temp.close_all();
-- Silenciosa: sin mensaje; un heartbeat no toca pedidos agendados.
do $$
declare r jsonb[]; v_run uuid;
begin
  -- Lunes: también corre Premium; se toma la corrida del Gold.
  select array_agg(x) into r from public.agent_claim_heartbeat(50, 300, '2026-12-21T12:00:00Z') x
    where x ->> 'user_id' = '00000000-0000-0000-0000-0000000d8003';
  v_run := (r[1] ->> 'run_id')::uuid;
  -- Un `fired` con el id de un ítem de otro usuario no lo toca.
  perform public.agent_finish_run(v_run, jsonb_build_object('status', 'silent', 'reason', 'no_signal',
    'watch', jsonb_build_object('fired', jsonb_build_object('id', (select id from public.porty_watch_items
      where user_id = '00000000-0000-0000-0000-0000000d8002' and check_kind = 'plan_drift'), 'signal', 'x'))));
  if (select status || '/' || reason from public.porty_runs where id = v_run) <> 'silent/no_signal' then raise exception 'silent mal'; end if;
  if (select last_signal is not null from public.porty_watch_items
      where user_id = '00000000-0000-0000-0000-0000000d8002' and check_kind = 'plan_drift') then
    raise exception 'un fired ajeno anotó un ítem de otro usuario';
  end if;
  if exists (select 1 from public.porty_messages where run_id = v_run) then raise exception 'una corrida silenciosa dejó mensaje'; end if;
end $$;

-- ── Permisos de las funciones ───────────────────────────────────────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d8003","role":"authenticated"}';
do $$
declare e text[]; f text;
begin
  foreach f in array array[
    $q$select public.agent_claim_heartbeat()$q$,
    $q$select public.porty_watch_seed('00000000-0000-0000-0000-0000000d8003')$q$,
    $q$select public.agent_heartbeat_context('00000000-0000-0000-0000-0000000d8003')$q$,
    $q$select public._porty_heartbeat_cron_on()$q$] loop
    e := pg_temp.err_of(f);
    if e is null or e[1] not like '%permission denied%' then raise exception 'authenticated ejecutó %: %', f, e; end if;
  end loop;
end $$;
reset role;

-- Contexto de evaluación (solo del usuario pedido).
do $$
declare c jsonb;
begin
  c := public.agent_heartbeat_context('00000000-0000-0000-0000-0000000d8002');
  if jsonb_array_length(c -> 'goals') <> 1 or jsonb_array_length(c -> 'alerts') <> 1
     or jsonb_array_length(c -> 'items') <> 5 or c -> 'plan' is null or c -> 'holdings' is null then
    raise exception 'contexto mal: %', c;
  end if;
  if (c -> 'alerts' -> 0 ->> 'symbol') <> 'AAPL' then raise exception 'alertas mal'; end if;
end $$;

select 'PORTY_HEARTBEAT_DB_TEST_OK' as result;
rollback;
