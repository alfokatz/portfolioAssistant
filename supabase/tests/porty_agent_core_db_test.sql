-- Test de 20261209100000_porty_agent_core.sql (Porty agente, F7a): tablas
-- porty_runs y porty_agent_settings (RLS, defaults de S1), límites por plan,
-- precio del modelo de fondo, flags, y las RPCs agent_guard,
-- agent_budget_status y agent_record_run (solo service_role).
--
-- Corre contra una base con las migraciones aplicadas (supabase start, o un
-- Postgres con los stubs de auth/vault/roles). Si termina, imprime
-- PORTY_AGENT_CORE_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_agent_core_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

-- Este test parte de los interruptores apagados (20261225100000 los prende).
update public.app_config set value = jsonb_set(value, '{percent}', '0')
 where key = 'daily_brief' or key like 'porty\_%';

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000a9e01', 'agent-a@test.local'),
  ('00000000-0000-0000-0000-0000000a9e02', 'agent-b@test.local'),
  ('00000000-0000-0000-0000-0000000a9e03', 'agent-c@test.local');

update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000a9e02';
update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000a9e03';

-- ── Datos de configuración ──────────────────────────────────────────────────

do $$
begin
  -- Límites aprobados por el usuario: free 0.03/1/none/1/3 · premium 0.10/10/weekly/2/3 · gold 0.25/30/daily/3/3
  if not exists (select 1 from public.plan_limits where tier = 'free' and agent_monthly_usd = 0.03
      and agent_schedules = 1 and heartbeat_cadence = 'none'
      and agent_proactive_push_per_week = 1 and agent_followup_push_per_day = 3) then
    raise exception 'límites de free incorrectos';
  end if;
  if not exists (select 1 from public.plan_limits where tier = 'premium' and agent_monthly_usd = 0.10
      and agent_schedules = 10 and heartbeat_cadence = 'weekly'
      and agent_proactive_push_per_week = 2 and agent_followup_push_per_day = 3) then
    raise exception 'límites de premium incorrectos';
  end if;
  if not exists (select 1 from public.plan_limits where tier = 'gold' and agent_monthly_usd = 0.25
      and agent_schedules = 30 and heartbeat_cadence = 'daily'
      and agent_proactive_push_per_week = 3 and agent_followup_push_per_day = 3) then
    raise exception 'límites de gold incorrectos';
  end if;

  -- Precio de la tarifa estándar: ai-chat no lo acepta como modelo.
  if not exists (select 1 from public.model_prices where model = 'gpt-6-luna:standard'
      and input_per_mtok = 0.10 and cached_input_per_mtok = 0.01 and output_per_mtok = 0.50
      and allowed = false) then
    raise exception 'precio de gpt-6-luna:standard incorrecto';
  end if;
  -- La tarifa fast del chat no se tocó.
  if (select input_per_mtok from public.model_prices where model = 'gpt-6-luna') <> 0.20 then
    raise exception 'se pisó el precio fast de gpt-6-luna';
  end if;

  -- Los siete flags de rollout arrancan apagados.
  if (select count(*) from public.app_config
      where key in ('porty_episodes', 'porty_action_batch', 'porty_answer_feedback', 'porty_opening',
                    'porty_followups', 'porty_heartbeat', 'porty_dreaming')
        and value = '{"percent": 0, "users": []}'::jsonb) <> 7 then
    raise exception 'faltan flags de rollout o no están en 0 %%';
  end if;
  if public._rollout_on('porty_episodes', '00000000-0000-0000-0000-0000000a9e01') then
    raise exception 'porty_episodes tendría que estar apagado';
  end if;
  if not exists (select 1 from public.porty_agent_config where key = 'guard'
      and (value ->> 'enabled')::boolean and (value ->> 'model_calls')::boolean
      and not (value ->> 'evals')::boolean and (value ->> 'max_hourly_usd')::numeric = 2.0
      and (value ->> 'max_daily_usd')::numeric = 20.0 and value ->> 'model' = 'gpt-6-luna') then
    raise exception 'porty_agent_guard incorrecto';
  end if;
end $$;

-- ── agent_guard ─────────────────────────────────────────────────────────────

