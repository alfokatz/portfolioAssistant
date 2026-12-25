-- Test de 20261209100600_porty_agenda.sql (Porty agente, F4a): pedidos
-- agendados y bandeja de mensajes.
--   - RLS y permisos: cada usuario ve lo suyo; la app no escribe `porty_schedules`
--     (solo RPC) ni lee `run_id` de los mensajes
--   - RPC de alta con errores tipados: flag apagado, tope por plan, plan,
--     validaciones (una por razón)
--   - recurrencias: semanal, mensual, único, cambio de horario (primavera y
--     otoño), siempre estrictamente creciente
--   - claim idempotente, lease vencido, espera exponencial, 3 intentos, saltear
--     recurrentes muy atrasadas, flag y pausa
--   - entrega atómica e idempotente (mensaje + push), cierre de corrida, 3 fallas
--     seguidas, pausa por plan, gasto del modelo
--   - bandeja: marcar, descartar, vencidos, borrar
--   - agent_user_facts, eventos (SEC), retención y cron
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_AGENDA_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_agenda_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

-- Este test parte de los interruptores apagados (20261225100000 los prende).
update public.app_config set value = jsonb_set(value, '{percent}', '0')
 where key = 'daily_brief' or key like 'porty\_%';

-- Ejecuta [p_sql] y devuelve {message, hint, detail} del error, o null si no falló.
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
  ('00000000-0000-0000-0000-0000000d6001', 'ag-free@test.local'),
  ('00000000-0000-0000-0000-0000000d6002', 'ag-premium@test.local'),
  ('00000000-0000-0000-0000-0000000d6003', 'ag-gold@test.local'),
  ('00000000-0000-0000-0000-0000000d6004', 'ag-other@test.local');

update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d6002';
update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000d6003';

-- ── Flag apagado: el alta falla cerrado ─────────────────────────────────────

select set_config('test.free', '00000000-0000-0000-0000-0000000d6001', true);
select set_config('test.prem', '00000000-0000-0000-0000-0000000d6002', true);
select set_config('test.gold', '00000000-0000-0000-0000-0000000d6003', true);
select set_config('test.other', '00000000-0000-0000-0000-0000000d6004', true);

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6001","role":"authenticated"}';
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.porty_schedule_create('{"template":"reminder","title":"x","cadence":"daily","timezone":"America/Argentina/Buenos_Aires"}')$q$);
  if e is null or e[1] <> 'porty_followups_disabled' then
    raise exception 'con el flag en 0 %% el alta tiene que fallar con porty_followups_disabled: %', e;
  end if;
end $$;
reset role;

-- Prende el flag para todos desde acá.
update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_followups';

-- ── Alta feliz, normalización y permisos de la tabla ────────────────────────

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6001","role":"authenticated"}';
do $$
declare
  s public.porty_schedules;
  e text[];