do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g ->> 'enabled')::boolean is not true or (g ->> 'model_calls')::boolean is not true
     or (g ->> 'push')::boolean is not true or (g ->> 'evals')::boolean is not false then
    raise exception 'agent_guard: guardas por defecto incorrectas: %', g;
  end if;
  if (g ->> 'breaker_open')::boolean then
    raise exception 'el cortacircuito no puede arrancar abierto: %', g;
  end if;
  if g ->> 'model' <> 'gpt-6-luna' then
    raise exception 'agent_guard: modelo incorrecto';
  end if;
end $$;

-- Una corrida cara en la última hora abre el cortacircuito (hora y día).
select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode',
  'status', 'done', 'model', 'gpt-6-luna', 'cost_usd', 2.5));

do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g ->> 'breaker_open')::boolean is not true then
    raise exception 'con 2.5 USD en la última hora el cortacircuito tendría que abrir: %', g;
  end if;
  if (g ->> 'spent_hour_usd')::numeric <> 2.5 or (g ->> 'spent_day_usd')::numeric <> 2.5 then
    raise exception 'agent_guard: gasto mal sumado: %', g;
  end if;
end $$;

-- Lo gastado hace más de una hora no cuenta para el tope horario, pero sí para el diario.
update public.porty_runs set created_at = now() - interval '3 hours';
do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g ->> 'breaker_open')::boolean then
    raise exception 'el gasto de hace 3 horas (2.5) no supera el tope diario (20): %', g;
  end if;
  if (g ->> 'spent_hour_usd')::numeric <> 0 or (g ->> 'spent_day_usd')::numeric <> 2.5 then
    raise exception 'agent_guard: ventanas mal calculadas: %', g;
  end if;
end $$;

-- Bajar el tope diario por app_config lo abre; un valor con tipo equivocado no deja el tope sin efecto.
update public.porty_agent_config set value = value || '{"max_daily_usd": 1.0}'::jsonb where key = 'guard';
do $$
begin
  if (public.agent_guard() ->> 'breaker_open')::boolean is not true then
    raise exception 'con tope diario 1.0 y gasto 2.5 tendría que abrir';
  end if;
end $$;

update public.porty_agent_config
  set value = value || '{"max_daily_usd": "mucho", "max_hourly_usd": null, "enabled": "si", "model": 5}'::jsonb
  where key = 'guard';
do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g ->> 'max_daily_usd')::numeric <> 20.0 or (g ->> 'max_hourly_usd')::numeric <> 2.0
     or (g ->> 'enabled')::boolean is not true or g ->> 'model' <> 'gpt-6-luna' then
    raise exception 'agent_guard no volvió a los defaults con tipos inválidos: %', g;
  end if;
end $$;

-- Sin la fila: defaults. Con enabled=false se respeta.
delete from public.porty_agent_config where key = 'guard';
do $$
begin
  if (public.agent_guard() ->> 'enabled')::boolean is not true then
    raise exception 'sin fila tendría que devolver los defaults';
  end if;
end $$;
insert into public.porty_agent_config (key, value) values ('guard', '{"enabled": false, "push": false}'::jsonb);
do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g ->> 'enabled')::boolean is not false or (g ->> 'push')::boolean is not false
     or (g ->> 'model_calls')::boolean is not true then
    raise exception 'agent_guard no respetó enabled=false o no completó los defaults: %', g;
  end if;
end $$;
update public.porty_agent_config
  set value = '{"enabled": true, "model_calls": true, "push": true, "episodes": true, "followups": true, "heartbeat": true, "dreaming": true, "evals": false, "max_hourly_usd": 2.0, "max_daily_usd": 20.0, "model": "gpt-6-luna"}'::jsonb
  where key = 'guard';

-- ── agent_budget_status ─────────────────────────────────────────────────────

delete from public.porty_runs;

do $$
declare
  s jsonb;
begin
  s := public.agent_budget_status('00000000-0000-0000-0000-0000000a9e01');
  if s ->> 'tier' <> 'free' or (s ->> 'cap_usd')::numeric <> 0.03 or (s ->> 'ok')::boolean is not true
     or (s ->> 'spent_month_usd')::numeric <> 0 then
    raise exception 'budget free sin gasto incorrecto: %', s;
  end if;
  s := public.agent_budget_status('00000000-0000-0000-0000-0000000a9e02');
  if s ->> 'tier' <> 'premium' or (s ->> 'cap_usd')::numeric <> 0.10 then
    raise exception 'budget premium incorrecto: %', s;
  end if;
  s := public.agent_budget_status('00000000-0000-0000-0000-0000000a9e03');
  if s ->> 'tier' <> 'gold' or (s ->> 'cap_usd')::numeric <> 0.25 then
    raise exception 'budget gold incorrecto: %', s;
  end if;
  -- Un usuario sin fila de suscripción cuenta como free.
  s := public.agent_budget_status('00000000-0000-0000-0000-0000000a9eff');
  if s ->> 'tier' <> 'free' then
    raise exception 'usuario desconocido tendría que ser free: %', s;
  end if;
end $$;

select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode', 'cost_usd', 0.02));
select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e02', 'kind', 'episode', 'cost_usd', 0.02));

do $$
declare
  s jsonb;
begin
  s := public.agent_budget_status('00000000-0000-0000-0000-0000000a9e01');
  if (s ->> 'spent_month_usd')::numeric <> 0.02 or (s ->> 'ok')::boolean is not true then
    raise exception 'free con 0.02 de 0.03 todavía está ok: %', s;
  end if;
end $$;

select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'dream', 'cost_usd', 0.01));
do $$
declare
  s jsonb := public.agent_budget_status('00000000-0000-0000-0000-0000000a9e01');
begin
  if (s ->> 'spent_month_usd')::numeric <> 0.03 or (s ->> 'ok')::boolean is not false then
    raise exception 'free con 0.03 de 0.03 ya no está ok (spent < cap): %', s;
  end if;
  -- El gasto de otro usuario no cuenta (premium sigue ok con 0.02 de 0.10).
  if (public.agent_budget_status('00000000-0000-0000-0000-0000000a9e02') ->> 'ok')::boolean is not true then
    raise exception 'el gasto de A afectó a B';
  end if;
end $$;

-- Lo del mes anterior no cuenta.
update public.porty_runs
  set created_at = date_trunc('month', now() at time zone 'utc') at time zone 'utc' - interval '1 hour'
  where user_id = '00000000-0000-0000-0000-0000000a9e01';
do $$
declare
  s jsonb := public.agent_budget_status('00000000-0000-0000-0000-0000000a9e01');
begin
  if (s ->> 'spent_month_usd')::numeric <> 0 or (s ->> 'ok')::boolean is not true then
    raise exception 'el gasto del mes anterior no tendría que contar: %', s;
  end if;
end $$;

-- ── agent_record_run ────────────────────────────────────────────────────────

do $$
declare
  v_id uuid;
  r public.porty_runs%rowtype;