begin
  s := public.porty_schedule_create(jsonb_build_object(
    'template', 'weekly_recap', 'title', '  Cómo cerró mi semana  ', 'note', 'Resumen de los lunes',
    'tickers', jsonb_build_array(' nvda ', 'NVDA', 'meli'), 'cadence', 'weekly', 'weekday', 1,
    'local_time', '09:00', 'language', 'es', 'timezone', 'America/Argentina/Buenos_Aires'));
  if s.title <> 'Cómo cerró mi semana' then raise exception 'título sin recortar: [%]', s.title; end if;
  if s.params <> '{"tickers": ["NVDA", "MELI"], "goal_id": null}'::jsonb then
    raise exception 'tickers sin normalizar: %', s.params;
  end if;
  if s.status <> 'active' or s.run_count <> 0 or s.user_id <> current_setting('test.free')::uuid then
    raise exception 'fila inicial mal: %', to_jsonb(s);
  end if;
  if s.next_run_at is null or s.next_run_at <= now() or s.next_run_at > now() + interval '8 days' then
    raise exception 'next_run_at fuera de rango: %', s.next_run_at;
  end if;
  -- Lunes 09:00 en Buenos Aires = 12:00 UTC.
  if extract(dow from s.next_run_at at time zone 'America/Argentina/Buenos_Aires') <> 1
     or (s.next_run_at at time zone 'America/Argentina/Buenos_Aires')::time <> '09:00' then
    raise exception 'la próxima ejecución no es lunes 09:00 local: %', s.next_run_at;
  end if;
  perform set_config('test.free_sched', s.id::text, true);

  -- La app no escribe la tabla (ni insert ni update): solo RPC.
  e := pg_temp.err_of($q$insert into public.porty_schedules (template, title, cadence, timezone)
                         values ('reminder', 'x', 'daily', 'UTC')$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'insert directo permitido: %', e; end if;
  e := pg_temp.err_of($q$update public.porty_schedules set status = 'done'$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'update directo permitido: %', e; end if;
end $$;
reset role;

-- ── Tope por plan (Free 1): reanudar y crear respetan el tope ──────────────

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6001","role":"authenticated"}';
do $$
declare
  e text[];
  s public.porty_schedules;
begin
  e := pg_temp.err_of($q$select public.porty_schedule_create('{"template":"reminder","title":"otro","cadence":"daily","timezone":"UTC"}')$q$);
  if e is null or e[1] <> 'porty_schedule_limit_reached' or e[3]::jsonb <> '{"limit": 1}'::jsonb then
    raise exception 'el segundo pedido de Free tiene que chocar con el tope (1): %', e;
  end if;
  -- Pausar el primero libera el cupo.
  s := public.porty_schedule_set_status(current_setting('test.free_sched')::uuid, 'pause');
  if s.status <> 'paused' or s.status_reason <> 'user' or s.next_run_at is not null then
    raise exception 'pausa mal: %', to_jsonb(s);
  end if;
  s := public.porty_schedule_create('{"template":"reminder","title":"Cargar el aporte","cadence":"daily","timezone":"UTC"}');
  perform set_config('test.free_rem', s.id::text, true);
  -- Reanudar el pausado ahora supera el tope.
  e := pg_temp.err_of(format($q$select public.porty_schedule_set_status(%L, 'resume')$q$, current_setting('test.free_sched')));
  if e is null or e[1] <> 'porty_schedule_limit_reached' then
    raise exception 'reanudar sobre el tope tiene que fallar: %', e;
  end if;
  -- Cancelar el recordatorio libera, y se puede reanudar el otro.
  s := public.porty_schedule_set_status(current_setting('test.free_rem')::uuid, 'cancel');
  if s.status <> 'cancelled' then raise exception 'cancelar: %', to_jsonb(s); end if;
  s := public.porty_schedule_set_status(current_setting('test.free_sched')::uuid, 'resume');
  if s.status <> 'active' or s.next_run_at is null or s.status_reason is not null then
    raise exception 'reanudar mal: %', to_jsonb(s);
  end if;
  -- Un cancelado no vuelve ni se cancela dos veces.
  e := pg_temp.err_of(format($q$select public.porty_schedule_set_status(%L, 'resume')$q$, current_setting('test.free_rem')));
  if e is null or e[1] <> 'porty_schedule_invalid' or e[2] <> 'invalid_status' then raise exception 'resume de cancelado: %', e; end if;
  e := pg_temp.err_of(format($q$select public.porty_schedule_set_status(%L, 'cancel')$q$, current_setting('test.free_rem')));
  if e is null or e[2] <> 'invalid_status' then raise exception 'cancel doble: %', e; end if;
  e := pg_temp.err_of(format($q$select public.porty_schedule_set_status(%L, 'borrar')$q$, current_setting('test.free_rem')));
  if e is null or e[2] <> 'invalid_action' then raise exception 'acción inválida: %', e; end if;
end $$;
reset role;

-- Topes por plan: Premium 10 y Gold 30 (los de plan_limits).
do $$
begin
  if (select array_agg(agent_schedules order by tier) from public.plan_limits
      where tier in ('free', 'gold', 'premium')) <> array[1, 30, 10] then
    raise exception 'topes de pedidos activos mal';
  end if;
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6002","role":"authenticated"}';
do $$
declare
  e text[];
  i int;
begin
  for i in 1..10 loop
    perform public.porty_schedule_create(jsonb_build_object(
      'template', 'reminder', 'title', 'r' || i, 'cadence', 'daily', 'timezone', 'UTC'));
  end loop;
  e := pg_temp.err_of($q$select public.porty_schedule_create('{"template":"reminder","title":"r11","cadence":"daily","timezone":"UTC"}')$q$);
  if e is null or e[1] <> 'porty_schedule_limit_reached' or e[3]::jsonb <> '{"limit": 10}'::jsonb then
    raise exception 'Premium: el 11 tiene que chocar con 10: %', e;
  end if;
end $$;
reset role;

-- ── Plan por plantilla ──────────────────────────────────────────────────────

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6004","role":"authenticated"}';
do $$
declare e text[];
begin
  -- otro (Free): ticker_check pide Premium.
  e := pg_temp.err_of($q$select public.porty_schedule_create('{"template":"ticker_check","title":"x","tickers":["NVDA"],"cadence":"daily","timezone":"UTC"}')$q$);
  if e is null or e[1] <> 'porty_schedule_plan_locked' or e[3]::jsonb <> '{"required_plan": "premium"}'::jsonb then
    raise exception 'ticker_check en Free: %', e;
  end if;
end $$;
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6002","role":"authenticated"}';
do $$
declare e text[];
begin
  -- Premium: earnings_recap pide Gold.
  e := pg_temp.err_of($q$select public.porty_schedule_create('{"template":"earnings_recap","title":"x","tickers":["NVDA"],"cadence":"on_event","event":"earnings_release","timezone":"UTC"}')$q$);
  if e is null or e[1] <> 'porty_schedule_plan_locked' or e[3]::jsonb <> '{"required_plan": "gold"}'::jsonb then
    raise exception 'earnings_recap en Premium: %', e;
  end if;
end $$;
reset role;

-- ── Validaciones: una razón por caso ────────────────────────────────────────

insert into public.user_goals (id, user_id, label, target_amount, target_date, plan)
values ('00000000-0000-0000-0000-00000d600a01', '00000000-0000-0000-0000-0000000d6003', 'Casa', 10000, current_date + 400, '{}'),
       ('00000000-0000-0000-0000-00000d600a02', '00000000-0000-0000-0000-0000000d6004', 'Ajena', 5000, current_date + 400, '{}');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6003","role":"authenticated"}';
do $$
declare
  c record;
  e text[];
  base constant jsonb := '{"template":"reminder","title":"ok","cadence":"daily","timezone":"UTC"}';
begin
  for c in
    select * from (values
      ('invalid_template', base || '{"template":"magia"}'),
      ('invalid_template', base || '{"template":null}'),
      ('invalid_cadence', base || '{"cadence":"hourly"}'),
      ('title_required', base || '{"title":"   "}'),
      ('title_required', base - 'title'),
      ('title_too_long', base || jsonb_build_object('title', repeat('a', 81))),
      ('note_too_long', base || jsonb_build_object('note', repeat('a', 281))),
      ('invalid_time', base || '{"local_time":"25:00"}'),
      ('invalid_time', base || '{"local_time":"nueve"}'),
      ('invalid_time', base || '{"local_time":"09:00:30"}'),
      ('invalid_weekday', base || '{"cadence":"weekly","weekday":7}'),
      ('invalid_weekday', base || '{"cadence":"weekly","weekday":"lunes"}'),
      ('invalid_monthday', base || '{"cadence":"monthly","monthday":29}'),
      ('invalid_cadence_fields', base || '{"cadence":"weekly"}'),
      ('invalid_cadence_fields', base || '{"weekday":1}'),
      ('invalid_cadence_fields', base || '{"cadence":"monthly"}'),
      ('invalid_cadence_fields', base || '{"cadence":"once"}'),
      ('invalid_cadence_fields', base || '{"run_on":"2099-01-01"}'),
      ('invalid_cadence_fields', base || '{"cadence":"on_event"}'),
      ('invalid_cadence_fields', base || '{"event":"earnings_release"}'),
      ('invalid_event', base || '{"cadence":"on_event","event":"ipo"}'),
      ('invalid_cadence_fields', base || '{"template":"earnings_recap","tickers":["NVDA"]}'),
      ('invalid_cadence_fields', base || '{"cadence":"on_event","event":"earnings_release"}'),
      ('past_date', base || jsonb_build_object('cadence', 'once', 'run_on', (current_date - 1)::text)),
      ('past_date', base || '{"cadence":"once","run_on":"no-fecha"}'),
      ('ticker_required', base || '{"template":"ticker_check"}'),
      ('ticker_required', base || '{"template":"ticker_check","tickers":[]}'),
      ('too_many_tickers', base || '{"template":"ticker_check","tickers":["A","B","C","D","E","F"]}'),
      ('invalid_ticker', base || '{"template":"ticker_check","tickers":["BAD TICKER!"]}'),
      ('invalid_ticker', base || '{"template":"ticker_check","tickers":[1]}'),
      ('too_many_tickers', base || '{"template":"earnings_recap","cadence":"on_event","event":"earnings_release","tickers":["A","B"]}'),
      ('ticker_required', base || '{"template":"earnings_recap","cadence":"on_event","event":"earnings_release"}'),
      ('goal_required', base || '{"template":"goal_check"}'),
      ('goal_not_found', base || '{"template":"goal_check","goal_id":"00000000-0000-0000-0000-00000d600a02"}'),
      ('goal_not_found', base || '{"template":"goal_check","goal_id":"00000000-0000-0000-0000-00000d600aff"}'),
      ('invalid_params', base || '{"template":"goal_check","goal_id":"no-uuid"}'),
      ('invalid_params', base || '{"goal_id":"00000000-0000-0000-0000-00000d600a01"}'),
      ('invalid_timezone', base || '{"timezone":"Marte/Olympus"}'),
      ('invalid_timezone', base - 'timezone')
    ) t(reason, p)
  loop
    e := pg_temp.err_of(format('select public.porty_schedule_create(%L::jsonb)', c.p));
    if e is null or e[1] <> 'porty_schedule_invalid' or e[2] is distinct from c.reason then
      raise exception 'caso %: esperaba invalid/% y llegó %', c.p, c.reason, e;
    end if;
  end loop;
end $$;

-- Altas válidas de Gold: único futuro, mensual, evento y meta propia.
do $$
declare s public.porty_schedules;
begin
  s := public.porty_schedule_create(jsonb_build_object(
    'template', 'reminder', 'title', 'Único', 'cadence', 'once', 'run_on', (current_date + 3)::text,
    'local_time', '10:30', 'timezone', 'UTC'));
  if s.next_run_at is distinct from ((current_date + 3)::text || ' 10:30:00+00')::timestamptz then
    raise exception 'único: next_run_at %', s.next_run_at;
  end if;
  s := public.porty_schedule_create('{"template":"plan_check","title":"Plan","cadence":"monthly","monthday":15,"timezone":"UTC"}');
  if extract(day from s.next_run_at) <> 15 then raise exception 'mensual: %', s.next_run_at; end if;
  s := public.porty_schedule_create('{"template":"earnings_recap","title":"NVDA resultados","tickers":["nvda"],"cadence":"on_event","event":"earnings_release","timezone":"UTC"}');
  if s.next_run_at is not null or s.params -> 'tickers' <> '["NVDA"]'::jsonb then raise exception 'evento: %', to_jsonb(s); end if;
  perform set_config('test.gold_event', s.id::text, true);
  s := public.porty_schedule_create('{"template":"goal_check","title":"Mi meta","goal_id":"00000000-0000-0000-0000-00000d600a01","cadence":"weekly","weekday":0,"timezone":"UTC"}');
  if s.params ->> 'goal_id' <> '00000000-0000-0000-0000-00000d600a01' then raise exception 'meta: %', s.params; end if;
  perform set_config('test.gold_goal', s.id::text, true);

  -- Editar: la hora y el título; recalcula; con campos de otra cadencia, no.
  s := public.porty_schedule_update(current_setting('test.gold_goal')::uuid, '{"title":"Mi meta nueva","local_time":"18:15","weekday":3}');
  if s.title <> 'Mi meta nueva' or s.local_time <> '18:15' or s.weekday <> 3
     or extract(dow from s.next_run_at) <> 3 or (s.next_run_at at time zone 'UTC')::time <> '18:15' then
    raise exception 'update mal: %', to_jsonb(s);
  end if;
  if (pg_temp.err_of(format($q$select public.porty_schedule_update(%L, '{"monthday":3}')$q$, current_setting('test.gold_goal'))))[2]
       is distinct from 'invalid_cadence_fields' then
    raise exception 'update con campo de otra cadencia';
  end if;
  if (pg_temp.err_of(format($q$select public.porty_schedule_update(%L, '{"title":"x"}')$q$, gen_random_uuid())))[1]
       is distinct from 'porty_schedule_not_found' then
    raise exception 'update de un id inexistente';
  end if;
end $$;
reset role;

-- ── RLS entre usuarios ──────────────────────────────────────────────────────

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6004","role":"authenticated"}';
do $$
declare e text[];
begin
  if exists (select 1 from public.porty_schedules where user_id <> current_setting('test.other')::uuid) then
    raise exception 'RLS: un usuario ve pedidos ajenos';
  end if;
  -- Operar el pedido de otro: no existe para vos.
  e := pg_temp.err_of(format($q$select public.porty_schedule_set_status(%L, 'cancel')$q$, current_setting('test.free_sched')));
  if e is null or e[1] <> 'porty_schedule_not_found' then raise exception 'cancel ajeno: %', e; end if;
  e := pg_temp.err_of(format($q$select public.porty_schedule_update(%L, '{"title":"hack"}')$q$, current_setting('test.free_sched')));
  if e is null or e[1] <> 'porty_schedule_not_found' then raise exception 'update ajeno: %', e; end if;
  delete from public.porty_schedules where id = current_setting('test.free_sched')::uuid;
end $$;
reset role;
do $$
begin
  if not exists (select 1 from public.porty_schedules where id = current_setting('test.free_sched')::uuid) then
    raise exception 'RLS: un usuario borró un pedido ajeno';
  end if;
end $$;

-- Borrar lo propio sí se puede.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6001","role":"authenticated"}';
delete from public.porty_schedules where id = current_setting('test.free_rem')::uuid;
reset role;
do $$
begin
  if exists (select 1 from public.porty_schedules where id = current_setting('test.free_rem')::uuid) then
    raise exception 'el dueño no pudo borrar su pedido';
  end if;
end $$;

-- anon no entra a nada.
set local role anon;
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.porty_schedule_create('{}')$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'anon creó un pedido: %', e; end if;
  e := pg_temp.err_of($q$select count(*) from public.porty_schedules$q$);
  if e is null then raise exception 'anon leyó porty_schedules'; end if;
  e := pg_temp.err_of($q$select count(*) from public.porty_inbox$q$);
  if e is null then raise exception 'anon leyó la bandeja'; end if;
end $$;
reset role;

-- ── Recurrencias (cambio de horario incluido) ───────────────────────────────

-- Filas de prueba con la zona y la hora que cada caso necesita (se crean con el
-- servidor: el trigger calcula next_run_at con now(), acá se prueba _porty_next_run).
insert into public.porty_schedules (id, user_id, template, title, cadence, weekday, monthday, local_time, run_on, timezone)
values
  ('00000000-0000-0000-0000-00000d600b01', '00000000-0000-0000-0000-0000000d6003', 'reminder', 'NY 02:30 diario', 'daily', null, null, '02:30', null, 'America/New_York'),
  ('00000000-0000-0000-0000-00000d600b02', '00000000-0000-0000-0000-0000000d6003', 'reminder', 'NY 01:30 diario', 'daily', null, null, '01:30', null, 'America/New_York'),
  ('00000000-0000-0000-0000-00000d600b03', '00000000-0000-0000-0000-0000000d6003', 'reminder', 'NY domingo 09:00', 'weekly', 0, null, '09:00', null, 'America/New_York'),
  ('00000000-0000-0000-0000-00000d600b04', '00000000-0000-0000-0000-0000000d6003', 'reminder', 'BA día 28', 'monthly', null, 28, '09:00', null, 'America/Argentina/Buenos_Aires'),
  ('00000000-0000-0000-0000-00000d600b05', '00000000-0000-0000-0000-0000000d6003', 'reminder', 'Sidney 09:00', 'daily', null, null, '09:00', null, 'Australia/Sydney');

do $$
declare
  v_s public.porty_schedules;
  v_t timestamptz;
  v_prev timestamptz;
  v_n int;
begin
  -- Primavera (NY, 8/3/2026): 02:30 no existe ese día. Se corre una vez por día, nunca dos.
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600b01';
  v_prev := '2026-03-06 07:30:00+00';
  for v_n in 1..10 loop
    v_t := public._porty_next_run(v_s, v_prev);
    if v_t <= v_prev then raise exception 'primavera: no crece (% <= %)', v_t, v_prev; end if;
    if v_t - v_prev > interval '25 hours' or v_t - v_prev < interval '22 hours' then
      raise exception 'primavera: salto raro % -> %', v_prev, v_t;
    end if;
    v_prev := v_t;
  end loop;

  -- Otoño (NY, 1/11/2026): 01:30 ocurre dos veces. Un solo disparo por día.
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600b02';
  v_prev := '2026-10-30 05:30:00+00';
  for v_n in 1..6 loop
    v_t := public._porty_next_run(v_s, v_prev);
    if v_t <= v_prev then raise exception 'otoño: no crece (% <= %)', v_t, v_prev; end if;
    if v_t - v_prev > interval '26 hours' or v_t - v_prev < interval '22 hours' then
      raise exception 'otoño: salto raro % -> %', v_prev, v_t;
    end if;
    v_prev := v_t;
  end loop;
  -- Después de disparar en la hora repetida, no vuelve a disparar ese mismo día.
  v_t := public._porty_next_run(v_s, '2026-11-01 06:30:00+00');   -- ya disparó (01:30 EST)
  if v_t < '2026-11-02 06:00:00+00' then raise exception 'otoño: doble disparo %', v_t; end if;

  -- Un año de ejecuciones diarias en NY: siempre a la misma hora de pared, creciente.
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600b03';
  v_prev := '2026-01-01 00:00:00+00';
  for v_n in 1..60 loop
    v_t := public._porty_next_run(v_s, v_prev);
    if v_t <= v_prev or extract(dow from v_t at time zone 'America/New_York') <> 0
       or (v_t at time zone 'America/New_York')::time <> '09:00' then
      raise exception 'semanal NY: % (después de %)', v_t, v_prev;
    end if;
    v_prev := v_t;
  end loop;

  -- Mensual día 28: febrero tiene 28; el 28 de cada mes en hora local.
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600b04';
  v_t := public._porty_next_run(v_s, '2026-01-28 13:00:00+00');   -- justo después de las 09:00 locales del 28
  if (v_t at time zone 'America/Argentina/Buenos_Aires')::date <> '2026-02-28' then raise exception 'mensual: %', v_t; end if;
  v_t := public._porty_next_run(v_s, '2026-02-28 13:00:00+00');
  if (v_t at time zone 'America/Argentina/Buenos_Aires')::date <> '2026-03-28' then raise exception 'mensual marzo: %', v_t; end if;

  -- Hemisferio sur: Sidney con horario de verano en octubre.
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600b05';
  v_prev := '2026-09-30 00:00:00+00';
  for v_n in 1..10 loop
    v_t := public._porty_next_run(v_s, v_prev);
    if v_t <= v_prev or (v_t at time zone 'Australia/Sydney')::time <> '09:00' then
      raise exception 'Sidney: % después de %', v_t, v_prev;
    end if;
    v_prev := v_t;
  end loop;

  -- Único: la fecha elegida si falta; después, nada. on_event nunca.
  v_s.cadence := 'once'; v_s.run_on := '2026-12-24'; v_s.local_time := '10:00'; v_s.timezone := 'UTC';
  if public._porty_next_run(v_s, '2026-12-01 00:00:00+00') <> '2026-12-24 10:00:00+00' then raise exception 'único'; end if;
  if public._porty_next_run(v_s, '2026-12-24 10:00:00+00') is not null then raise exception 'único pasado'; end if;
  v_s.cadence := 'on_event';
  if public._porty_next_run(v_s, '2026-12-01 00:00:00+00') is not null then raise exception 'on_event con fecha'; end if;
end $$;
delete from public.porty_schedules where id::text like '00000000-0000-0000-0000-00000d600b0%';

-- ── Claim del runner ────────────────────────────────────────────────────────

-- Limpia lo anterior y arma casos controlados (usuario Gold; el flag está en 100 %).
delete from public.porty_schedules where user_id = '00000000-0000-0000-0000-0000000d6003';
insert into public.porty_schedules (id, user_id, template, title, cadence, local_time, run_on, timezone, language, params)
values
  ('00000000-0000-0000-0000-00000d600c01', '00000000-0000-0000-0000-0000000d6003', 'reminder', 'Diario', 'daily', '09:00', null, 'UTC', 'es', '{}'),
  ('00000000-0000-0000-0000-00000d600c02', '00000000-0000-0000-0000-0000000d6003', 'reminder', 'Único', 'once', '09:00', current_date + 1, 'UTC', 'en', '{}');
-- Los dejamos vencidos (el trigger solo calcula al crear/editar).
update public.porty_schedules set next_run_at = now() - interval '10 minutes'
 where id in ('00000000-0000-0000-0000-00000d600c01', '00000000-0000-0000-0000-00000d600c02');

do $$
declare
  r jsonb[];
  v_item jsonb;
  v_run public.porty_runs;
  v_s public.porty_schedules;
begin
  select array_agg(x order by x ->> 'title') into r from public.agent_claim_due(50, 300) x;
  if coalesce(array_length(r, 1), 0) <> 2 then raise exception 'claim: esperaba 2 y llegaron %', r; end if;
  v_item := r[1];   -- 'Diario' (orden por título)
  if v_item ->> 'title' <> 'Diario' or v_item ->> 'kind' <> 'followup' or (v_item ->> 'attempt')::int <> 1
     or v_item ->> 'tier' <> 'gold' or v_item ->> 'timezone' <> 'UTC' or v_item ->> 'locale' <> 'es'
     or v_item ->> 'template' <> 'reminder' or (v_item ->> 'show_amounts')::boolean is not false
     or v_item ->> 'schedule_id' <> '00000000-0000-0000-0000-00000d600c01'
     or v_item ->> 'user_id' <> '00000000-0000-0000-0000-0000000d6003' then
    raise exception 'ítem del claim mal: %', v_item;
  end if;
  select * into v_run from public.porty_runs where id = (v_item ->> 'run_id')::uuid;
  if v_run.status <> 'running' or v_run.attempts <> 1 or v_run.kind <> 'followup' or v_run.locked_until <= now() then
    raise exception 'corrida mal: %', to_jsonb(v_run);
  end if;
  perform set_config('test.run_daily', v_item ->> 'run_id', true);

  -- Avanzó solo: el diario a mañana, el único quedó sin próxima fecha.
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c01';
  if v_s.next_run_at <= now() or v_s.next_run_at > now() + interval '25 hours' then
    raise exception 'diario no avanzó: %', v_s.next_run_at;
  end if;
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c02';
  if v_s.next_run_at is not null or v_s.status <> 'active' then raise exception 'único: %', to_jsonb(v_s); end if;

  -- Segunda llamada: nada nuevo (idempotente).
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'claim repetido'; end if;

  -- Si la misma ocurrencia se vuelve a vencer (reloj atrasado), la clave única
  -- evita una segunda corrida, y el pedido igual avanza.
  update public.porty_schedules set next_run_at = (select due_at from public.porty_runs where id = v_run.id)
   where id = '00000000-0000-0000-0000-00000d600c01';
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'misma ocurrencia, dos corridas'; end if;
  if (select count(*) from public.porty_runs where source_id = '00000000-0000-0000-0000-00000d600c01') <> 1 then
    raise exception 'duplicó la corrida';
  end if;
  if (select next_run_at from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c01') <= now() then
    raise exception 'no avanzó tras el conflicto';
  end if;
end $$;

-- Lease: con el lease vigente nadie más la toma; vencido pero sin esperar el
-- backoff tampoco; pasado el backoff se reintenta (intento 2, luego 3).
do $$
declare
  r jsonb[];
  v_id uuid := current_setting('test.run_daily')::uuid;
begin
  update public.porty_runs set locked_until = now() - interval '1 minute' where id = v_id;
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'backoff: se reintentó antes de tiempo'; end if;
  update public.porty_runs set locked_until = now() - interval '6 minutes' where id = v_id;
  select array_agg(x) into r from public.agent_claim_due(50, 300) x;
  if coalesce(array_length(r, 1), 0) <> 1 or (r[1] ->> 'attempt')::int <> 2 or r[1] ->> 'run_id' <> v_id::text then
    raise exception 'reintento 2: %', r;
  end if;
  -- Intento 3 espera lease × 3 = 15 min.
  update public.porty_runs set locked_until = now() - interval '10 minutes' where id = v_id;
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'backoff exponencial no espera'; end if;
  update public.porty_runs set locked_until = now() - interval '16 minutes' where id = v_id;
  select array_agg(x) into r from public.agent_claim_due(50, 300) x;
  if (r[1] ->> 'attempt')::int <> 3 then raise exception 'reintento 3: %', r; end if;
  -- Agotada: la próxima vez falla la corrida y cuenta una falla en el pedido.
  update public.porty_runs set locked_until = now() - interval '1 hour' where id = v_id;
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'una corrida agotada se reintentó'; end if;
  if (select status || '/' || reason from public.porty_runs where id = v_id) <> 'failed/error' then
    raise exception 'corrida agotada: %', (select to_jsonb(r2) from public.porty_runs r2 where id = v_id);
  end if;
  if (select consecutive_failures from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c01') <> 1 then
    raise exception 'la corrida agotada no contó como falla';
  end if;
end $$;

-- Atrasos: una recurrente con más de 24 h se saltea; una única corre igual.
update public.porty_schedules set next_run_at = now() - interval '30 hours'
 where id = '00000000-0000-0000-0000-00000d600c01';
update public.porty_schedules set status = 'active', next_run_at = now() - interval '30 hours'
 where id = '00000000-0000-0000-0000-00000d600c02';
do $$
declare r jsonb[];
begin
  select array_agg(x) into r from public.agent_claim_due(50, 300) x;
  if coalesce(array_length(r, 1), 0) <> 1 or r[1] ->> 'schedule_id' <> '00000000-0000-0000-0000-00000d600c02' then
    raise exception 'atrasos: tendría que correr solo la única: %', r;
  end if;
  if not exists (select 1 from public.porty_runs where source_id = '00000000-0000-0000-0000-00000d600c01'
                 and status = 'skipped' and reason = 'stale' and visible = false) then
    raise exception 'la recurrente atrasada no quedó como skipped/stale';
  end if;
  if (select next_run_at from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c01') <= now() then
    raise exception 'la recurrente atrasada no avanzó';
  end if;
end $$;

-- Pausado, flag apagado para el usuario y p_limit: no se reclama.
update public.porty_schedules set next_run_at = now() - interval '1 minute'
 where id = '00000000-0000-0000-0000-00000d600c01';
update public.porty_schedules set status = 'paused' where id = '00000000-0000-0000-0000-00000d600c01';
do $$
begin
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'se reclamó un pedido pausado'; end if;
end $$;
update public.porty_schedules set status = 'active' where id = '00000000-0000-0000-0000-00000d600c01';
update public.porty_schedules set next_run_at = now() - interval '1 minute' where id = '00000000-0000-0000-0000-00000d600c01';
update public.app_config set value = '{"percent": 0, "users": []}' where key = 'porty_followups';
do $$
begin
  if (select count(*) from public.agent_claim_due(50, 300)) <> 0 then raise exception 'se reclamó con el flag apagado'; end if;
end $$;
update public.app_config set value = '{"percent": 0, "users": ["00000000-0000-0000-0000-0000000d6003"]}' where key = 'porty_followups';
do $$
begin
  if (select count(*) from public.agent_claim_due(50, 300)) <> 1 then raise exception 'el flag por usuario no habilitó'; end if;
end $$;
update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_followups';

-- ── Entrega, cierre y fallas ────────────────────────────────────────────────

-- Corridas de prueba: una por caso.
do $$
declare
  v_run uuid;
  v_d jsonb;
  v_d2 jsonb;
  v_msg uuid;
  v_s public.porty_schedules;
begin
  insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
  values ('00000000-0000-0000-0000-0000000d6003', 'followup', '00000000-0000-0000-0000-00000d600c01', now() - interval '3 days', 'running', 1, now() + interval '5 minutes')
  returning id into v_run;
  perform set_config('test.run_ok', v_run::text, true);

  v_d := public.agent_deliver(v_run,
    '{"title":"Tu recordatorio","body":"Me pediste que te recuerde: Diario","detail":"nota","language":"es","facts":[]}',
    '{"title":"Tu recordatorio","body":"Me pediste que te recuerde: Diario","lang":"es","template":"reminder","facts":[],"tickers":[]}');
  if (v_d ->> 'push_enqueued')::boolean is not true then raise exception 'no encoló el push: %', v_d; end if;
  v_msg := (v_d ->> 'message_id')::uuid;
  if not exists (select 1 from public.porty_messages where id = v_msg and run_id = v_run and kind = 'followup'
                 and schedule_id = '00000000-0000-0000-0000-00000d600c01' and detail = 'nota'
                 and user_id = '00000000-0000-0000-0000-0000000d6003') then
    raise exception 'mensaje mal';
  end if;
  if not exists (select 1 from public.notification_outbox
                 where kind = 'porty_followup' and dedupe_key = 'porty:' || v_run
                   and data ->> 'message_id' = v_msg::text and data ->> 'run_id' = v_run::text
                   and data ->> 'template' = 'reminder' and data ->> 'lang' = 'es' and status = 'pending') then
    raise exception 'push mal: %', (select to_jsonb(o) from public.notification_outbox o where dedupe_key = 'porty:' || v_run);
  end if;
  if (select message_id from public.porty_runs where id = v_run) <> v_msg then raise exception 'la corrida no apunta al mensaje'; end if;

  -- Entregar de nuevo (reintento): mismo mensaje, sin duplicar ni encolar otro push.
  v_d2 := public.agent_deliver(v_run, '{"title":"otro","body":"otro","language":"es"}', '{"title":"x","body":"y","lang":"es"}');
  if (v_d2 ->> 'message_id')::uuid <> v_msg or (v_d2 ->> 'push_enqueued')::boolean then raise exception 'entrega no idempotente: %', v_d2; end if;
  if (select count(*) from public.porty_messages where run_id = v_run) <> 1
     or (select count(*) from public.notification_outbox where dedupe_key = 'porty:' || v_run) <> 1 then
    raise exception 'duplicó mensaje o push';
  end if;

  -- Sin push: solo bandeja.
  insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
  values ('00000000-0000-0000-0000-0000000d6003', 'followup', '00000000-0000-0000-0000-00000d600c01', now() - interval '4 days', 'running', 1, now() + interval '5 minutes')
  returning id into v_run;
  v_d := public.agent_deliver(v_run, '{"title":"t","body":"b","language":"en","question_key":"q_see_details","question":"Want to see the details?","facts":[{"id":"f1","value":1}]}');
  if (v_d ->> 'push_enqueued')::boolean or exists (select 1 from public.notification_outbox where dedupe_key = 'porty:' || v_run) then
    raise exception 'sin push pedido, no tiene que encolar';
  end if;

  -- Corrida inexistente o mensaje inválido.
  if (pg_temp.err_of(format($q$select public.agent_deliver(%L, '{"title":"t","body":"b"}')$q$, gen_random_uuid())))[1] <> 'run_not_found' then
    raise exception 'run_not_found';
  end if;
  if (pg_temp.err_of(format($q$select public.agent_deliver(%L, '[]')$q$, v_run)))[1] <> 'invalid_message' then raise exception 'invalid_message'; end if;

  -- Gasto del modelo: se acumula en la corrida.
  perform public.agent_run_spend(v_run, 'gpt-6-luna', 1000, 200, 100, 0.0004);
  perform public.agent_run_spend(v_run, 'gpt-6-luna', 500, 0, 50, 0.0002);
  if (select (prompt_tokens, cached_tokens, completion_tokens, cost_usd, model) from public.porty_runs where id = v_run)::text
     <> '(1500,200,150,0.000600,gpt-6-luna)' then
    raise exception 'gasto mal: %', (select to_jsonb(r2) from public.porty_runs r2 where id = v_run);
  end if;
end $$;

-- Cierre: contadores del pedido, idempotente; la única pasa a done.
do $$
declare
  v_run uuid := current_setting('test.run_ok')::uuid;
  v_s public.porty_schedules;
begin
  perform public.agent_finish_run(v_run, '{"status":"delivered","looked_at":{"facts":2},"outcome":{"push":true}}');
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c01';
  if v_s.run_count <> 1 or v_s.consecutive_failures <> 0 or v_s.last_run_at is null then
    raise exception 'contadores tras el cierre: %', to_jsonb(v_s);
  end if;
  if (select status || '/' || (finished_at is not null)::text from public.porty_runs where id = v_run) <> 'delivered/true' then
    raise exception 'corrida sin cerrar';
  end if;
  if (select looked_at from public.porty_runs where id = v_run) <> '{"facts": 2}' then raise exception 'looked_at'; end if;
  -- Cerrar de nuevo no cuenta dos veces.
  perform public.agent_finish_run(v_run, '{"status":"delivered"}');
  if (select run_count from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c01') <> 1 then
    raise exception 'el cierre repetido sumó';
  end if;
  if (pg_temp.err_of(format($q$select public.agent_finish_run(%L, '{"status":"explotó"}')$q$, v_run)))[1] <> 'invalid_status' then
    raise exception 'estado inválido';
  end if;
end $$;

do $$
declare
  v_run uuid;
  v_s public.porty_schedules;
begin
  -- Pedido único: al cerrar bien queda done y sin próxima fecha.
  insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
  values ('00000000-0000-0000-0000-0000000d6003', 'followup', '00000000-0000-0000-0000-00000d600c02', now() - interval '5 days', 'running', 1, now())
  returning id into v_run;
  perform public.agent_finish_run(v_run, '{"status":"degraded","reason":"budget"}');
  select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c02';
  if v_s.status <> 'done' or v_s.next_run_at is not null or v_s.run_count <> 1 then raise exception 'único no quedó done: %', to_jsonb(v_s); end if;
  if (select reason from public.porty_runs where id = v_run) <> 'budget' then raise exception 'reason'; end if;
end $$;

-- Tres fallas seguidas: failed + mensaje determinista sin push.
update public.porty_schedules set status = 'active', consecutive_failures = 0, run_count = 0, next_run_at = now() + interval '1 day'
 where id = '00000000-0000-0000-0000-00000d600c01';
do $$
declare
  v_run uuid;
  i int;
  v_s public.porty_schedules;
  v_before int := (select count(*) from public.notification_outbox);
begin
  for i in 1..3 loop
    insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
    values ('00000000-0000-0000-0000-0000000d6003', 'followup', '00000000-0000-0000-0000-00000d600c01', now() - make_interval(days => 10 + i), 'running', 1, now())
    returning id into v_run;
    perform public.agent_finish_run(v_run, '{"status":"failed","reason":"error"}');
    select * into v_s from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600c01';
    if i < 3 and (v_s.status <> 'active' or v_s.consecutive_failures <> i) then raise exception 'falla %: %', i, to_jsonb(v_s); end if;
  end loop;
  if v_s.status <> 'failed' or v_s.status_reason <> 'failures' or v_s.next_run_at is not null or v_s.consecutive_failures <> 3 then
    raise exception 'tras 3 fallas: %', to_jsonb(v_s);
  end if;
  if (select count(*) from public.porty_messages where schedule_id = v_s.id and title = 'No pude completar tu pedido'
        and body like '%"Diario"%' and run_id is null) <> 1 then
    raise exception 'falta el mensaje de falla (o salió repetido)';
  end if;
  if (select count(*) from public.notification_outbox) <> v_before then raise exception 'el mensaje de falla no lleva push'; end if;
end $$;

-- Reintentar desde la app (resume) limpia las fallas.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6003","role":"authenticated"}';
do $$
declare s public.porty_schedules;
begin
  s := public.porty_schedule_set_status('00000000-0000-0000-0000-00000d600c01', 'resume');
  if s.status <> 'active' or s.consecutive_failures <> 0 or s.next_run_at is null then raise exception 'resume de failed: %', to_jsonb(s); end if;
end $$;
reset role;

-- Plan: la corrida saltea y pausa el pedido con motivo 'plan'; reanudar sin plan falla.
do $$
declare
  v_run uuid;
  v_id uuid := gen_random_uuid();
begin
  insert into public.porty_schedules (id, user_id, template, title, cadence, local_time, timezone, params)
  values (v_id, '00000000-0000-0000-0000-0000000d6004', 'reminder', 'del free', 'daily', '09:00', 'UTC', '{}');
  perform set_config('test.free_plan', v_id::text, true);
  insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
  values ('00000000-0000-0000-0000-0000000d6004', 'followup', v_id, now() - interval '1 day', 'running', 1, now())
  returning id into v_run;
  perform public.agent_finish_run(v_run, '{"status":"skipped","reason":"plan"}');
  if (select status || '/' || status_reason from public.porty_schedules where id = v_id) <> 'paused/plan' then
    raise exception 'no pausó por plan';
  end if;
  if (select run_count from public.porty_schedules where id = v_id) <> 0 then raise exception 'un skip por plan no cuenta como corrida'; end if;
end $$;
-- Su plan ya no alcanza para una plantilla premium: reanudar falla con plan_locked.
update public.porty_schedules set template = 'goal_check' where id = current_setting('test.free_plan')::uuid and false;
insert into public.porty_schedules (id, user_id, template, title, cadence, local_time, timezone, params, status, status_reason)
values ('00000000-0000-0000-0000-00000d600d01', '00000000-0000-0000-0000-0000000d6004', 'reminder', 'p', 'daily', '09:00', 'UTC', '{}', 'paused', 'plan');
alter table public.porty_schedules disable trigger porty_schedules_guard;
update public.porty_schedules set template = 'plan_check' where id = '00000000-0000-0000-0000-00000d600d01';
alter table public.porty_schedules enable trigger porty_schedules_guard;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6004","role":"authenticated"}';
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.porty_schedule_set_status('00000000-0000-0000-0000-00000d600d01', 'resume')$q$);
  if e is null or e[1] <> 'porty_schedule_plan_locked' then raise exception 'resume sin plan: %', e; end if;
end $$;
reset role;

-- ── Bandeja ─────────────────────────────────────────────────────────────────

do $$
declare
  v_msgs uuid[];
begin
  -- Mensajes del usuario Gold: 1 reciente, 1 descartable, 1 vencido.
  delete from public.porty_messages where user_id = '00000000-0000-0000-0000-0000000d6003';
  insert into public.porty_messages (id, user_id, kind, title, body, language, expires_at) values
    ('00000000-0000-0000-0000-00000d600e01', '00000000-0000-0000-0000-0000000d6003', 'followup', 'uno', 'cuerpo uno', 'es', now() + interval '10 days'),
    ('00000000-0000-0000-0000-00000d600e02', '00000000-0000-0000-0000-0000000d6003', 'followup', 'dos', 'cuerpo dos', 'es', now() + interval '10 days'),
    ('00000000-0000-0000-0000-00000d600e03', '00000000-0000-0000-0000-0000000d6003', 'followup', 'vencido', 'cuerpo', 'es', now() - interval '1 day'),
    ('00000000-0000-0000-0000-00000d600e04', '00000000-0000-0000-0000-0000000d6004', 'followup', 'ajeno', 'cuerpo', 'es', now() + interval '10 days');
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6003","role":"authenticated"}';
do $$
declare e text[];
begin
  if (select count(*) from public.porty_inbox) <> 2 then raise exception 'la bandeja tendría que tener 2 (sin vencidos ni ajenos): %', (select count(*) from public.porty_inbox); end if;
  if exists (select 1 from public.porty_inbox where user_id <> current_setting('test.gold')::uuid) then raise exception 'la bandeja trae mensajes ajenos'; end if;
  -- El vencido sigue existiendo para el detalle por id pero no está en la bandeja.
  if not exists (select 1 from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e03') then raise exception 'el vencido no se lee por id'; end if;
  -- run_id es interno; select * falla (contrato: la app elige columnas).
  e := pg_temp.err_of($q$select run_id from public.porty_messages$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'la app leyó run_id: %', e; end if;
  e := pg_temp.err_of($q$select * from public.porty_messages$q$);
  if e is null then raise exception 'select * tendría que fallar'; end if;
  -- No se escribe directo.
  e := pg_temp.err_of($q$update public.porty_messages set read_at = now()$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'update directo de mensajes: %', e; end if;
  e := pg_temp.err_of($q$insert into public.porty_messages (user_id, kind, title, body) values (auth.uid(), 'followup', 'a', 'b')$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'insert directo de mensajes: %', e; end if;

  perform public.porty_message_mark('00000000-0000-0000-0000-00000d600e01', 'read');
  perform public.porty_message_mark('00000000-0000-0000-0000-00000d600e02', 'useful');
  if (select read_at is not null from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e01') is not true
     or (select feedback || '/' || (read_at is not null)::text from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e02') <> 'useful/true' then
    raise exception 'marcar leído/útil';
  end if;
  perform public.porty_message_mark('00000000-0000-0000-0000-00000d600e02', 'not_useful');
  if (select feedback from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e02') <> 'not_useful' then raise exception 'cambiar de opinión'; end if;
  perform public.porty_message_mark('00000000-0000-0000-0000-00000d600e01', 'dismiss');
  if (select count(*) from public.porty_inbox) <> 1 then raise exception 'el descartado sigue en la bandeja'; end if;

  e := pg_temp.err_of($q$select public.porty_message_mark('00000000-0000-0000-0000-00000d600e04', 'read')$q$);
  if e is null or e[1] <> 'porty_message_not_found' then raise exception 'marcar un mensaje ajeno: %', e; end if;
  e := pg_temp.err_of($q$select public.porty_message_mark('00000000-0000-0000-0000-00000d600e01', 'borrar')$q$);
  if e is null or e[1] <> 'porty_message_invalid_action' then raise exception 'acción inválida de mensaje: %', e; end if;

  delete from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e04';   -- ajeno: no borra
  delete from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e02';   -- propio
end $$;
reset role;
do $$
begin
  if not exists (select 1 from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e04') then raise exception 'borró un mensaje ajeno'; end if;
  if exists (select 1 from public.porty_messages where id = '00000000-0000-0000-0000-00000d600e02') then raise exception 'no borró el propio'; end if;
end $$;

-- ── agent_user_facts ────────────────────────────────────────────────────────

insert into public.positions (id, user_id, ticker, quantity, purchase_price, purchase_date) values
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000d6003', 'nvda', 3, 100, now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000d6003', 'NVDA', 2, 120, now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000d6003', 'MELI', 1, 1500, now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000d6004', 'TSLA', 9, 200, now());
insert into public.watchlist_items (user_id, symbol) values ('00000000-0000-0000-0000-0000000d6003', 'VOO');
insert into public.allocation_plans (user_id, targets) values ('00000000-0000-0000-0000-0000000d6003', '{"NVDA": 60, "AGG": 40}');
update public.user_goals set linked_tickers = array['QQQ'], external_savings = 250
 where id = '00000000-0000-0000-0000-00000d600a01';

do $$
declare
  f jsonb;
begin
  f := public.agent_user_facts('00000000-0000-0000-0000-0000000d6003',
    '{"holdings": true, "plan": true, "known_tickers": true, "goal_id": "00000000-0000-0000-0000-00000d600a01"}');
  if f -> 'holdings' <> '[{"ticker": "MELI", "quantity": 1}, {"ticker": "NVDA", "quantity": 5}]'::jsonb then
    raise exception 'holdings: %', f -> 'holdings';
  end if;
  if f -> 'known_tickers' <> '["AGG", "MELI", "NVDA", "QQQ", "VOO"]'::jsonb then raise exception 'known_tickers: %', f -> 'known_tickers'; end if;
  if (f -> 'plan' ->> 'drift_threshold')::numeric <> 5 or f -> 'plan' -> 'targets' <> '{"NVDA": 60, "AGG": 40}'::jsonb then
    raise exception 'plan: %', f -> 'plan';
  end if;
  if (f -> 'goal' ->> 'external_savings')::numeric <> 250 or f -> 'goal' -> 'linked_tickers' <> '["QQQ"]'::jsonb
     or f -> 'goal' ? 'label' then
    raise exception 'meta (sin nombre): %', f -> 'goal';
  end if;
  -- Sin pedir nada, no devuelve nada; con la meta de otro, null; no mezcla usuarios.
  if public.agent_user_facts('00000000-0000-0000-0000-0000000d6003', '{}') <> '{}'::jsonb then raise exception 'scope vacío'; end if;
  f := public.agent_user_facts('00000000-0000-0000-0000-0000000d6004',
    '{"holdings": true, "goal_id": "00000000-0000-0000-0000-00000d600a01", "known_tickers": true}');
  if f -> 'holdings' <> '[{"ticker": "TSLA", "quantity": 9}]'::jsonb or f -> 'goal' <> 'null'::jsonb
     or f -> 'known_tickers' <> '["TSLA"]'::jsonb then
    raise exception 'filtró datos de otro usuario: %', f;
  end if;
  if (pg_temp.err_of('select public.agent_user_facts(null, ''{}'')'))[1] <> 'user_required' then raise exception 'user_required'; end if;
end $$;

-- ── Eventos (resultados) ────────────────────────────────────────────────────

do $$
declare
  v_id uuid := current_setting('test.gold_event')::uuid;
  r jsonb[];
  v_item jsonb;
begin
  -- El pedido on_event se creó antes (borrado arriba con los del usuario Gold): lo recreamos.
  insert into public.porty_schedules (id, user_id, template, title, cadence, event, local_time, timezone, params)
  values (v_id, '00000000-0000-0000-0000-0000000d6003', 'earnings_recap', 'NVDA resultados', 'on_event', 'earnings_release', '09:00', 'UTC', '{"tickers": ["NVDA"]}')
  on conflict (id) do nothing;
  select array_agg(x) into r from public.agent_event_schedules(100) x;
  if coalesce(array_length(r, 1), 0) <> 1 or r[1] ->> 'ticker' <> 'NVDA' or r[1] ->> 'schedule_id' <> v_id::text
     or (r[1] ->> 'since')::date < current_date - 6 then
    raise exception 'agent_event_schedules: %', r;
  end if;
  -- Resultado de hoy: se reclama una vez; repetir no duplica; anterior al alta no.
  v_item := public.agent_claim_event(v_id, current_date, 300);
  if v_item is null or v_item ->> 'template' <> 'earnings_recap' or (v_item ->> 'event_day')::date <> current_date
     or (v_item ->> 'attempt')::int <> 1 then
    raise exception 'agent_claim_event: %', v_item;
  end if;
  if public.agent_claim_event(v_id, current_date, 300) is not null then raise exception 'evento reclamado dos veces'; end if;
  if public.agent_claim_event(v_id, current_date - 30, 300) is not null then raise exception 'evento anterior al alta'; end if;
  if public.agent_claim_event(gen_random_uuid(), current_date, 300) is not null then raise exception 'evento de un pedido inexistente'; end if;
  -- Si el lease vence, el reintento conserva el día del evento.
  update public.porty_runs set locked_until = now() - interval '1 hour' where id = (v_item ->> 'run_id')::uuid;
  select array_agg(x) into r from public.agent_claim_due(50, 300) x;
  if coalesce(array_length(r, 1), 0) <> 1 or (r[1] ->> 'event_day')::date <> current_date or (r[1] ->> 'attempt')::int <> 2 then
    raise exception 'reintento de evento: %', r;
  end if;
end $$;

-- ── Retención y cron ────────────────────────────────────────────────────────

alter table public.porty_schedules disable trigger porty_schedules_set_updated_at;
insert into public.porty_schedules (id, user_id, template, title, cadence, local_time, timezone, params, status, updated_at) values
  ('00000000-0000-0000-0000-00000d600f01', '00000000-0000-0000-0000-0000000d6004', 'reminder', 'viejo cancelado', 'daily', '09:00', 'UTC', '{}', 'cancelled', now() - interval '200 days'),
  ('00000000-0000-0000-0000-00000d600f02', '00000000-0000-0000-0000-0000000d6004', 'reminder', 'reciente cancelado', 'daily', '09:00', 'UTC', '{}', 'cancelled', now() - interval '100 days'),
  ('00000000-0000-0000-0000-00000d600f03', '00000000-0000-0000-0000-0000000d6004', 'reminder', 'pausado viejo', 'daily', '09:00', 'UTC', '{}', 'paused', now() - interval '400 days');
alter table public.porty_schedules enable trigger porty_schedules_set_updated_at;
insert into public.porty_messages (id, user_id, kind, title, body, expires_at) values
  ('00000000-0000-0000-0000-00000d600f11', '00000000-0000-0000-0000-0000000d6004', 'followup', 'viejo', 'b', now() - interval '31 days'),
  ('00000000-0000-0000-0000-00000d600f12', '00000000-0000-0000-0000-0000000d6004', 'followup', 'vencido hace poco', 'b', now() - interval '10 days');
do $$
begin
  if public.porty_messages_purge() <> 2 then raise exception 'purga: esperaba 1 mensaje + 1 pedido'; end if;
  if exists (select 1 from public.porty_messages where id = '00000000-0000-0000-0000-00000d600f11')
     or not exists (select 1 from public.porty_messages where id = '00000000-0000-0000-0000-00000d600f12') then
    raise exception 'purga de mensajes: 30 días después de vencer';
  end if;
  if exists (select 1 from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600f01')
     or not exists (select 1 from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600f02')
     or not exists (select 1 from public.porty_schedules where id = '00000000-0000-0000-0000-00000d600f03') then
    raise exception 'purga de pedidos: solo terminados con más de 180 días';
  end if;
end $$;

-- Cron: no llama a nada con el flag en 0 %.
do $$
begin
  update public.app_config set value = '{"percent": 0, "users": []}' where key = 'porty_followups';
  if public._porty_followups_cron_on() then raise exception 'cron prendido con el flag en 0'; end if;
  update public.app_config set value = '{"percent": 0, "users": ["00000000-0000-0000-0000-0000000d6003"]}' where key = 'porty_followups';
  if not public._porty_followups_cron_on() then raise exception 'cron apagado con un usuario habilitado'; end if;
  update public.app_config set value = '{"percent": 5, "users": []}' where key = 'porty_followups';
  if not public._porty_followups_cron_on() then raise exception 'cron apagado con 5 %%'; end if;
  update public.app_config set value = '"roto"' where key = 'porty_followups';
  if public._porty_followups_cron_on() then raise exception 'cron prendido con un flag roto'; end if;
  update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_followups';
end $$;

-- ── Permisos de las RPCs ────────────────────────────────────────────────────

do $$
declare
  f text;
begin
  foreach f in array array[
    'public.agent_claim_due(int, int)', 'public.agent_event_schedules(int)', 'public.agent_claim_event(uuid, date, int)',
    'public.agent_user_facts(uuid, jsonb)', 'public.agent_run_spend(uuid, text, int, int, int, numeric)',
    'public.agent_deliver(uuid, jsonb, jsonb)', 'public.agent_finish_run(uuid, jsonb)', 'public.porty_messages_purge()',
    'public._porty_next_run(public.porty_schedules, timestamptz)'
  ] loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute') then
      raise exception 'anon/authenticated ejecutan %', f;
    end if;
  end loop;
  foreach f in array array[
    'public.agent_claim_due(int, int)', 'public.agent_event_schedules(int)', 'public.agent_claim_event(uuid, date, int)',
    'public.agent_user_facts(uuid, jsonb)', 'public.agent_run_spend(uuid, text, int, int, int, numeric)',
    'public.agent_deliver(uuid, jsonb, jsonb)', 'public.agent_finish_run(uuid, jsonb)'
  ] loop
    if not has_function_privilege('service_role', f, 'execute') then raise exception 'service_role no ejecuta %', f; end if;
  end loop;
  foreach f in array array[
    'public.porty_schedule_create(jsonb)', 'public.porty_schedule_update(uuid, jsonb)',
    'public.porty_schedule_set_status(uuid, text)', 'public.porty_message_mark(uuid, text)'
  ] loop
    if has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute') then
      raise exception 'permisos de la RPC de la app %', f;
    end if;
  end loop;
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000d6001","role":"authenticated"}';
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.agent_claim_due(50, 300)$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'authenticated ejecutó agent_claim_due: %', e; end if;
  e := pg_temp.err_of($q$select public.agent_user_facts('00000000-0000-0000-0000-0000000d6003', '{"holdings": true}')$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'authenticated leyó los datos de otro usuario: %', e; end if;
  e := pg_temp.err_of($q$select public.agent_deliver(gen_random_uuid(), '{}')$q$);
  if e is null or e[1] not like '%permission denied%' then raise exception 'authenticated entregó un mensaje: %', e; end if;
end $$;
reset role;

select 'PORTY_AGENDA_DB_TEST_OK' as result;

rollback;