begin
  v_id := public.agent_record_run(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'heartbeat', 'status', 'silent',
    'reason', 'no_signal', 'model', 'gpt-6-luna', 'prompt_tokens', 3000, 'cached_tokens', 1000,
    'completion_tokens', 300, 'cost_usd', 0.00045, 'looked_at', '{"holdings": 3}'::jsonb,
    'outcome', '{"x": 1}'::jsonb, 'visible', false));
  select * into r from public.porty_runs where id = v_id;
  if r.user_id <> '00000000-0000-0000-0000-0000000a9e01' or r.kind <> 'heartbeat' or r.status <> 'silent'
     or r.reason <> 'no_signal' or r.prompt_tokens <> 3000 or r.cached_tokens <> 1000
     or r.completion_tokens <> 300 or r.cost_usd <> 0.00045 or r.visible
     or r.looked_at <> '{"holdings": 3}'::jsonb or r.finished_at is null then
    raise exception 'agent_record_run guardó mal: %', to_jsonb(r);
  end if;

  -- Defaults: status done, visible, jsonb vacíos.
  v_id := public.agent_record_run(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode'));
  select * into r from public.porty_runs where id = v_id;
  if r.status <> 'done' or not r.visible or r.looked_at <> '{}'::jsonb or r.cost_usd <> 0 then
    raise exception 'defaults de agent_record_run incorrectos: %', to_jsonb(r);
  end if;

  -- Negativos se llevan a 0.
  v_id := public.agent_record_run(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode', 'cost_usd', -5));
  if (select cost_usd from public.porty_runs where id = v_id) <> 0 then
    raise exception 'un costo negativo no puede restar gasto';
  end if;
end $$;

do $$
begin
  begin
    perform public.agent_record_run(jsonb_build_object('user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'otro'));
    raise exception 'aceptó un kind inválido';
  exception when check_violation then null;
  end;
  begin
    perform public.agent_record_run(jsonb_build_object('user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode', 'reason', 'Mal Motivo'));
    raise exception 'aceptó un reason inválido';
  exception when check_violation then null;
  end;
  begin
    perform public.agent_record_run('{"kind": "episode"}'::jsonb);
    raise exception 'aceptó una corrida sin user_id';
  exception when raise_exception then
    if sqlerrm <> 'invalid_run' then raise; end if;
  end;
  begin
    perform public.agent_record_run(jsonb_build_object('user_id', '00000000-0000-0000-0000-0000000a9eee', 'kind', 'episode'));
    raise exception 'aceptó un usuario inexistente';
  exception when foreign_key_violation then null;
  end;
end $$;

-- Idempotencia: la misma ocurrencia agendada no se registra dos veces.
do $$
declare
  v_src uuid := gen_random_uuid();
  v_due timestamptz := now();
begin
  perform public.agent_record_run(jsonb_build_object(
    'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'followup', 'source_id', v_src, 'due_at', v_due));
  begin
    perform public.agent_record_run(jsonb_build_object(
      'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'followup', 'source_id', v_src, 'due_at', v_due));
    raise exception 'aceptó la misma ocurrencia dos veces';
  exception when unique_violation then null;
  end;
end $$;

-- ── Permisos: las RPCs son solo de la service role ──────────────────────────

do $$
begin
  if has_function_privilege('authenticated', 'public.agent_guard()', 'execute')
     or has_function_privilege('anon', 'public.agent_guard()', 'execute')
     or has_function_privilege('authenticated', 'public.agent_budget_status(uuid)', 'execute')
     or has_function_privilege('anon', 'public.agent_budget_status(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.agent_record_run(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.agent_record_run(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.porty_runs_purge()', 'execute') then
    raise exception 'una RPC del agente es ejecutable por la app';
  end if;
  if not has_function_privilege('service_role', 'public.agent_guard()', 'execute')
     or not has_function_privilege('service_role', 'public.agent_budget_status(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.agent_record_run(jsonb)', 'execute')
     or not has_function_privilege('service_role', 'public.porty_runs_purge()', 'execute') then
    raise exception 'la service role no puede ejecutar las RPCs del agente';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.porty_runs'::regclass)
     or not (select relrowsecurity from pg_class where oid = 'public.porty_agent_settings'::regclass) then
    raise exception 'falta RLS en porty_runs o porty_agent_settings';
  end if;
end $$;

-- ── porty_runs: RLS ─────────────────────────────────────────────────────────

delete from public.porty_runs;
select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode', 'status', 'done',
  'cost_usd', 0.01, 'outcome', '{"ok": true}'::jsonb));
select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e02', 'kind', 'episode', 'status', 'done'));

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000a9e01","role":"authenticated"}';

do $$
begin
  -- Ve solo las suyas, con las columnas visibles.
  if (select count(*) from public.porty_runs) <> 1 then
    raise exception 'A tendría que ver solo su corrida (RLS)';
  end if;
  if (select outcome from public.porty_runs) <> '{"ok": true}'::jsonb then
    raise exception 'A no lee el outcome de su corrida';
  end if;
  -- Costo, modelo, tokens, intentos y undo son internos.
  begin
    perform cost_usd from public.porty_runs;
    raise exception 'la app pudo leer cost_usd';
  exception when insufficient_privilege then null;
  end;
  begin
    perform model, prompt_tokens, attempts, locked_until, undo from public.porty_runs;
    raise exception 'la app pudo leer columnas internas';
  exception when insufficient_privilege then null;
  end;
  begin
    perform * from public.porty_runs;
    raise exception 'select * no puede funcionar: la app lee solo columnas visibles';
  exception when insufficient_privilege then null;
  end;
  -- No escribe.
  begin
    insert into public.porty_runs (user_id, kind) values ('00000000-0000-0000-0000-0000000a9e01', 'episode');
    raise exception 'la app pudo insertar en porty_runs';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.porty_runs set visible = false;
    raise exception 'la app pudo actualizar porty_runs';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.porty_runs;
    raise exception 'la app pudo borrar porty_runs';
  exception when insufficient_privilege then null;
  end;
  -- Ni llamar a las RPCs.
  begin
    perform public.agent_guard();
    raise exception 'la app pudo llamar agent_guard';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.agent_budget_status('00000000-0000-0000-0000-0000000a9e01');
    raise exception 'la app pudo llamar agent_budget_status';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.agent_record_run('{"user_id": "00000000-0000-0000-0000-0000000a9e01", "kind": "episode"}'::jsonb);
    raise exception 'la app pudo llamar agent_record_run';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
begin
  begin
    perform id from public.porty_runs;
    raise exception 'anon pudo leer porty_runs';
  exception when insufficient_privilege then null;
  end;
  begin
    perform * from public.porty_agent_settings;
    raise exception 'anon pudo leer porty_agent_settings';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- ── porty_agent_settings ────────────────────────────────────────────────────

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000a9e01","role":"authenticated"}';

do $$
declare
  s public.porty_agent_settings%rowtype;
begin
  -- user_id sale de auth.uid() si no se manda.
  insert into public.porty_agent_settings default values;
  select * into s from public.porty_agent_settings;
  if s.user_id <> '00000000-0000-0000-0000-0000000a9e01' then
    raise exception 'user_id tendría que ser auth.uid()';
  end if;
  -- S1: avisos proactivos apagados, aviso sin reconocer, recordar prendido (efectivo solo con aviso).
  if s.heartbeat_enabled or s.proactive_push then
    raise exception 'S1: heartbeat_enabled y proactive_push tienen que arrancar en false';
  end if;
  if not s.remember_conversations or s.remember_notice_at is not null or s.remember_notice_version is not null then
    raise exception 'S1: remember_conversations true y aviso sin reconocer por defecto';
  end if;
  if s.timezone <> 'America/Argentina/Buenos_Aires' then
    raise exception 'timezone por defecto incorrecta';
  end if;
end $$;

do $$
begin
  -- Reconocer el aviso: versión y fecha juntas.
  update public.porty_agent_settings set remember_notice_version = 1, remember_notice_at = now();
  if (select remember_notice_version from public.porty_agent_settings) <> 1 then
    raise exception 'no guardó el aviso reconocido';
  end if;
  -- Una sin la otra no vale: sin versión la fecha se borra (la fija el servidor,
  -- ver 20261209100400_porty_agent_hardening.sql) y al volver a reconocer se renueva.
  update public.porty_agent_settings set remember_notice_version = null;
  if (select remember_notice_at from public.porty_agent_settings) is not null then
    raise exception 'sin versión del aviso la fecha tendría que quedar en null';
  end if;
  update public.porty_agent_settings set remember_notice_version = 1;
  begin
    update public.porty_agent_settings set timezone = 'Marte/Olympus';
    raise exception 'aceptó una zona horaria inválida';
  exception when check_violation then null;
  end;
  update public.porty_agent_settings set timezone = 'Europe/Madrid';
  begin
    update public.porty_agent_settings set style_notes = repeat('x', 141);
    raise exception 'aceptó style_notes de más de 140';
  exception when check_violation then null;
  end;
  begin
    update public.porty_agent_settings set answer_length = 'enorme';
    raise exception 'aceptó un answer_length inválido';
  exception when check_violation then null;
  end;
  -- updated_at se mueve solo.
  update public.porty_agent_settings set updated_at = now() - interval '1 day';
  update public.porty_agent_settings set proactive_push = true;
  if (select updated_at from public.porty_agent_settings) < now() - interval '1 minute' then
    raise exception 'updated_at no se actualizó';
  end if;
  -- Upsert del timezone al abrir la app (patrón de la app) conserva lo demás.
  insert into public.porty_agent_settings (user_id, timezone) values (auth.uid(), 'America/Mexico_City')
    on conflict (user_id) do update set timezone = excluded.timezone;
  if (select timezone from public.porty_agent_settings) <> 'America/Mexico_City'
     or (select remember_notice_version from public.porty_agent_settings) <> 1 then
    raise exception 'el upsert pisó otras columnas';
  end if;
end $$;

-- A no puede crear, ver ni tocar la fila de B.
do $$
begin
  begin
    insert into public.porty_agent_settings (user_id) values ('00000000-0000-0000-0000-0000000a9e02');
    raise exception 'A pudo crear la fila de B';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
insert into public.porty_agent_settings (user_id, heartbeat_enabled) values ('00000000-0000-0000-0000-0000000a9e02', true);
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000a9e01","role":"authenticated"}';

do $$
declare
  n int;
begin
  if (select count(*) from public.porty_agent_settings) <> 1 then
    raise exception 'A tendría que ver solo su fila de settings';
  end if;
  update public.porty_agent_settings set heartbeat_enabled = false
    where user_id = '00000000-0000-0000-0000-0000000a9e02';
  get diagnostics n = row_count;
  if n <> 0 then
    raise exception 'A actualizó la fila de B';
  end if;
  -- No puede mudar su fila al uuid de otro.
  begin
    update public.porty_agent_settings set user_id = '00000000-0000-0000-0000-0000000a9e02';
    raise exception 'A movió su fila al usuario B';
  exception when insufficient_privilege or unique_violation then null;
  end;
  -- No hay delete directo.
  begin
    delete from public.porty_agent_settings;
    raise exception 'la app pudo borrar settings';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
do $$
begin
  if (select heartbeat_enabled from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000a9e02') is not true then
    raise exception 'B perdió su configuración';
  end if;
end $$;

-- ── Retención: porty_runs_purge ─────────────────────────────────────────────

delete from public.porty_runs;
select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode', 'cost_usd', 0.01,
  'looked_at', '{"a": 1}'::jsonb, 'outcome', '{"b": 2}'::jsonb, 'source_id', '00000000-0000-0000-0000-00000000aaa1'));
select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode', 'cost_usd', 0.01,
  'looked_at', '{"a": 1}'::jsonb, 'outcome', '{"b": 2}'::jsonb, 'source_id', '00000000-0000-0000-0000-00000000aaa2'));
select public.agent_record_run(jsonb_build_object(
  'user_id', '00000000-0000-0000-0000-0000000a9e01', 'kind', 'episode', 'cost_usd', 0.01,
  'looked_at', '{"a": 1}'::jsonb, 'outcome', '{"b": 2}'::jsonb, 'source_id', '00000000-0000-0000-0000-00000000aaa3'));
update public.porty_runs set created_at = now() - interval '100 days'
  where source_id = '00000000-0000-0000-0000-00000000aaa2';
update public.porty_runs set created_at = now() - interval '14 months'
  where source_id = '00000000-0000-0000-0000-00000000aaa3';

do $$
declare
  n int := public.porty_runs_purge();
begin
  if n <> 2 then
    raise exception 'el purge tendría que tocar 2 filas (1 vaciada + 1 borrada), tocó %', n;
  end if;
  if (select count(*) from public.porty_runs) <> 2 then
    raise exception 'la de 14 meses tendría que haberse borrado';
  end if;
  -- La de 100 días conserva el costo pero pierde el detalle.
  if not exists (select 1 from public.porty_runs where source_id = '00000000-0000-0000-0000-00000000aaa2'
      and looked_at = '{}'::jsonb and outcome = '{}'::jsonb and cost_usd = 0.01) then
    raise exception 'la corrida de 100 días tendría que perder looked_at/outcome y conservar el costo';
  end if;
  -- La reciente queda entera.
  if not exists (select 1 from public.porty_runs where source_id = '00000000-0000-0000-0000-00000000aaa1'
      and looked_at = '{"a": 1}'::jsonb and outcome = '{"b": 2}'::jsonb) then
    raise exception 'la corrida reciente no se debía tocar';
  end if;
  if public.porty_runs_purge() <> 0 then
    raise exception 'el purge no es idempotente';
  end if;
end $$;

-- Borrar el usuario borra sus corridas y su configuración (cascade).
delete from auth.users where id = '00000000-0000-0000-0000-0000000a9e02';
do $$
begin
  if exists (select 1 from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000a9e02') then
    raise exception 'quedó la configuración del usuario borrado';
  end if;
end $$;

select 'PORTY_AGENT_CORE_DB_TEST_OK' as result;

rollback;
